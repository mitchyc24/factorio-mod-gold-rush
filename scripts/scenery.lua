-- Scenery: what grows on the range, the telegraph along the track, and the lamps and bells of
-- the towns. All of it is for looking at. Nothing here can be walked into, built against,
-- picked up or sold; whatever stands where a company builds is cleared away.
--
-- The range is dressed a chunk at a time, when the chunk is made (scripts/world.lua). What goes
-- where is worked out from the place alone, so every game has the same cactus on the same spot.
-- The map generator's own terrain and trees are left exactly as they were.
local C = require("scripts.config")
local Geo = require("scripts.geo")
local St = require("scripts.station")
local Sc = {}

local S = C.SCENERY
local PROPS = {"gr-saguaro", "gr-prickly-pear", "gr-snag", "gr-hoodoo", "gr-skull", "gr-wagon-wreck"}
local DECOR = {"gr-sagebrush", "gr-grass-tuft", "gr-stones", "gr-lupines", "gr-poppies", "gr-sunflowers", "gr-wildflowers"}
local POLES = {"gr-telegraph-pole-1", "gr-telegraph-pole-2", "gr-telegraph-pole-3", "gr-telegraph-pole-4"}
local LAMP = "gr-street-lamp"
local IS_PROP, IS_DECOR = {}, {}
for _, n in ipairs(PROPS) do IS_PROP[n] = true end
for _, n in ipairs(DECOR) do IS_DECOR[n] = true end
-- everything of ours that gives way to a building
local GIVES_WAY = {}
for _, n in ipairs(PROPS) do GIVES_WAY[#GIVES_WAY + 1] = n end
for _, n in ipairs(POLES) do GIVES_WAY[#GIVES_WAY + 1] = n end

-- The ground a tile is, for what will grow on it. Anything not listed (water, paving) is bare.
local GROUND = {landfill = "dry", ["dry-dirt"] = "dry"}
for i = 1, 4 do GROUND["grass-" .. i] = "green" end
for i = 1, 7 do GROUND["dirt-" .. i] = "dry" end
for i = 1, 3 do GROUND["sand-" .. i] = "dry" end
for i = 0, 3 do GROUND["red-desert-" .. i] = "dry" end

local function hash(x, y, i)
  return (x * 73856093 + y * 19349663 + i * 83492791 + 1013904223) % 2147483647
end

local function state()
  if not storage.scenery then storage.scenery = {queue = {}, poles = {}} end
  return storage.scenery
end

-- Land that is spoken for: a town, a claim, or a parcel. Nothing is scattered there.
local function settled(x, y)
  local pos = {x = x, y = y}
  for _, c in ipairs(storage.claims or {}) do
    if math.abs(x - c.centre.x) <= c.half + 1 and math.abs(y - c.centre.y) <= c.half + 1 then return true end
  end
  for _, p in pairs(storage.parcels or {}) do
    if math.abs(x - p.centre.x) <= p.half + 1 and math.abs(y - p.centre.y) <= p.half + 1 then return true end
  end
  for _, town in pairs(storage.towns or {}) do
    if town.position and St.in_limits(town, pos) then return true end
  end
  return false
end
Sc.settled = settled

-- Is any spoken-for land near enough to a chunk to matter? Most chunks are nowhere near any.
local function near_settled(left, top)
  local cx, cy = left + 16, top + 16
  for _, c in ipairs(storage.claims or {}) do
    if math.abs(cx - c.centre.x) <= c.half + 18 and math.abs(cy - c.centre.y) <= c.half + 18 then return true end
  end
  for _, p in pairs(storage.parcels or {}) do
    if math.abs(cx - p.centre.x) <= p.half + 18 and math.abs(cy - p.centre.y) <= p.half + 18 then return true end
  end
  local far = St.reach() + 18
  for _, town in pairs(storage.towns or {}) do
    if town.position and math.abs(cx - town.position.x) <= far and math.abs(cy - town.position.y) <= far then return true end
  end
  return false
end

local function stand(surf, name, x, y, h)
  local e = surf.create_entity{name = name, position = {x, y}, force = "neutral", create_build_effect_smoke = false}
  if e then
    e.destructible = false
    e.minable_flag = false
    e.graphics_variation = h % S.variations[name] + 1
  end
  return e
end

-- Dress one chunk. `careful` is for a chunk that has been lived in (an older save): there,
-- nothing is put where anything already stands.
function Sc.dress(surf, cx, cy, careful)
  local left, top = cx * 32, cy * 32
  if not Geo.is_land(left + 16, top + 16) and not Geo.is_land(left, top) and not Geo.is_land(left + 31, top + 31) then return 0 end
  local region, _, lon = Geo.region(left + 16, top + 16)
  local list = S.dress[region]
  if not list then return 0 end
  local check = careful or near_settled(left, top)
  local decor, placed = {}, 0
  local function spot(name, salt, i)
    local h = hash(cx * 7 + salt, cy * 13 + i, salt * 31 + i)
    local x = left + (h % 512) / 16
    local y = top + (math.floor(h / 512) % 512) / 16
    return x, y, math.floor(h / 262144)
  end
  local function free(x, y, r)
    return surf.count_entities_filtered{area = {{x - r, y - r}, {x + r, y + r}}, limit = 1} == 0
  end
  local function put(name, ground, x, y, h)
    local kind = GROUND[surf.get_tile(math.floor(x), math.floor(y)).name]
    if not kind or (ground and ground ~= kind) then return end
    if check and settled(x, y) then return end
    if IS_DECOR[name] then
      if careful and not free(x, y, 1.2) then return end
      decor[#decor + 1] = {name = name, position = {x, y}, amount = 1}
      placed = placed + 1
    else
      -- nothing that stands up is put on a mountainside, among trees or against anything else
      if Geo.is_mountain(math.floor(x), math.floor(y)) then return end
      local r = (name == "gr-hoodoo" or name == "gr-wagon-wreck") and 1.6 or 0.8
      if not free(x, y, r) then return end
      if stand(surf, name, x, y, h) then placed = placed + 1 end
      if name == "gr-hoodoo" then
        -- the pillars stand in twos and threes
        for k = 1, h % 3 do
          local ox, oy = ((h + k * 37) % 50) / 10 - 2.5, ((h + k * 91) % 40) / 10 - 2.0
          local nx, ny = x + ox + (ox < 0 and -1.2 or 1.2), y + oy
          local g = GROUND[surf.get_tile(math.floor(nx), math.floor(ny)).name]
          if g == "dry" and free(nx, ny, 1.2) and not (check and settled(nx, ny)) and stand(surf, name, nx, ny, h + k) then placed = placed + 1 end
        end
      end
    end
  end
  for salt, item in ipairs(list) do
    local name, per, ground = item[1], item[2], item[3]
    local n = math.floor(per)
    if (hash(cx, cy, salt + 400) % 1000) / 1000 < per - n then n = n + 1 end
    for i = 1, n do
      local x, y, h = spot(name, salt, i)
      put(name, ground, x, y, h)
    end
  end
  if lon < -95 and (hash(cx, cy, 977) % 10000) / 10000 < S.wreck then
    local x, y, h = spot("gr-wagon-wreck", 61, 1)
    put("gr-wagon-wreck", nil, x, y, h)
  end
  if #decor > 0 then surf.create_decoratives{check_collision = true, decoratives = decor} end
  return placed
end

-- Take the scenery off a piece of land: where a town, a claim or a parcel is laid out.
function Sc.clear(surf, area)
  for _, e in pairs(surf.find_entities_filtered{area = area, name = GIVES_WAY}) do e.destroy() end
  surf.destroy_decoratives{area = area, name = DECOR}
end

-- Whatever of ours stands where something has just been built gives way to it.
function Sc.on_built(entity)
  if not (entity and entity.valid) then return end
  local type = entity.type
  if type == "entity-ghost" or type == "tile-ghost" or type == "character" then return end
  local b = entity.bounding_box
  local area = {{b.left_top.x - 0.3, b.left_top.y - 0.3}, {b.right_bottom.x + 0.3, b.right_bottom.y + 0.3}}
  local surf = entity.surface
  for _, e in pairs(surf.find_entities_filtered{area = area, name = GIVES_WAY}) do
    if e ~= entity then e.destroy() end
  end
  -- (the game clears what lies on the ground from under some buildings but not all)
  surf.destroy_decoratives{area = b, name = DECOR}
end

-- An older save: its chunks were made before there was any scenery. They are dressed a few at
-- a time, so that loading the save doesn't stall.
function Sc.catch_up()
  local st = state()
  if st.caught_up then return 0 end
  st.caught_up = true
  local surf = game.surfaces[1]
  for chunk in surf.get_chunks() do
    if surf.is_chunk_generated(chunk) then st.queue[#st.queue + 1] = {chunk.x, chunk.y} end
  end
  return #st.queue
end

function Sc.work()
  local st = state()
  local q = st.queue
  if #q == 0 then return end
  local surf = game.surfaces[1]
  for _ = 1, math.min(S.catch_up, #q) do
    local c = table.remove(q)
    if surf.is_chunk_generated{c[1], c[2]} then Sc.dress(surf, c[1], c[2], true) end
  end
end

-- The telegraph ---------------------------------------------------------------------------------
-- A pole stands beside straight track a company lays, one every so often, and wire is strung
-- from each to the next. It follows the track: take up the rail and its pole goes with it.

local function poles_on() return settings.global["gr-telegraph-poles"].value end

-- Where the pole of this rail would stand, and which way its arms lie; nil if it has none.
local function pole_site(rail)
  if rail.type ~= "straight-rail" then return nil end
  local p, d = rail.position, rail.direction
  local every, aside = S.pole_every / 2, S.pole_aside
  if d == defines.direction.north or d == defines.direction.south then
    if math.floor(p.y / 2) % every ~= 0 then return nil end
    return {x = p.x + aside, y = p.y}, 1
  elseif d == defines.direction.east or d == defines.direction.west then
    if math.floor(p.x / 2) % every ~= 0 then return nil end
    return {x = p.x, y = p.y - aside}, 2
  end
  -- a diagonal: each piece is a step of two tiles along and two up or down
  if math.floor(p.x / 2) % (every - 2) ~= 0 then return nil end
  local k = aside * 0.7071
  if d == defines.direction.northeast or d == defines.direction.southwest then
    return {x = p.x + k, y = p.y + k}, 3          -- track running north-east: the pole to its south-east
  end
  return {x = p.x + k, y = p.y - k}, 4            -- track running south-east: the pole to its north-east
end

local function copper(pole) return pole.get_wire_connector(defines.wire_connector_id.pole_copper, true) end

local function string_wire(pole)
  local surf, p = pole.surface, pole.position
  local nearest, nd, across, ad
  for _, other in pairs(surf.find_entities_filtered{name = POLES, position = p, radius = S.pole_reach}) do
    if other ~= pole then
      local dx, dy = other.position.x - p.x, other.position.y - p.y
      local d = dx * dx + dy * dy
      if not nd or d < nd then nearest, nd = other, d end
    end
  end
  if not nearest then return 0 end
  local n = copper(pole).connect_to(copper(nearest), false, defines.wire_origin.script) and 1 or 0
  -- and the nearest on the other side, so that the line runs on through
  local ux, uy = nearest.position.x - p.x, nearest.position.y - p.y
  for _, other in pairs(surf.find_entities_filtered{name = POLES, position = p, radius = S.pole_reach}) do
    if other ~= pole and other ~= nearest then
      local dx, dy = other.position.x - p.x, other.position.y - p.y
      local d = dx * dx + dy * dy
      if dx * ux + dy * uy < 0 and (not ad or d < ad) then across, ad = other, d end
    end
  end
  if across and copper(pole).connect_to(copper(across), false, defines.wire_origin.script) then n = n + 1 end
  return n
end

-- Give a newly laid rail its pole, if it is due one and there is room.
function Sc.rail_built(rail)
  if not (rail and rail.valid and rail.type == "straight-rail") then return nil end
  -- The telegraph belongs to the map of North America, the mod's own surface (scripts/world.lua
  -- shapes surface 1 alone). A planet or a space platform of the expansion has none.
  if rail.surface_index ~= 1 then return nil end
  if not poles_on() or not (storage.companies and storage.companies[rail.force.index]) then return nil end
  local st = state()
  if st.poles[rail.unit_number] then return nil end
  local at, way = pole_site(rail)
  if not at then return nil end
  local surf = rail.surface
  if surf.get_tile(math.floor(at.x), math.floor(at.y)).collides_with("water_tile") then return nil end
  for _, town in pairs(storage.towns or {}) do
    if town.position and St.in_limits(town, at) then return nil end
  end
  if surf.count_entities_filtered{name = POLES, position = at, radius = S.pole_clear, limit = 1} > 0 then return nil end
  for _, e in pairs(surf.find_entities_filtered{area = {{at.x - 0.45, at.y - 0.45}, {at.x + 0.45, at.y + 0.45}}}) do
    -- a pole stands among trees, and an animal will move; anything else has the spot
    if IS_PROP[e.name] then e.destroy() elseif e.type ~= "unit" and e.type ~= "tree" then return nil end
  end
  local pole = surf.create_entity{name = POLES[way], position = at, force = "neutral", create_build_effect_smoke = false}
  if not pole then return nil end
  pole.destructible = false
  pole.minable_flag = false
  st.poles[rail.unit_number] = pole
  string_wire(pole)
  return pole
end

function Sc.rail_removed(rail)
  if not (rail and rail.valid and rail.unit_number) then return end
  local st = state()
  local pole = st.poles[rail.unit_number]
  if pole then
    st.poles[rail.unit_number] = nil
    if pole.valid then pole.destroy() end
  end
end

-- Every company's track, gone over again: when the mod is added to a game already under way,
-- or the setting is switched.
function Sc.string_all()
  local st = state()
  for unit, pole in pairs(st.poles) do
    if pole.valid then pole.destroy() end
    st.poles[unit] = nil
  end
  -- any left over that nothing remembers
  for _, surf in pairs(game.surfaces) do
    for _, pole in pairs(surf.find_entities_filtered{name = POLES}) do pole.destroy() end
  end
  if not poles_on() then return 0 end
  local n = 0
  local surf = game.surfaces[1]
  for index in pairs(storage.companies or {}) do
    local force = game.forces[index]
    if force then
      local rails = surf.find_entities_filtered{type = "straight-rail", force = force}
      -- in the order a line would be laid, so the wire runs from pole to pole along it
      table.sort(rails, function(a, b)
        if a.position.x ~= b.position.x then return a.position.x < b.position.x end
        if a.position.y ~= b.position.y then return a.position.y < b.position.y end
        return a.unit_number < b.unit_number
      end)
      for _, rail in ipairs(rails) do
        if Sc.rail_built(rail) then n = n + 1 end
      end
    end
  end
  return n
end

-- Towns -------------------------------------------------------------------------------------------

-- Street lamps down each row of a town. They light themselves at dusk.
function Sc.light_town(surf, pos)
  local reach = C.STATION.half - 1
  for _, e in pairs(surf.find_entities_filtered{name = LAMP, area = {{pos.x - reach, pos.y - reach}, {pos.x + reach, pos.y + reach}}}) do e.destroy() end
  local n = 0
  for _, row in ipairs(S.lamps) do
    -- a row of lamps only where there is a row of buildings for it to stand in front of
    local y = pos.y + row[1]
    local fronts = surf.count_entities_filtered{type = "simple-entity-with-owner", force = "neutral",
      area = {{pos.x - reach, y - S.lamp_row[1]}, {pos.x + reach, y - S.lamp_row[2]}}}
    for _, dx in ipairs(fronts >= 2 and row[2] or {}) do
      local x = pos.x + dx
      if surf.count_entities_filtered{area = {{x - 0.7, y - 0.7}, {x + 0.7, y + 0.7}}, limit = 1} == 0 then
        local lamp = surf.create_entity{name = LAMP, position = {x, y}, force = "neutral", create_build_effect_smoke = false}
        if lamp then
          lamp.destructible = false
          lamp.minable_flag = false
          n = n + 1
        end
      end
    end
  end
  return n
end

-- Noon: the church bell, three strokes, in every town where there is somebody to hear it.
function Sc.bells()
  local st = state()
  local surf = game.surfaces[1]
  local now = surf.daytime
  local last = st.daytime or now
  st.daytime = now
  if last > 0.5 and now < 0.5 then st.strokes, st.next_stroke = 3, game.tick end      -- the day has come round to noon
  if not st.strokes or st.strokes <= 0 or game.tick < st.next_stroke then return 0 end
  st.strokes, st.next_stroke = st.strokes - 1, game.tick + 180
  local rung = 0
  for _, player in pairs(game.connected_players) do
    if player.surface == surf then
      local p = player.position
      local church = surf.find_entities_filtered{name = "gr-church", position = p, radius = S.bell_reach, limit = 1}[1]
      if church then
        player.play_sound{path = "gr-bell", position = church.position}
        rung = rung + 1
      end
    end
  end
  return rung
end

-- A game begun with an older version: dress the country it has already opened up, string the
-- telegraph along the track it has already laid, and light its towns. Each is done once.
function Sc.upgrade()
  local st = state()
  local chunks = Sc.catch_up()
  local poles, lamps = 0, 0
  if not st.strung then
    st.strung = true
    poles = Sc.string_all()
  end
  if not st.home_only then
    -- An older version strung poles beside track on any surface: they are taken down from all
    -- but the map's own, and forgotten.
    st.home_only = true
    for _, surf in pairs(game.surfaces) do
      if surf.index ~= 1 then
        for _, pole in pairs(surf.find_entities_filtered{name = POLES}) do pole.destroy() end
      end
    end
    for unit, pole in pairs(st.poles) do
      if not pole.valid then st.poles[unit] = nil end
    end
  end
  if not st.lit then
    st.lit = true
    for _, town in pairs(storage.towns or {}) do
      if town.position then lamps = lamps + Sc.light_town(game.surfaces[town.surface_index], town.position) end
    end
  end
  return chunks, poles, lamps
end

-- `new`: a game begun with this version has nothing to catch up on.
function Sc.init(new)
  local st = state()
  if new then st.caught_up, st.strung, st.lit, st.home_only = true, true, true, true end
end

Sc.POLES, Sc.PROPS, Sc.DECOR, Sc.GROUND = POLES, PROPS, DECOR, GROUND
return Sc
