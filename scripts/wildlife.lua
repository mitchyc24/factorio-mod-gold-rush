-- Wildlife and weather for the eye and ear: herds of buffalo and wild horses on the open
-- range, a hawk circling, tumbleweed in dry country, crickets and coyotes at night, and an
-- engine's whistle as it pulls out.
--
-- None of it touches the game. Animals belong to nobody, cannot be hurt, and collide with
-- nothing but water: a person walks through a herd, a train runs through it, and anything
-- can be built where an animal stands. A herd is brought onto open range just beyond the
-- edge of a player's screen, keeps away from towns and from anything a company has built,
-- runs from people and trains, and is taken away again when nobody is near.
--
-- Everything random comes from one counter kept in the save, so every player's game does the
-- same thing.
local C = require("scripts.config")
local Geo = require("scripts.geo")
local Sc = require("scripts.scenery")
local Wl = {}

local K = C.WILDLIFE
local TWO_PI = 2 * math.pi

local function state()
  if not storage.wild then
    storage.wild = {herds = {}, next_herd = 1, seed = 20251, hawks = {}, weeds = {}}
  end
  return storage.wild
end

-- The save's own random numbers.
local function roll(n)
  local st = state()
  st.seed = (st.seed * 1103515245 + 12345) % 2147483648
  return math.floor(st.seed / 65536) % n
end
local function chance(per) return roll(10000) < per * 10000 end
local function between(a, b) return a + (b - a) * roll(1000) / 1000 end

local function on() return settings.global["gr-wildlife"].value end

local function open_range(surf, x, y)
  local tx, ty = math.floor(x), math.floor(y)
  if not Geo.is_land(tx, ty) or Geo.is_mountain(tx, ty) then return false end
  if not surf.is_chunk_generated{math.floor(x / 32), math.floor(y / 32)} then return false end
  if not Sc.GROUND[surf.get_tile(tx, ty).name] then return false end
  return not Sc.settled(x, y)
end

local function near_town(x, y, gap)
  for _, town in pairs(storage.towns or {}) do
    local p = town.position
    if p and math.abs(x - p.x) < gap and math.abs(y - p.y) < gap then return true end
  end
  return false
end

-- Has a company built anything near here?
local function near_works(surf, x, y, gap)
  local forces = {}
  for index in pairs(storage.companies or {}) do
    local force = game.forces[index]
    if force then forces[#forces + 1] = force end
  end
  if #forces == 0 then return false end
  for _, e in pairs(surf.find_entities_filtered{position = {x, y}, radius = gap, force = forces, limit = 8}) do
    if e.type ~= "character" then return true end
  end
  return false
end

local function players(surf)
  local out = {}
  for _, player in pairs(game.connected_players) do
    if player.surface == surf then out[#out + 1] = player end
  end
  return out
end

local function nearest_player(list, x, y)
  local best
  for _, player in ipairs(list) do
    local p = player.position
    local d = (p.x - x) ^ 2 + (p.y - y) ^ 2
    if not best or d < best then best = d end
  end
  return best and math.sqrt(best)
end

-- Herds -----------------------------------------------------------------------------------------

local function stay() return {type = defines.command.stop, distraction = defines.distraction.none} end
local function go(x, y)
  return {type = defines.command.compound, structure_type = defines.compound_command.return_last, commands = {
    {type = defines.command.go_to_location, destination = {x = x, y = y}, radius = 1, distraction = defines.distraction.none},
    stay()}}
end

local function add_animal(surf, herd, name, x, y)
  local at = surf.find_non_colliding_position(name, {x, y}, 5, 0.5)
  if not at then return nil end
  local e = surf.create_entity{name = name, position = at, force = "neutral", create_build_effect_smoke = false}
  if not e then return nil end
  e.destructible = false
  e.commandable.set_command(stay())
  herd.members[#herd.members + 1] = e
  return e
end

-- Put a herd down. Returns it, or nil if the ground there won't do.
function Wl.spawn(surf, kind, x, y)
  local def = K.kinds[kind]
  if not def or not open_range(surf, x, y) then return nil end
  local st = state()
  local herd = {id = st.next_herd, kind = kind, x = x, y = y, members = {}, state = "graze", surface_index = surf.index}
  for _ = 1, def.min + roll(def.max - def.min + 1) do
    local a = roll(360) / 360 * TWO_PI
    local r = math.sqrt(roll(1000) / 1000) * K.spread
    add_animal(surf, herd, def.adults[roll(#def.adults) + 1], x + math.cos(a) * r, y + math.sin(a) * r)
  end
  for _ = 1, roll(def.max_young + 1) do
    local a = roll(360) / 360 * TWO_PI
    add_animal(surf, herd, def.young, x + math.cos(a) * 2.5, y + math.sin(a) * 2.5)
  end
  if #herd.members == 0 then return nil end
  st.herds[herd.id] = herd
  st.next_herd = st.next_herd + 1
  return herd
end

local function remove_herd(herd)
  for _, e in ipairs(herd.members) do
    if e.valid then e.destroy() end
  end
  state().herds[herd.id] = nil
end

-- An animal has one set of pictures for grazing and another for running. Changing from one
-- to the other puts the other animal in its place.
local function change(herd, running)
  local surf = game.surfaces[herd.surface_index]
  local kept = {}
  for _, e in ipairs(herd.members) do
    if e.valid then
      local base = e.name:gsub("%-running$", "")
      local name = running and (base .. "-running") or base
      if name == e.name then
        kept[#kept + 1] = e
      else
        local p, o = e.position, e.orientation
        e.destroy()
        local n = surf.create_entity{name = name, position = p, force = "neutral", create_build_effect_smoke = false}
        if n then
          n.destructible = false
          n.orientation = o
          n.commandable.set_command(stay())
          kept[#kept + 1] = n
        end
      end
    end
  end
  herd.members = kept
end

-- Where a herd can run to from (x, y), heading away from (fx, fy): the first open ground
-- found, trying straight away first and then either side.
local function refuge(surf, x, y, fx, fy)
  local dx, dy = x - fx, y - fy
  local d = math.sqrt(dx * dx + dy * dy)
  if d < 0.01 then dx, dy, d = 1, 0, 1 end
  local base = math.atan2(dy, dx)
  for _, turn in ipairs({0, 0.6, -0.6, 1.2, -1.2, 1.9, -1.9}) do
    for _, far in ipairs({K.flee, K.flee * 0.6}) do
      local a = base + turn
      local tx, ty = x + math.cos(a) * far, y + math.sin(a) * far
      if open_range(surf, tx, ty) and not near_town(tx, ty, K.town_gap * 0.6) then return tx, ty end
    end
  end
  return nil
end

function Wl.scare(herd, fx, fy)
  local surf = game.surfaces[herd.surface_index]
  local tx, ty = refuge(surf, herd.x, herd.y, fx, fy)
  if not tx then return false end
  change(herd, true)
  for i, e in ipairs(herd.members) do
    local a = i * 2.399                                 -- spread round the place they are making for
    local r = 1.5 + (i % 4) * 1.3
    e.commandable.set_command(go(tx + math.cos(a) * r, ty + math.sin(a) * r))
  end
  herd.x, herd.y = tx, ty
  herd.state, herd.calm_at = "flee", game.tick + K.calm
  return true
end

-- What a herd would run from, if anything: a person, or a train on the move.
local function fright(surf, herd)
  local list = surf.find_entities_filtered{type = "character", position = {herd.x, herd.y}, radius = K.scare + K.spread, limit = 1}
  if list[1] then return list[1].position end
  for _, loco in pairs(surf.find_entities_filtered{type = "locomotive", position = {herd.x, herd.y}, radius = K.train_scare + K.spread, limit = 4}) do
    if loco.train and loco.train.speed ~= 0 then return loco.position end
  end
  return nil
end

local function tend(surf, herd, list)
  local kept = {}
  for _, e in ipairs(herd.members) do
    if e.valid then kept[#kept + 1] = e end
  end
  herd.members = kept
  local d = nearest_player(list, herd.x, herd.y)
  if #kept == 0 or (not herd.kept and (not d or d > K.despawn)) then remove_herd(herd) return end
  -- Out of everyone's sight a herd stands where it is: nothing frightens it, it doesn't graze,
  -- and nobody sees it not doing so. It is only settled again after a fright, so that whoever
  -- comes near doesn't find it frozen at a gallop. (A herd kept for the tests is always watched.)
  if not herd.kept and d > K.sight then
    if herd.state == "flee" and game.tick >= herd.calm_at then
      change(herd, false)
      herd.state = "graze"
    end
    return
  end
  local from = fright(surf, herd)
  if from then
    if herd.state ~= "flee" or game.tick > herd.calm_at - K.calm / 2 then Wl.scare(herd, from.x, from.y) end
    return
  end
  if herd.state == "flee" then
    if game.tick >= herd.calm_at then
      change(herd, false)
      herd.state = "graze"
    end
    return
  end
  -- Grazing. Now and then an animal ambles a few steps; now and then the whole herd drifts.
  if near_works(surf, herd.x, herd.y, K.works_gap) then
    -- a company has built here since: move off, quietly, or go
    local tx, ty = refuge(surf, herd.x, herd.y, herd.x + roll(21) - 10, herd.y + roll(21) - 10)
    if tx and not near_works(surf, tx, ty, K.works_gap) then herd.x, herd.y = tx, ty else remove_herd(herd) return end
  elseif chance(0.04) then
    local tx, ty = herd.x + roll(25) - 12, herd.y + roll(25) - 12
    if open_range(surf, tx, ty) and not near_town(tx, ty, K.town_gap) and not near_works(surf, tx, ty, K.works_gap) then herd.x, herd.y = tx, ty end
  end
  for _ = 1, 2 do
    local e = kept[roll(#kept) + 1]
    local dx, dy = e.position.x - herd.x, e.position.y - herd.y
    if chance(0.5) or dx * dx + dy * dy > (K.spread + 3) ^ 2 then
      local a = roll(360) / 360 * TWO_PI
      local r = math.sqrt(roll(1000) / 1000) * K.spread
      e.commandable.set_command(go(herd.x + math.cos(a) * r, herd.y + math.sin(a) * r))
    end
  end
end

local function kind_for(x, y)
  local region = Geo.region(x, y)
  local list = K.range[region]
  if not list then return nil end
  return list[roll(#list) + 1]
end

local function count_near(st, x, y, far)
  local n = 0
  for _, herd in pairs(st.herds) do
    if math.abs(herd.x - x) < far and math.abs(herd.y - y) < far then n = n + 1 end
  end
  return n
end

-- Look after the herds whose turn it is: those whose number leaves `turn` over when divided
-- by `turns`. Every herd has its turn once in C.WILDLIFE.check ticks, and a tick looks after
-- one herd, or now and then two, never all of them at once.
function Wl.tend_turn(turn, turns)
  local st = storage.wild
  if not (st and next(st.herds)) then return end
  local surf = game.surfaces[1]
  local list
  for id, herd in pairs(st.herds) do
    if id % turns == turn then
      list = list or players(surf)
      tend(surf, herd, list)
    end
  end
end

-- Once every couple of seconds: bring a herd on where a player on the range has none in sight.
-- One herd at most each time, and never more than C.WILDLIFE.max_herds in all. (Each player
-- used to be given one in the same tick, so that the herds could go past the limit by one for
-- every player but the first.) The players are offered one in turn, so that nobody waits on
-- another who is always given the first chance.
function Wl.bring_on()
  if not on() then return end
  local st = state()
  local herds = 0
  for _ in pairs(st.herds) do herds = herds + 1 end
  if herds >= K.max_herds then return end
  local surf = game.surfaces[1]
  local list = players(surf)
  local n = #list
  if n == 0 then return end
  local first = math.floor(game.tick / K.check) % n
  for k = 0, n - 1 do
    local player = list[(first + k) % n + 1]
    local p = player.position
    if count_near(st, p.x, p.y, K.despawn * 0.75) < K.herds_per_player and chance(0.35) then
      local a = roll(360) / 360 * TWO_PI
      local r = between(K.spawn_min, K.spawn_max)
      local x, y = p.x + math.cos(a) * r, p.y + math.sin(a) * r
      local kind = kind_for(x, y)
      if kind and open_range(surf, x, y) and not near_town(x, y, K.town_gap) and not near_works(surf, x, y, K.works_gap)
        and (nearest_player(list, x, y) or 0) >= K.spawn_min - 1 then
        if Wl.spawn(surf, kind, x, y) then return end
      end
    end
  end
end

-- Every herd looked after at once, and a herd brought on: for the tests.
function Wl.tick()
  local st = state()
  local surf = game.surfaces[1]
  local list = players(surf)
  local ids = {}
  for id in pairs(st.herds) do ids[#ids + 1] = id end
  table.sort(ids)
  for _, id in ipairs(ids) do
    if st.herds[id] then tend(surf, st.herds[id], list) end
  end
  Wl.bring_on()
end

-- Take every animal away (the setting was switched off).
function Wl.clear()
  local st = state()
  for _, herd in pairs(st.herds) do
    for _, e in ipairs(herd.members) do
      if e.valid then e.destroy() end
    end
  end
  st.herds = {}
  for _, h in ipairs(st.hawks) do
    if h.body.valid then h.body.destroy() end
    if h.shadow.valid then h.shadow.destroy() end
  end
  st.hawks = {}
  for _, w in ipairs(st.weeds) do
    if w.body.valid then w.body.destroy() end
    if w.shadow.valid then w.shadow.destroy() end
  end
  st.weeds = {}
end

-- Hawks and tumbleweed ------------------------------------------------------------------------------
-- Pictures the script moves, not things in the world: nothing can touch them.

local HAWK_HEIGHT = 9         -- drawn this many tiles up the screen from its shadow

function Wl.add_hawk(surf, x, y)
  local st = state()
  local hawk = {
    x = x, y = y, r = between(8, 15), a = roll(360) / 360 * TWO_PI, w = (roll(2) == 0 and 1 or -1) * between(0.0045, 0.007),
    leave = game.tick + 1800 + roll(3600), surface_index = surf.index,
  }
  hawk.shadow = rendering.draw_sprite{sprite = "gr-hawk-shadow", target = {x, y}, surface = surf, render_layer = "ground-patch-higher2",
    x_scale = 0.8, y_scale = 0.8}
  hawk.body = rendering.draw_animation{animation = "gr-hawk", target = {x, y - HAWK_HEIGHT}, surface = surf, render_layer = "air-object",
    animation_offset = roll(8)}
  st.hawks[#st.hawks + 1] = hawk
  return hawk
end

function Wl.add_weed(surf, x, y, vx, vy)
  local st = state()
  local weed = {x = x, y = y, vx = vx, vy = vy, born = game.tick, die = game.tick + 500 + roll(500), surface_index = surf.index}
  weed.shadow = rendering.draw_sprite{sprite = "gr-tumbleweed-shadow", target = {x, y + 0.25}, surface = surf, render_layer = "ground-patch-higher2"}
  weed.body = rendering.draw_animation{animation = "gr-tumbleweed", target = {x, y}, surface = surf, render_layer = "object",
    animation_speed = 0.35 * (math.abs(vx) + math.abs(vy)) / 0.1, animation_offset = roll(8)}
  st.weeds[#st.weeds + 1] = weed
  return weed
end

-- Every other tick, while there is anything to move.
function Wl.fly()
  local st = storage.wild
  if not st or (#st.hawks == 0 and #st.weeds == 0) then return end
  local tick = game.tick
  for i = #st.hawks, 1, -1 do
    local h = st.hawks[i]
    if not (h.body.valid and h.shadow.valid) or tick > h.leave + 900 then
      if h.body.valid then h.body.destroy() end
      if h.shadow.valid then h.shadow.destroy() end
      table.remove(st.hawks, i)
    else
      h.a = h.a + h.w * 2
      if tick > h.leave then h.r = h.r + 0.09 end       -- it widens its circle and is gone
      local x, y = h.x + math.cos(h.a) * h.r, h.y + math.sin(h.a) * h.r * 0.8
      -- which way it is heading, as the game counts it: 0 is north, turning clockwise
      local hx, hy = -math.sin(h.a) * h.w, math.cos(h.a) * 0.8 * h.w
      local o = (math.atan2(hx, -hy) / TWO_PI) % 1
      h.shadow.target = {x, y}
      h.shadow.orientation = o
      h.body.target = {x, y - HAWK_HEIGHT}
      h.body.orientation = o
    end
  end
  for i = #st.weeds, 1, -1 do
    local w = st.weeds[i]
    local gone = not (w.body.valid and w.shadow.valid) or tick > w.die
    if not gone then
      w.x, w.y = w.x + w.vx * 2, w.y + w.vy * 2
      if (tick - w.born) % 30 < 2 then
        -- it stops at water, at a wall, and at the edge of the map that has been made
        local surf = game.surfaces[w.surface_index]
        local tx, ty = math.floor(w.x), math.floor(w.y)
        gone = not surf.is_chunk_generated{math.floor(w.x / 32), math.floor(w.y / 32)} or not Sc.GROUND[surf.get_tile(tx, ty).name]
      end
    end
    if gone then
      if w.body.valid then w.body.destroy() end
      if w.shadow.valid then w.shadow.destroy() end
      table.remove(st.weeds, i)
    else
      local hop = math.abs(math.sin((tick - w.born) * 0.09)) * 0.35
      w.body.target = {w.x, w.y - 0.3 - hop}
      w.shadow.target = {w.x + hop * 0.5, w.y + 0.25}
    end
  end
end

-- Once a second: hawks, tumbleweed, and the sounds of the night, for each player out of doors.
function Wl.ambience()
  if not on() then return end
  local st = state()
  local surf = game.surfaces[1]
  local dark = surf.darkness > 0.55
  if dark and (not st.crickets or game.tick >= st.crickets) then
    st.crickets = game.tick + 715               -- the recording is twelve seconds long and joins end to end
    for _, player in ipairs(players(surf)) do
      if Geo.is_land(math.floor(player.position.x), math.floor(player.position.y)) then player.play_sound{path = "gr-crickets"} end
    end
  end
  for _, player in ipairs(players(surf)) do
    local p = player.position
    if dark then
      if chance(60 / K.coyote_every) then
        local a = roll(360) / 360 * TWO_PI
        player.play_sound{path = "gr-coyote", position = {p.x + math.cos(a) * 30, p.y + math.sin(a) * 30}}
      end
    else
      if #st.hawks < 4 and chance(60 / K.hawk_every) and not near_town(p.x, p.y, 40) then
        local x, y = p.x + roll(41) - 20, p.y + roll(31) - 15
        if Geo.is_land(math.floor(x), math.floor(y)) then
          Wl.add_hawk(surf, x, y)
          if chance(0.6) then player.play_sound{path = "gr-hawk", position = {x, y}} end
        end
      end
      if #st.weeds < 6 and chance(60 / K.weed_every) then
        local region = Geo.region(p.x, p.y)
        if K.weed_regions[region] then
          -- the wind is from the west, give or take, and holds for the day
          local wind = (math.floor(game.tick / surf.ticks_per_day) * 0.7) % 1.2 - 0.6
          local speed = between(0.07, 0.12)
          local vx, vy = math.cos(wind) * speed, math.sin(wind) * speed
          local x, y = p.x - vx * 320 + (roll(21) - 10) * math.abs(vy) * 4, p.y - vy * 320 + roll(31) - 15
          if Sc.GROUND[surf.get_tile(math.floor(x), math.floor(y)).name] == "dry" and not near_town(x, y, 30) then
            Wl.add_weed(surf, x, y, vx, vy)
          end
        end
      end
    end
  end
end

-- An engine whistles as it pulls out of a station.
function Wl.on_train_changed_state(e)
  local train = e.train
  if not (train and train.valid) then return end
  if e.old_state ~= defines.train_state.wait_station or train.state ~= defines.train_state.on_the_path then return end
  local loco = train.locomotives.front_movers[1] or train.locomotives.back_movers[1]
  if not loco then return end
  loco.surface.play_sound{path = "gr-whistle", position = loco.position}
end

function Wl.setting_changed()
  if not on() then Wl.clear() end
end

function Wl.init()
  state()
end

return Wl
