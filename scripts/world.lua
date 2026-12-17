-- Builds the gold field, the towns and the parcels, and keeps the map free of stray ore and biters.
local C = require("scripts.config")
local Geo = require("scripts.geo")
local St = require("scripts.station")
local PLANS = require("scripts.townplans")
local Sc = require("scripts.scenery")
local E = require("scripts.economy")
local Dep = require("scripts.deposit")
local W = {}

local REMOVED_CONTROLS = {"iron-ore", "copper-ore", "coal", "stone", "uranium-ore", "crude-oil", "enemy-base", "water"}
local NATURAL_WATER = {"water", "deepwater", "water-green", "deepwater-green"}
local ENEMY_TYPES = {"unit-spawner", "turret", "unit", "segmented-unit", "spider-unit"}
local CLEANED = {"resource"}
for _, t in ipairs(ENEMY_TYPES) do CLEANED[#CLEANED + 1] = t end
local FOR_SALE = {r = 0.9, g = 0.9, b = 0.9, a = 0.7}
local OWNED = {r = 1, g = 0.8, b = 0.1, a = 0.8}

-- What is under each parcel goes by the map's seed (scripts/deposit.lua). Worked out here and
-- nowhere else, so a new game and an older one put right get the same ground from the same map.
local function deposit_seed(mgs) return mgs.seed % 2147483647 end

local function is_water(tile) return tile.collides_with("water_tile") end

local function clear_area(surf, area)
  for _, e in pairs(surf.find_entities(area)) do
    if e.valid and e.type ~= "character" then e.destroy() end
  end
  Sc.clear(surf, area)
end

local function fill_water(surf, centre, h)
  local fill = {}
  for x = centre.x - h, centre.x + h - 1 do
    for y = centre.y - h, centre.y + h - 1 do
      if is_water(surf.get_tile(x, y)) then fill[#fill + 1] = {name = "landfill", position = {x, y}} end
    end
  end
  if #fill > 0 then surf.set_tiles(fill) end
end

-- Shaping -----------------------------------------------------------------------------------
-- Every chunk is cut to the coastline once: sea and rivers where the map says, dry land
-- elsewhere, and rocks strewn over the mountains.

local function hash(x, y, i)
  return (x * 73856093 + y * 19349663 + i * 83492791 + 1013904223) % 2147483647
end

local function shape_chunk(surf, cx, cy)
  local key = cx .. ":" .. cy
  if storage.shaped[key] then return end
  storage.shaped[key] = true
  local left, top = cx * 32, cy * 32
  local area = {{left, top}, {left + 32, top + 32}}
  local tiles = Geo.water_tiles(left, top) or {}
  for _, t in pairs(surf.find_tiles_filtered{area = area, name = NATURAL_WATER}) do
    local p = t.position
    if Geo.is_land(p.x, p.y) then tiles[#tiles + 1] = {name = "landfill", position = {p.x, p.y}} end
  end
  if #tiles > 0 then surf.set_tiles(tiles) end
  W.clean_area(surf, area)
  for qx = 0, 1 do
    for qy = 0, 1 do
      local bx, by = left + qx * 16, top + qy * 16
      if Geo.is_mountain(bx + 8, by + 8) then
        for i = 1, C.MOUNTAIN_ROCKS do
          local h = hash(bx, by, i)
          local x, y = bx + h % 16, by + math.floor(h / 16) % 16
          local name = (h % 3 == 0) and "huge-rock" or "big-rock"
          if Geo.is_land(x, y) and surf.can_place_entity{name = name, position = {x, y}} then
            surf.create_entity{name = name, position = {x, y}}
          end
        end
      end
    end
  end
  -- What grows there (scripts/scenery.lua).
  Sc.dress(surf, cx, cy)
end

local function generate(surf, centre, half)
  local r = math.ceil(half / 32)
  surf.request_to_generate_chunks(centre, r)
  surf.force_generate_chunk_requests()
  local cx, cy = math.floor(centre.x / 32), math.floor(centre.y / 32)
  for x = cx - r, cx + r do
    for y = cy - r, cy + r do
      if surf.is_chunk_generated{x, y} then shape_chunk(surf, x, y) end
    end
  end
end

-- The nearest spot to pos where a square of this half-width stands on dry land.
local function find_land(pos, half)
  local function dry(x, y)
    for dx = -1, 1 do
      for dy = -1, 1 do
        if not Geo.is_land(x + dx * half, y + dy * half) then return false end
      end
    end
    return true
  end
  if dry(pos.x, pos.y) then return pos end
  for r = 4, 120, 4 do
    for dx = -r, r, 4 do
      for dy = -r, r, 4 do
        if math.max(math.abs(dx), math.abs(dy)) == r and dry(pos.x + dx, pos.y + dy) then
          return {x = pos.x + dx, y = pos.y + dy}
        end
      end
    end
  end
  return pos
end

local function on_deeded_land(pos)
  for _, c in ipairs(storage.claims) do
    if math.abs(pos.x - c.centre.x) <= c.half and math.abs(pos.y - c.centre.y) <= c.half then return true end
  end
  for _, p in pairs(storage.parcels) do
    if not p.open and math.abs(pos.x - p.centre.x) <= p.half and math.abs(pos.y - p.centre.y) <= p.half then return true end
  end
  return false
end

-- Remove anything the map generator placed that Gold Rush doesn't allow. Ore we placed
-- ourselves is always on a claim or a parcel, and is left alone. The map generator is told not
-- to make ore or biters on Nauvis at all (data-final-fixes.lua, W.init), so this finds nothing
-- as a rule: it is one search of the chunk, for a game set up otherwise.
function W.clean_area(surf, area)
  for _, e in pairs(surf.find_entities_filtered{area = area, type = CLEANED}) do
    if e.type == "resource" then
      if not on_deeded_land(e.position) then e.destroy() end
    elseif e.force.name == "enemy" then
      e.destroy()   -- (the wildlife of scripts/wildlife.lua belongs to nobody, and stays)
    end
  end
end

local function place_vein(surf, name, left, top, w, h, amount)
  clear_area(surf, {{left - 1, top - 1}, {left + w + 1, top + h + 1}})
  for x = left, left + w - 1 do
    for y = top, top + h - 1 do
      surf.create_entity{name = name, position = {x + 0.5, y + 0.5}, amount = amount}
    end
  end
end


-- Claims ------------------------------------------------------------------------------------

-- Claims are handed out around the first one, nearest free spot first: clear of water, towns,
-- parcels and each other.
local CLAIM_STEP = 16
local CELLS = {}
for i = -32, 32 do
  for j = -32, 32 do CELLS[#CELLS + 1] = {i, j} end
end
table.sort(CELLS, function(a, b)
  local da, db = a[1] * a[1] + a[2] * a[2], b[1] * b[1] + b[2] * b[2]
  if da ~= db then return da < db end
  if a[2] ~= b[2] then return a[2] < b[2] end
  return a[1] < b[1]
end)

-- built_over: don't mind what companies have built there.
local function claim_site_free(c, built_over)
  local h = C.CLAIM_HALF
  if not Geo.is_land(c.x, c.y) then return false end
  for _, other in ipairs(storage.claims) do
    if math.abs(c.x - other.centre.x) < C.CLAIM_SPACING and math.abs(c.y - other.centre.y) < C.CLAIM_SPACING then return false end
  end
  for _, p in pairs(storage.parcels) do
    local gap = p.half + h + 8
    if math.abs(c.x - p.centre.x) < gap and math.abs(c.y - p.centre.y) < gap then return false end
  end
  for _, town in pairs(storage.towns) do
    if town.position and St.touches(town.position, c, h, 6) then return false end
  end
  if built_over then return true end
  -- A claim is not staked over what a company has already built: its track out of the gold
  -- field would be torn up for the newcomer's vein. Ghosts cost nothing to scatter about and
  -- don't count.
  local surf = game.surfaces[1]
  local area = {{c.x - h, c.y - h}, {c.x + h, c.y + h}}
  for fi in pairs(storage.companies or {}) do
    local force = game.forces[fi]
    if force then
      for _, e in pairs(surf.find_entities_filtered{area = area, force = force}) do
        if e.type ~= "character" and e.type ~= "entity-ghost" and e.type ~= "tile-ghost" then return false end
      end
    end
  end
  return true
end

W.claim_site_free = claim_site_free

-- The free site nearest the middle of the gold field. Sites a company has built on are passed
-- over. Only if every site left has been built on is one of those cleared for the claim, so
-- nobody can keep newcomers out by scattering track over the field.
local function next_claim_centre()
  local o = storage.origin
  for pass = 1, 2 do
    for _, cell in ipairs(CELLS) do
      local c = {x = o.x + cell[1] * CLAIM_STEP, y = o.y + cell[2] * CLAIM_STEP}
      if claim_site_free(c, pass == 2) then return c end
    end
  end
  error("Gold Rush: the gold field is full")   -- some two thousand claims
end

function W.build_claim(force)
  local surf = game.surfaces[1]
  local slot = #storage.claims
  local centre, h = next_claim_centre(), C.CLAIM_HALF
  generate(surf, centre, h)
  fill_water(surf, centre, h)
  Sc.clear(surf, {{centre.x - h - 1, centre.y - h - 1}, {centre.x + h + 1, centre.y + h + 1}})

  -- The vein: thin, so only a handful of drills fit on it.
  local v = C.VEIN
  local vx, vy = centre.x + v.x, centre.y + v.y
  place_vein(surf, "gr-gold-ore", vx, vy, v.w, v.h, v.amount)

  -- Rocks crowd the claim. Positions come from a fixed sequence, so every claim is alike.
  local seed = 12345
  local function next_int(n) seed = (seed * 1103515245 + 12345) % 2147483648; return seed % n end
  for i = 1, 40 do
    local x = centre.x - h + 2 + next_int(2 * h - 4)
    local y = centre.y - h + 2 + next_int(2 * h - 4)
    local near_spawn = math.abs(x - centre.x) < 5 and math.abs(y - centre.y) < 5
    local near_vein = x > vx - 4 and x < vx + v.w + 4 and y > vy - 4 and y < vy + v.h + 4
    local name = (i % 3 == 0) and "huge-rock" or "big-rock"
    if not near_spawn and not near_vein and surf.can_place_entity{name = name, position = {x, y}} then
      surf.create_entity{name = name, position = {x, y}}
    end
  end

  rendering.draw_rectangle{
    surface = surf, color = OWNED, width = 3, filled = false, draw_on_ground = true,
    left_top = {centre.x - h, centre.y - h}, right_bottom = {centre.x + h, centre.y + h},
  }
  local claim = {centre = centre, half = h, force_index = force.index, slot = slot}
  storage.claims[#storage.claims + 1] = claim
  return claim
end

-- Towns -------------------------------------------------------------------------------------

local function scenery(surf, name, x, y)
  local e = surf.create_entity{name = name, position = {x, y}, force = "neutral"}
  if e then
    e.destructible = false
    e.minable_flag = false
  end
end

local function odd(x) x = math.floor(x); return (x % 2 == 0) and x + 1 or x end

-- The ground of a town: stone all over, or its own earth with stone streets (scripts/townplans.lua).
local function pave_town(surf, def, pos)
  local plan = PLANS[def.id]
  local pave, tiles = C.STATION.half - 2, {}
  for x = pos.x - pave, pos.x + pave do
    for y = pos.y - pave, pos.y + pave do tiles[#tiles + 1] = {name = plan.ground or "stone-path", position = {x, y}} end
  end
  surf.set_tiles(tiles)
  tiles = {}
  for _, s in ipairs(plan.streets) do
    for x = s[1], s[3] do
      for y = s[2], s[4] do tiles[#tiles + 1] = {name = "stone-path", position = {pos.x + x, pos.y + y}} end
    end
  end
  if #tiles > 0 then surf.set_tiles(tiles) end
end

local function raise_buildings(surf, def, pos)
  for _, b in ipairs(PLANS[def.id].buildings) do scenery(surf, b[1], pos.x + b[2], pos.y + b[3]) end
  Sc.light_town(surf, pos)
end

-- Which way the trains run round the towns' stations: counter-clockwise, keeping to the right,
-- in every new game; clockwise, keeping to the left, in a game begun before the stations had
-- ports, unless it has been turned round since (W.turn_stations).
function W.clockwise() return storage.station_hand == "left" end

-- Where a town stands: at its place on the map, or the nearest dry ground to it.
local function town_site(def)
  local pos = find_land(Geo.tile(def.lat, def.lon), math.ceil(C.TOWN_HALF))
  return {x = odd(pos.x), y = odd(pos.y)}   -- station track sits on the rail grid
end

-- A town's label in the world: its name (drawn once, when the town is built), and under it a
-- badge with the town's level and a line with how many live there. The badge and the population
-- are drawn again only when the town grows (W.town_grew), never on a timer.
local BADGE = {r = 0.45, g = 0.3, b = 0.05, a = 0.95}
local BADGE_RIM = {r = 1, g = 0.8, b = 0.3}
local LABEL_TEXT = {r = 1, g = 0.9, b = 0.6}

local function thousands(n)
  local s = tostring(math.floor(n))
  return (s:reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", ""))
end
W.thousands = thousands

local function draw_badge(def, town)
  for _, obj in pairs(town.badge or {}) do
    if obj.valid then obj.destroy() end
  end
  local surf, pos = game.surfaces[town.surface_index], town.position
  if not (surf and pos) then town.badge = nil return end
  local x, y = pos.x + 0.5, pos.y + 6.9
  town.badge = {
    rendering.draw_circle{surface = surf, target = {x, y}, radius = 0.9, color = BADGE, filled = true},
    rendering.draw_circle{surface = surf, target = {x, y}, radius = 0.9, color = BADGE_RIM, width = 3, filled = false},
    rendering.draw_text{surface = surf, target = {x, y}, text = tostring(town.level), color = {r = 1, g = 1, b = 1},
      scale = 1.8, alignment = "center", vertical_alignment = "middle"},
    rendering.draw_text{surface = surf, target = {x, y + 1.1}, color = LABEL_TEXT, scale = 1.4, alignment = "center",
      text = {"gold-rush.town-label-population", thousands(E.population(def.id))}},
  }
end

-- The text and icon of a town's tag on the map: its level is the icon, a number on a signal.
local function town_tag(def)
  local town = storage.towns[def.id]
  local level = math.max(1, math.min(9, town.level))
  local text = def.name .. " (" .. def.kind_label .. (def.bank and ", bank" or "") .. ") · pop. " .. thousands(E.population(def.id))
  return text, {type = "virtual", name = "signal-" .. level}
end

-- Is this a town's map tag? Older versions marked them with the trading post or a gold bar.
local function is_town_icon(icon)
  if not icon then return false end
  if icon.type == "virtual" then return icon.name ~= nil and icon.name:match("^signal%-%d$") ~= nil end
  return icon.name == "gr-trading-post" or icon.name == C.GOLD_BAR
end

local function build_town(surf, def)
  local reach = math.ceil(C.TOWN_HALF)
  local pos = town_site(def)
  generate(surf, pos, St.reach())
  clear_area(surf, {{pos.x - reach, pos.y - reach}, {pos.x + reach, pos.y + reach}})
  fill_water(surf, pos, reach + 1)
  -- The waiting bays reach out beyond the square; over water they stand on a causeway.
  for _, area in ipairs(St.bay_areas(pos)) do
    clear_area(surf, area)
    local fill = {}
    for x = area[1][1], area[2][1] do
      for y = area[1][2], area[2][2] do
        if is_water(surf.get_tile(x, y)) then fill[#fill + 1] = {name = "landfill", position = {x, y}} end
      end
    end
    if #fill > 0 then surf.set_tiles(fill) end
  end
  pave_town(surf, def, pos)

  local town = storage.towns[def.id]
  town.position = pos
  town.surface_index = surf.index
  town.stop = St.build(surf, pos, def.name, W.clockwise())
  storage.stop_town[town.stop.unit_number] = def.id

  local post = surf.create_entity{name = "gr-trading-post", position = {pos.x + 0.5, pos.y + 0.5}, force = "neutral"}
  post.destructible = false
  post.minable_flag = false

  raise_buildings(surf, def, pos)

  rendering.draw_rectangle{
    surface = surf, color = {r = 0.9, g = 0.6, b = 0.2, a = 0.5}, width = 2, filled = false, draw_on_ground = true,
    left_top = {pos.x - C.TOWN_HALF, pos.y - C.TOWN_HALF}, right_bottom = {pos.x + C.TOWN_HALF, pos.y + C.TOWN_HALF},
  }
  rendering.draw_text{
    surface = surf, target = {pos.x + 0.5, pos.y + 4}, text = def.name, color = {r = 1, g = 0.9, b = 0.6},
    scale = 3, alignment = "center",
  }
  draw_badge(def, town)

  town.post = post
  storage.post_town[post.unit_number] = def.id
end

-- Give a company its own stop at every town, so the towns show up in its trains' station lists.
-- Is this station's name already a town's, or another company's station's?
function W.name_taken(stop)
  local name = stop.backer_name
  if not name then return false end
  local lower = name:lower():gsub("^%s+", ""):gsub("%s+$", "")
  for _, def in ipairs(C.TOWNS) do
    if def.name:lower() == lower then return true end
  end
  for _, other in pairs(game.train_manager.get_train_stops{station_name = name}) do
    if other ~= stop and other.force ~= stop.force and other.force.name ~= "neutral" then return true end
  end
  return false
end

-- Put right a station name that isn't the station's to have. Returns what was wrong, if anything.
function W.fix_stop_name(stop, old_name)
  if not (stop.valid and stop.type == "train-stop") then return nil end
  local company = storage.companies[stop.force.index]
  if not company then return nil end
  -- A name board says where it stands, and nothing else.
  local town_id = storage.stop_town[stop.unit_number]
  if town_id then
    local name = C.TOWN_BY_ID[town_id].name
    if stop.backer_name == name then return nil end
    stop.backer_name = name
    return "board"
  end
  if not W.name_taken(stop) then return nil end
  local fallback = company.name .. " " .. stop.unit_number
  stop.backer_name = (old_name and old_name ~= stop.backer_name) and old_name or fallback
  if W.name_taken(stop) then stop.backer_name = fallback end
  return "taken"
end

-- Returns how many were put up.
function W.add_company_stops(force)
  local n = 0
  for _, def in ipairs(C.TOWNS) do
    local town = storage.towns[def.id]
    if town.position then
      local stop, old = St.add_company_stop(game.surfaces[town.surface_index], town.position, def.name, force)
      if stop and not old then
        storage.stop_town[stop.unit_number] = def.id
        n = n + 1
      end
    end
  end
  return n
end

-- Bring the towns of a game begun under an older version up to this one's plans: new buildings
-- and streets, the companies' name boards out of sight, and the track they stood beside gone.
-- Returns how many towns were rebuilt.
function W.refit_towns()
  if storage.town_plan == C.TOWN_PLAN then return 0 end
  local names, seen = {"gr-saloon", "gr-cabin", "gr-bank", "gr-land-office"}, {}
  for _, plan in pairs(PLANS) do
    for _, b in ipairs(plan.buildings) do
      if not seen[b[1]] and prototypes.entity[b[1]] then seen[b[1]] = true; names[#names + 1] = b[1] end
    end
  end
  -- The new boards first, so that no train's schedule is ever without its town's name.
  for index in pairs(storage.companies) do
    local force = game.forces[index]
    if force then W.add_company_stops(force) end
    storage.companies[index].boards = nil
  end
  local n = 0
  for _, def in ipairs(C.TOWNS) do
    local town = storage.towns[def.id]
    if town.position then
      local surf, pos = game.surfaces[town.surface_index], town.position
      local reach = C.STATION.half - 1
      local square = {{pos.x - reach, pos.y - reach}, {pos.x + reach, pos.y + reach}}
      for _, unit in ipairs(St.remove_old_boards(surf, pos)) do storage.stop_town[unit] = nil end
      for _, e in pairs(surf.find_entities_filtered{name = names, force = "neutral", area = square}) do e.destroy() end
      pave_town(surf, def, pos)
      raise_buildings(surf, def, pos)
      -- Nobody is left standing inside a wall.
      for _, c in pairs(surf.find_entities_filtered{type = "character", area = square}) do
        local free = surf.find_non_colliding_position(c.name, c.position, 12, 0.25)
        if free then c.teleport(free) end
      end
      n = n + 1
    end
  end
  for _, obj in pairs(rendering.get_all_objects("GoldRush")) do
    if obj.valid and obj.type == "text" then
      local text = obj.text
      if type(text) == "table" and text[1] == "gold-rush.name-boards" then obj.destroy() end
    end
  end
  storage.town_plan = C.TOWN_PLAN
  return n
end

-- The ports of the stations (scripts/station.lua) --------------------------------------------
-- Each piece of a port is laid only where the ground is free. Why a piece's ground is not:
-- "never" when it is another town's, the map's or a company's for good (a neighbouring town
-- too close, a parcel for sale, a claim), "taken" when a company has bought it or has built
-- there, which may change.
local OF_A_TOWN = {["straight-rail"] = true, ["curved-rail-a"] = true, ["curved-rail-b"] = true, ["half-diagonal-rail"] = true,
  ["rail-signal"] = true, ["rail-chain-signal"] = true, ["train-stop"] = true, ["simple-entity-with-owner"] = true}

local function port_ground_taken(surf, town, areas)
  local taken = false
  for _, area in ipairs(areas) do
    local function on(centre, half)
      return centre.x + half > area[1][1] and centre.x - half < area[2][1] and centre.y + half > area[1][2] and centre.y - half < area[2][2]
    end
    for _, other in pairs(storage.towns) do
      if other ~= town and other.position and on(other.position, C.TOWN_HALF) then return "never" end
    end
    for _, p in pairs(storage.parcels) do
      if not p.open and on(p.centre, p.half) then
        if not p.owner then return "never" end
        taken = true
      end
    end
    for _, c in ipairs(storage.claims) do
      if on(c.centre, c.half) then return "never" end
    end
    for _, e in pairs(surf.find_entities_filtered{area = area}) do
      if e.force.name == "neutral" then
        if OF_A_TOWN[e.type] or e.type == "resource" then return "never" end
      elseif e.type ~= "character" then
        taken = true
      end
    end
  end
  return taken and "taken" or nil
end

local IN_THE_WAY = {"tree", "simple-entity", "cliff", "fish", "corpse"}

local function clear_port_ground(surf, areas)
  for _, a in ipairs(areas) do
    local area = {{a[1][1] - 1, a[1][2] - 1}, {a[2][1] + 1, a[2][2] + 1}}
    for _, e in pairs(surf.find_entities_filtered{area = area, type = IN_THE_WAY}) do e.destroy() end
    Sc.clear(surf, area)
    local fill = {}
    for x = math.floor(area[1][1]), math.ceil(area[2][1]) - 1 do
      for y = math.floor(area[1][2]), math.ceil(area[2][2]) - 1 do
        if is_water(surf.get_tile(x, y)) then fill[#fill + 1] = {name = "landfill", position = {x, y}} end
      end
    end
    if #fill > 0 then surf.set_tiles(fill) end
  end
end

-- Lay whatever ports the towns lack and can have. Returns how many pieces were laid, and how
-- many wait for a company to clear the ground.
local function lay_town_ports(town)
  local surf, pos = game.surfaces[town.surface_index], town.position
  local a, b = St.add_ports(surf, pos, W.clockwise(), function(areas) return port_ground_taken(surf, town, areas) end,
    function(areas) clear_port_ground(surf, areas) end)
  town.ports = St.ports(surf, pos)
  town.ends = nil
  return a, b
end

local function lay_ports()
  local laid, left = 0, 0
  for _, def in ipairs(C.TOWNS) do
    local town = storage.towns[def.id]
    if town.position then
      local a, b = lay_town_ports(town)
      laid, left = laid + a, left + b
    end
  end
  return laid, left
end

-- The platform's stop, where this version has it for the way the trains run.
local function place_platforms()
  for _, def in ipairs(C.TOWNS) do
    local town = storage.towns[def.id]
    if town.position then
      local stop, old = St.move_platform(game.surfaces[town.surface_index], town.position, def.name, town.stop, W.clockwise())
      if old then storage.stop_town[old] = nil end
      if stop and stop ~= town.stop then
        storage.stop_town[stop.unit_number] = def.id
        town.stop = stop
      end
    end
  end
end

-- Bring the stations of a game begun with an older version up to this one: the ports, and the
-- platform where a train standing at it can still take the way out beside it. Its trains go
-- on running clockwise, so that track already joined to a town works as it did. `again` tries
-- once more for the ports that could not be laid. Returns the same as lay_ports.
function W.refit_stations(again)
  if not storage.station_hand then storage.station_hand = "left" end
  if storage.station_plan == C.STATION_PLAN and not again then return 0, 0 end
  storage.rail_epoch = (storage.rail_epoch or 0) + 1   -- what is remembered about standing trains is stale
  local laid, left = lay_ports()
  place_platforms()
  storage.station_plan = C.STATION_PLAN
  return laid, left
end

-- Turn every station round, for trains that keep to the "left" or to the "right". The track
-- stays where it is: the signals change sides and the platform's stop crosses the track.
-- Every way in becomes a way out and the other way about. Returns whether anything changed.
function W.turn_stations(hand)
  if (hand ~= "left" and hand ~= "right") or storage.station_hand == hand then return false end
  storage.rail_epoch = (storage.rail_epoch or 0) + 1
  storage.station_hand = hand
  for _, town in pairs(storage.towns) do
    if town.position then
      St.signal(game.surfaces[town.surface_index], town.position, W.clockwise())
      town.ends = nil
    end
  end
  place_platforms()
  return true
end

-- Companies whose track would jam this town's station, as a set of force indexes, or nil.
function W.find_jams_at(id)
  local town = storage.towns[id]
  if not (town and town.position) then return nil end
  local surf = game.surfaces[town.surface_index]
  -- The station's rail ends are looked up once and kept: town track is never taken up, and
  -- when ports are added the list is made again.
  local ends = town.ends
  if ends then
    for _, list in pairs(ends) do
      for _, rail in pairs(list) do
        if not rail.valid then ends = nil break end
      end
      if not ends then break end
    end
  end
  if not ends then
    local outs, ins = St.ends(surf, town.position, W.clockwise())
    ends = {outs = outs, ins = ins}
    town.ends = ends
  end
  local forces = St.find_jams(surf, ends.outs, ends.ins)
  if next(forces) then return forces end
  return nil
end

-- The same for every town at once, by town (for the tests: the game looks at one town a tick,
-- control.lua).
function W.find_jams()
  local out = {}
  for id in pairs(storage.towns) do out[id] = W.find_jams_at(id) end
  return out
end

function W.in_town(position)
  for _, town in pairs(storage.towns) do
    if town.position and St.in_limits(town, position) then return true end
  end
  return false
end

-- The town nearest a position.
function W.nearest_town(position)
  local best, best_d
  for _, def in ipairs(C.TOWNS) do
    local town = storage.towns[def.id]
    if town and town.position then
      local dx, dy = town.position.x - position.x, town.position.y - position.y
      local d = dx * dx + dy * dy
      if not best_d or d < best_d then best, best_d = def.id, d end
    end
  end
  return best
end

-- The town whose station loop this train is inside, if any.
function W.town_holding(train)
  local front, back = train.front_stock.position, train.back_stock.position
  for id, town in pairs(storage.towns) do
    local c = town.position
    if c and (St.inside(c, front) or St.inside(c, back)) then return id end
  end
  return nil
end

-- Parcels -----------------------------------------------------------------------------------

local function parcel_site(def)
  local h = def.half
  local pos = Geo.tile(def.lat, def.lon)
  -- Keep clear of towns and of the first claim: a deposit under one is moved just outside it.
  local keep_clear = {storage.origin}
  for _, town in pairs(storage.towns) do keep_clear[#keep_clear + 1] = town.position end
  for _, t in pairs(keep_clear) do
    do
      local dx, dy = pos.x - t.x, pos.y - t.y
      local d = math.sqrt(dx * dx + dy * dy)
      if d < C.PARCEL_TOWN_GAP then
        if d < 1 then dx, dy, d = 1, 0, 1 end
        pos = {x = math.floor(t.x + dx / d * C.PARCEL_TOWN_GAP), y = math.floor(t.y + dy / d * C.PARCEL_TOWN_GAP)}
      end
    end
  end
  pos = find_land(pos, h)
  for _ = 1, 60 do
    local moved = false
    for _, p in pairs(storage.parcels) do
      local gap = p.half + h + 6
      if math.abs(pos.x - p.centre.x) < gap and math.abs(pos.y - p.centre.y) < gap then
        pos = {x = p.centre.x + gap, y = pos.y}
        moved = true
      end
    end
    -- Being moved off another parcel must not put it across a town's station or waiting bays.
    for _, town in pairs(storage.towns) do
      if town.position and St.touches(town.position, pos, h, 6) then
        pos = {x = pos.x + ((pos.x >= town.position.x) and 6 or -6), y = pos.y}
        moved = true
      end
    end
    if not moved then break end
  end
  return pos
end

-- A timber parcel is a stand of trees, planted alike on every parcel of a size, with a clearing
-- in the middle to build in. Returns how many trees were planted.
local function plant_timber(surf, centre, h)
  local T = C.TIMBER
  local area = {{centre.x - h, centre.y - h}, {centre.x + h, centre.y + h}}
  for _, e in pairs(surf.find_entities_filtered{area = area, type = {"tree", "simple-entity"}}) do e.destroy() end
  local names = {}
  for _, name in ipairs(T.trees) do
    if prototypes.entity[name] then names[#names + 1] = name end
  end
  if #names == 0 then
    for name in pairs(prototypes.get_entity_filtered{{filter = "type", type = "tree"}}) do names[#names + 1] = name end
    table.sort(names)
  end
  -- (In a game already running, somebody may be standing here: no tree is planted on them.)
  local people = surf.find_entities_filtered{area = area, type = "character"}
  local function clear_of_people(x, y)
    for _, who in pairs(people) do
      if math.abs(who.position.x - x) < 2 and math.abs(who.position.y - y) < 2 then return false end
    end
    return true
  end
  local n, planted = math.floor(2 * h / T.spacing), 0
  for i = 0, n - 1 do
    for j = 0, n - 1 do
      local x, y = centre.x - h + (i + 0.5) * T.spacing, centre.y - h + (j + 0.5) * T.spacing
      if (math.abs(x - centre.x) > T.yard or math.abs(y - centre.y) > T.yard) and clear_of_people(x, y) then
        local k = hash(i, j, 7)
        local jx, jy = (k % 100) / 100 - 0.5, (math.floor(k / 100) % 100) / 100 - 0.5
        if surf.create_entity{name = names[k % #names + 1], position = {x + jx * 0.6, y + jy * 0.6}} then planted = planted + 1 end
      end
    end
  end
  return planted
end

-- What may lie on land without anyone having built there.
local NATURAL = {tree = true, ["simple-entity"] = true, resource = true, fish = true, cliff = true, character = true,
  corpse = true, ["character-corpse"] = true, ["item-entity"] = true, unit = true}

-- The ground over a parcel's deposit is cleared of whatever nature left in a drill's way, cliffs
-- among them (a cliff can only be blasted, and ore under one could not be dug until it was).
local function clear_over_deposit(surf, centre, def)
  local r = Dep.radius(def)
  local over = {{centre.x - r - 1, centre.y - r - 1}, {centre.x + r + 1, centre.y + r + 1}}
  for _, e in pairs(surf.find_entities_filtered{area = over, type = IN_THE_WAY}) do e.destroy() end
end

local function build_parcel(surf, def)
  local centre, h = parcel_site(def), def.half
  generate(surf, centre, h)
  fill_water(surf, centre, h)
  Sc.clear(surf, {{centre.x - h - 1, centre.y - h - 1}, {centre.x + h + 1, centre.y + h + 1}})
  if def.kind == "timber" then
    plant_timber(surf, centre, h)
  elseif def.kind == "hub" then
    -- bare ground: room to build, and nothing under it
  else
    -- Mineral land. The trees, rocks and cliffs over the deposit are cleared, and that is all:
    -- what is under it is settled already (scripts/deposit.lua), but it is not put there until
    -- the company that holds the deed has prospected the parcel (W.lay_deposit).
    clear_over_deposit(surf, centre, def)
  end
  local border = rendering.draw_rectangle{
    surface = surf, color = FOR_SALE, width = 3, filled = false, draw_on_ground = true,
    left_top = {centre.x - h, centre.y - h}, right_bottom = {centre.x + h, centre.y + h},
  }
  local label = rendering.draw_text{
    surface = surf, target = {centre.x, centre.y - h - 3}, color = FOR_SALE, scale = 2, alignment = "center",
    text = {"gold-rush.parcel-for-sale", def.name, tostring(def.price)},
  }
  storage.parcels[def.id] = {id = def.id, centre = centre, half = h, border = border, label = label, surface_index = surf.index}
end

-- The ore of a prospected parcel is found: it is put in the ground, tile by tile, as the
-- deposit has it. Ore lies under whatever has been built there already. Returns true if it
-- was laid now; false for land with no ore, or whose ore is in the ground already.
function W.lay_deposit(parcel_id)
  local p, def = storage.parcels[parcel_id], C.PARCEL_BY_ID[parcel_id]
  if not (p and def) or p.open or p.laid then return false end
  local deposit = Dep.layout(def)
  if not deposit then return false end
  local surf = game.surfaces[p.surface_index]
  for _, t in ipairs(deposit.tiles) do
    surf.create_entity{name = C.PARCEL_RESOURCE[t.ore], position = {p.centre.x + t.x + 0.5, p.centre.y + t.y + 0.5}, amount = t.amount}
  end
  p.laid = true
  -- What was found is kept with the parcel: it is what the land office shows from now on,
  -- whatever a later version of the mod makes of unprospected ground.
  p.assay = Dep.assay(def)
  return true
end

-- A game from before deposits were three ores (0.9.2): the ground of unsold land is worked out
-- by the new rules, but ore already found stays as it lies. Each such parcel is given its
-- assay from what is in its ground now, so the land office goes on showing what is there.
-- (A parcel dug bare has none, and is shown like land sold before prospecting.) Returns how
-- many parcels have yet to have their ore found, or nil in a game that needs none of this.
function W.regrade_parcels()
  if storage.deposit_rules == C.DEPOSIT.rules then return nil end
  storage.deposit_rules = C.DEPOSIT.rules
  local unfound = 0
  for _, def in ipairs(C.PARCELS) do
    local p = storage.parcels[def.id]
    if p and not p.open and Dep.mineral(def) then
      if not p.laid then
        unfound = unfound + 1
      elseif not p.old_ore and not p.assay then
        local c, h = p.centre, p.half
        local counts = {}
        for ore, name in pairs(C.PARCEL_RESOURCE) do
          local o = {tiles = 0, amount = 0}
          for _, e in pairs(game.surfaces[p.surface_index].find_entities_filtered{name = name, area = {{c.x - h, c.y - h}, {c.x + h, c.y + h}}}) do
            o.tiles = o.tiles + 1
            o.amount = o.amount + e.amount
          end
          counts[ore] = o
        end
        local assay = Dep.report(counts)
        if assay.tiles > 0 then p.assay = assay else p.old_ore = true end
      end
    end
  end
  return unfound
end

-- A game begun before parcels were prospected (0.9.0) has every parcel's ore in the ground, one
-- ore to a parcel. Land a company holds keeps the ore it bought and counts as prospected by
-- everyone. Land still for sale is surveyed afresh: its old ore is taken up, and it is mixed
-- ground to be prospected like any other. Returns how many parcels were surveyed afresh, or
-- nil in a game that needs none of this.
function W.resurvey_parcels()
  if storage.deposit_seed then return nil end
  storage.deposit_seed = deposit_seed(game.surfaces[1].map_gen_settings)
  local afresh = 0
  for _, def in ipairs(C.PARCELS) do
    local p = storage.parcels[def.id]
    if p and not p.open and Dep.mineral(def) then
      if p.owner then
        p.laid, p.old_ore = true, true
      else
        local c, h = p.centre, p.half
        local on = game.surfaces[p.surface_index]
        for _, e in pairs(on.find_entities_filtered{type = "resource", area = {{c.x - h, c.y - h}, {c.x + h, c.y + h}}}) do
          e.destroy()
        end
        -- The new deposit may reach further than the old ore did.
        clear_over_deposit(on, c, def)
        p.laid, p.old_ore, p.assay = nil, nil, nil
        afresh = afresh + 1
      end
    end
  end
  return afresh
end

-- A parcel's map tag: its price while it is for sale, and who holds it once it is sold.
local function parcel_tag_text(def)
  local p = storage.parcels[def.id]
  local company = p and p.owner and storage.companies and storage.companies[p.owner]
  if company then return def.name .. " (" .. def.kind .. ", " .. company.name .. ")" end
  return def.name .. " (" .. def.kind .. ", $" .. def.price .. ")"
end

local function tag_parcel(force, def)
  local p = storage.parcels[def.id]
  local c, r = p.centre, p.half + 4
  force.chart(p.surface_index, {{c.x - r, c.y - r}, {c.x + r, c.y + r}})
  storage.pending_tags[#storage.pending_tags + 1] = {
    force_index = force.index, surface_index = p.surface_index, position = c,
    text = parcel_tag_text(def), icon = "gr-deed",
  }
end

-- Bring a parcel's map tags into line with who holds it, on every company's map, and take them
-- away once the parcel is open range. Tags still waiting for their chunk are changed too.
local function retag_parcel(parcel_id)
  local p, def = storage.parcels[parcel_id], C.PARCEL_BY_ID[parcel_id]
  if not (p and def) then return end
  local text = (not p.open) and parcel_tag_text(def) or nil
  local c = p.centre
  local area = {{c.x - 1, c.y - 1}, {c.x + 1, c.y + 1}}
  for fi in pairs(storage.charted_forces) do
    local force = game.forces[fi]
    if force and force.valid then
      for _, tag in pairs(force.find_chart_tags(p.surface_index, area)) do
        if tag.valid and tag.icon and tag.icon.name == "gr-deed" then
          if text then tag.text = text else tag.destroy() end
        end
      end
    end
  end
  local still = {}
  for _, t in ipairs(storage.pending_tags) do
    if t.icon == "gr-deed" and t.position.x == c.x and t.position.y == c.y then
      if text then t.text = text; still[#still + 1] = t end
    else
      still[#still + 1] = t
    end
  end
  storage.pending_tags = still
end

-- Parcels added by a later version of the mod are laid out in a game already running, except
-- where a company has already built or staked a claim. Returns the ids of those added.
function W.add_missing_parcels()
  local surf = game.surfaces[1]
  local added = {}
  for _, def in ipairs(C.PARCELS) do
    if not storage.parcels[def.id] then
      local centre, h = parcel_site(def), def.half
      generate(surf, centre, h)
      local free = true
      for _, claim in ipairs(storage.claims) do
        local gap = claim.half + h + 2
        if math.abs(centre.x - claim.centre.x) < gap and math.abs(centre.y - claim.centre.y) < gap then free = false end
      end
      if free then
        for _, e in pairs(surf.find_entities_filtered{area = {{centre.x - h, centre.y - h}, {centre.x + h, centre.y + h}}}) do
          if not NATURAL[e.type] then free = false break end
        end
      end
      if free then
        build_parcel(surf, def)
        added[#added + 1] = def.id
        for fi in pairs(storage.charted_forces) do
          local force = game.forces[fi]
          if force and force.valid then tag_parcel(force, def) end
        end
      end
    end
  end
  return added
end

-- Every parcel's map tags, for a game saved before tags followed the sale of a parcel.
function W.retag_parcels()
  for _, def in ipairs(C.PARCELS) do
    if storage.parcels[def.id] then retag_parcel(def.id) end
  end
end

-- Redraw a parcel's border and sign to match who holds it. company_name is nil when it is for sale.
function W.mark_parcel(parcel_id, company_name)
  local p, def = storage.parcels[parcel_id], C.PARCEL_BY_ID[parcel_id]
  local colour = company_name and OWNED or FOR_SALE
  if p.border and p.border.valid then p.border.color = colour end
  if p.label and p.label.valid then
    p.label.color = colour
    if company_name then
      p.label.text = {"gold-rush.parcel-owned", def.name, company_name}
    else
      p.label.text = {"gold-rush.parcel-for-sale", def.name, tostring(def.price)}
    end
  end
  retag_parcel(parcel_id)
end

-- Setup -------------------------------------------------------------------------------------

function W.init()
  storage.post_town = {}
  storage.stop_town = {}
  storage.pending_tags = {}
  storage.charted_forces = {}
  storage.claims = {}
  storage.parcels = {}
  storage.shaped = {}

  local surf = game.surfaces[1]
  local mgs = surf.map_gen_settings
  -- What is under each parcel goes by the map's seed: the same map, different ground, every game.
  storage.deposit_seed = deposit_seed(mgs)
  storage.deposit_rules = C.DEPOSIT.rules
  for _, name in ipairs(REMOVED_CONTROLS) do
    if mgs.autoplace_controls and mgs.autoplace_controls[name] then mgs.autoplace_controls[name].size = 0 end
  end
  surf.map_gen_settings = mgs

  game.map_settings.pollution.enabled = false
  game.map_settings.enemy_evolution.enabled = false
  game.map_settings.enemy_expansion.enabled = false

  -- The gold field is tile (0, 0) of the map of North America.
  storage.origin = {x = 0, y = 0}
  game.forces.player.set_spawn_position(storage.origin, surf)

  -- Anything generated before the settings changed.
  for chunk in surf.get_chunks() do
    if surf.is_chunk_generated(chunk) then shape_chunk(surf, chunk.x, chunk.y) end
  end

  storage.station_hand = "right"
  for _, def in ipairs(C.TOWNS) do build_town(surf, def) end
  lay_ports()   -- once every town's loop is down: two towns close together share out the ground between them
  storage.town_plan = C.TOWN_PLAN
  storage.station_plan = C.STATION_PLAN
  for _, def in ipairs(C.PARCELS) do build_parcel(surf, def) end

  if remote.interfaces.freeplay then
    remote.call("freeplay", "set_disable_crashsite", true)
    remote.call("freeplay", "set_created_items", C.START_ITEMS)
    remote.call("freeplay", "set_respawn_items", {})
    remote.call("freeplay", "set_custom_intro_message", {"gold-rush.intro"})
  end
end

function W.on_chunk_generated(e)
  if e.surface.index == 1 then shape_chunk(e.surface, e.position.x, e.position.y) end
end

local function tag_town(force, def)
  local town = storage.towns[def.id]
  local p, r = town.position, St.reach() + 4
  force.chart(town.surface_index, {{p.x - r, p.y - r}, {p.x + r, p.y + r}})
  local text, icon = town_tag(def)
  storage.pending_tags[#storage.pending_tags + 1] = {
    force_index = force.index, surface_index = town.surface_index, position = p,
    text = text, icon = icon.name, icon_type = icon.type, town = def.id,
  }
end

-- Bring a town's labels into line with its level: the badge in the world and its tag on every
-- company's map, and any tag still waiting for its chunk. Only a handful of tags near the town
-- are looked at, so this costs little, and it is only done when a town grows.
local function relabel_town(def)
  local town = storage.towns[def.id]
  if not town.position then return end
  draw_badge(def, town)
  local text, icon = town_tag(def)
  local p = town.position
  local area = {{p.x - 1, p.y - 1}, {p.x + 1, p.y + 1}}
  for fi in pairs(storage.charted_forces or {}) do
    local force = game.forces[fi]
    if force and force.valid then
      for _, tag in pairs(force.find_chart_tags(town.surface_index, area)) do
        if tag.valid and is_town_icon(tag.icon) then
          tag.icon = icon
          tag.text = text
        end
      end
    end
  end
  for _, t in ipairs(storage.pending_tags or {}) do
    if t.town == def.id or (t.position.x == p.x and t.position.y == p.y and is_town_icon({type = t.icon_type or "item", name = t.icon})) then
      t.text, t.icon, t.icon_type, t.town = text, icon.name, icon.type, def.id
    end
  end
end

-- A town has grown.
function W.town_grew(town_id)
  local def = C.TOWN_BY_ID[town_id]
  if def then relabel_town(def) end
end

-- Every town's labels, drawn afresh: for a game saved before towns had a badge.
function W.relabel_towns()
  for _, def in ipairs(C.TOWNS) do relabel_town(def) end
end

-- Reveal the towns and parcels on a force's map and queue a map tag for each.
function W.reveal_map(force)
  if storage.charted_forces[force.index] then return end
  storage.charted_forces[force.index] = true
  for _, def in ipairs(C.TOWNS) do
    if storage.towns[def.id].position then tag_town(force, def) end
  end
  for _, def in ipairs(C.PARCELS) do
    local p = storage.parcels[def.id]
    if p and not p.open then tag_parcel(force, def) end
  end
end

-- Towns added by a later version of the mod ----------------------------------------------------
-- A game already running has the new town's prices and treasury (scripts/economy.lua) but not
-- the town. It is built as it would have been at the start of the game, with its station turned
-- the way the game's other stations run, a name board for every company and a tag on every
-- company's map. Only where nothing a company has built stands and no claim or parcel lies:
-- building a town clears the ground it stands on.

-- Why a new town can't be built here yet, or nil if it can.
local function town_ground_taken(surf, pos)
  for _, c in ipairs(storage.claims) do
    if St.touches(pos, c.centre, c.half, 2) then return "claim" end
  end
  for _, p in pairs(storage.parcels) do
    if not p.open and St.touches(pos, p.centre, p.half, 2) then return "parcel" end
  end
  local t = math.ceil(C.TOWN_HALF) + 1
  local areas = {{{pos.x - t, pos.y - t}, {pos.x + t, pos.y + t}}}
  for _, area in ipairs(St.bay_areas(pos)) do areas[#areas + 1] = area end
  for _, area in ipairs(areas) do
    for _, e in pairs(surf.find_entities_filtered{area = area}) do
      if e.force.name == "neutral" then
        if OF_A_TOWN[e.type] then return "town" end   -- another town's track or buildings
      elseif not NATURAL[e.type] then
        return "built"
      end
    end
  end
  return nil
end

-- Returns the ids of the towns built, and of those that wait for their ground to be cleared.
-- (Those are tried again whenever the mod or the game's other mods change.)
function W.add_missing_towns()
  local surf = game.surfaces[1]
  local added, waiting = {}, {}
  for _, def in ipairs(C.TOWNS) do
    local town = storage.towns[def.id]
    if town and not town.position then
      local pos = town_site(def)
      generate(surf, pos, St.reach())
      if town_ground_taken(surf, pos) then
        waiting[#waiting + 1] = def.id
      else
        build_town(surf, def)
        lay_town_ports(town)
        -- Nobody is left standing inside a wall.
        local reach = C.STATION.half - 1
        for _, c in pairs(surf.find_entities_filtered{type = "character", area = {{pos.x - reach, pos.y - reach}, {pos.x + reach, pos.y + reach}}}) do
          local free = surf.find_non_colliding_position(c.name, c.position, 12, 0.25)
          if free then c.teleport(free) end
        end
        for index in pairs(storage.companies or {}) do
          local force = game.forces[index]
          if force then W.add_company_stops(force) end
        end
        for fi in pairs(storage.charted_forces) do
          local force = game.forces[fi]
          if force and force.valid then tag_town(force, def) end
        end
        added[#added + 1] = def.id
      end
    end
  end
  -- Track has been laid: what was remembered about the trains standing near it is stale.
  if #added > 0 then storage.rail_epoch = (storage.rail_epoch or 0) + 1 end
  return added, waiting
end

-- A tag can only be placed once its chunk has been charted, which takes a moment.
function W.place_pending_tags()
  local pending = storage.pending_tags
  if #pending == 0 then return end
  local still = {}
  for _, p in ipairs(pending) do
    local force = game.forces[p.force_index]
    if force and force.valid then
      local tag = force.add_chart_tag(p.surface_index, {position = p.position, text = p.text, icon = {type = p.icon_type or "item", name = p.icon}})
      p.tries = (p.tries or 0) + 1
      if not tag and p.tries < 120 then still[#still + 1] = p end
    end
  end
  storage.pending_tags = still
end

return W
