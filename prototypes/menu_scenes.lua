-- The main menu's scenes, as the init scripts that build them. prototypes/menu.lua hands them to
-- the game; the headless tests run them too, to see that the track is whole and the train has
-- somewhere to go, so this file touches nothing of the data stage.
-- Each scene is built by its own init script on an empty map. No save is needed: the script makes
-- the chunks, lays the ground, and puts down the town, the railroad and the animals itself.
-- Every name is looked up before it is used, and every call that can fail is guarded, so a scene
-- with something missing still shows the rest of itself rather than stopping the menu.
-- A scene clears its own ground first, so whatever else is on the map when it starts is swept away.

local plans = require("__GoldRush__.scripts.townplans")

-- A plain value as Lua source.
local function dump(v)
  if type(v) == "table" then
    local out = {}
    for i, x in ipairs(v) do out[i] = dump(x) end
    local keys = {}
    for k in pairs(v) do
      if type(k) == "string" then keys[#keys + 1] = k end
    end
    table.sort(keys)
    for _, k in ipairs(keys) do out[#out + 1] = string.format("[%q] = %s", k, dump(v[k])) end
    return "{" .. table.concat(out, ", ") .. "}"
  elseif type(v) == "string" then
    return string.format("%q", v)
  else
    return tostring(v)
  end
end

-- What every scene shares. The init runs in Factorio's Lua 5.2, so no 5.3 operators.
local prelude = [[
local surface = game.surfaces[1]
local P = prototypes
local function has(kind, n) return n and P[kind] and P[kind][n] ~= nil end
local function first(kind, list)
  for _, n in ipairs(list) do if has(kind, n) then return n end end
end
local function put(n, x, y, extra)
  if not has("entity", n) then return nil end
  local spec = {name = n, position = {x, y}, force = "neutral", create_build_effect_smoke = false, raise_built = false}
  if extra then for k, v in pairs(extra) do spec[k] = v end end
  local ok, e = pcall(surface.create_entity, spec)
  if ok then return e end
end
local function busy(e)
  if e and e.valid then pcall(function() e.active = true end) end
  return e
end
local function walk(e, x, y)
  if not (e and e.valid) then return end
  local cmd = {type = defines.command.go_to_location, destination = {x, y}, distraction = defines.distraction.none,
    radius = 2}
  if not pcall(function() e.commandable.set_command(cmd) end) then pcall(function() e.set_command(cmd) end) end
end
local function scatter(n, x1, y1, x2, y2, every, seed)
  if not has("decorative", n) then return end
  local list = {}
  for x = x1, x2 do
    for y = y1, y2 do
      if (x * 31 + y * 17 + seed + (x * y) % 11) % every == 0 then
        list[#list + 1] = {name = n, position = {x, y}, amount = 1}
      end
    end
  end
  pcall(surface.create_decoratives, {check_collision = false, decoratives = list})
end
local function ground(x1, y1, x2, y2, base, patch, every)
  local tiles = {}
  for x = x1, x2 do
    for y = y1, y2 do
      local n = base
      if patch and (x * 7 + y * 13 + math.floor(x / 5) * math.floor(y / 3)) % every == 0 then n = patch end
      tiles[#tiles + 1] = {name = n, position = {x, y}}
    end
  end
  pcall(surface.set_tiles, tiles, true, false, false, false)
end
local function pave(list, name, ox, oy)
  local tiles = {}
  for _, r in ipairs(list) do
    for x = r[1], r[3] do
      for y = r[2], r[4] do tiles[#tiles + 1] = {name = name, position = {ox + x, oy + y}} end
    end
  end
  pcall(surface.set_tiles, tiles, true, false, false, false)
end
local function clear(x1, y1, x2, y2)
  surface.request_to_generate_chunks({(x1 + x2) / 2, (y1 + y2) / 2}, math.ceil(math.max(x2 - x1, y2 - y1) / 64) + 1)
  surface.force_generate_chunk_requests()
  local area = {{x1, y1}, {x2, y2}}
  for _, e in pairs(surface.find_entities_filtered{area = area}) do
    if e.valid and e.type ~= "character" then pcall(e.destroy) end
  end
  pcall(surface.destroy_decoratives, {area = area})
  pcall(function() surface.peaceful_mode = true end)
  pcall(function() game.forces.enemy.kill_all_units() end)
end
-- A line of track from west to east. A rail set down with no direction lies north to south, so
-- each one has to be told to lie along the line, or they sit side by side like fence posts.
local function rails(x1, x2, y)
  local n = first("entity", {"straight-rail"})
  for x = x1, x2, 2 do put(n, x, y, {force = "player", direction = defines.direction.east}) end
end
local function stop(x, y, dir, title)
  local s = put(first("entity", {"train-stop"}), x, y, {force = "player", direction = dir})
  if s then pcall(function() s.backer_name = title end) end
  return s
end
-- A train: the engine first, facing the way it will go, then its cars behind it.
local function train(x, y, dir, cars, records)
  local step = (dir == defines.direction.east) and -7 or 7
  local head = put(first("entity", {"locomotive"}), x, y, {force = "player", direction = dir})
  if not head then return end
  pcall(function() head.get_fuel_inventory().insert{name = "coal", count = 50} end)
  for i, n in ipairs(cars) do
    put(n, x + step * i, y, {force = "player", direction = dir})
  end
  local t = head.train
  if not t then return end
  local ok = pcall(function() t.schedule = {current = 1, records = records} end)
  if not ok then
    pcall(function()
      local s = t.get_schedule()
      for _, r in ipairs(records) do s.add_record(r) end
    end)
  end
  pcall(function() t.manual_mode = false end)
  return t
end
local function camera(x, y, zoom, daytime)
  pcall(function() game.simulation.camera_position = {x, y} end)
  pcall(function() game.simulation.camera_zoom = zoom end)
  pcall(function() surface.freeze_daytime = true end)
  pcall(function() surface.daytime = daytime end)
  pcall(function() surface.wind_speed = 0.02 end)
end
local DIRT = first("tile", {"dry-dirt", "dirt-4", "sand-1", "grass-4"})
local DIRT2 = first("tile", {"dirt-5", "dirt-6", "sand-2", "dirt-4"}) or DIRT
local GRASS = first("tile", {"grass-4", "grass-3", "dirt-2"}) or DIRT
local PATH = first("tile", {"stone-path", "dirt-7"}) or DIRT2
]]

local cars = '{"gr-tender", "cargo-wagon", "gr-ore-car", "gr-express-car", "gr-ore-car"}'

-- Virginia City at midday: the station, the streets, and a westbound train calling at the depot.
local town = plans["virginia-city"]
local town_init = prelude .. "local PLAN = " .. dump(town) .. "\n" .. [[
clear(-120, -40, 160, 50)
if DIRT then
  ground(-120, -40, 160, 50, DIRT, DIRT2, 9)
  local own = has("tile", PLAN.ground) and PLAN.ground or DIRT2
  ground(-21, -10, 20, 21, own, nil, 1)
  pave(PLAN.streets, PATH, 0, 0)
end
for _, b in ipairs(PLAN.buildings) do put(b[1], b[2], b[3]) end
put("gr-trading-post", -3.5, -13, {force = "player"})
put("gr-bank", 4.5, -14)
put("gr-land-office", 11, -14)
for _, x in ipairs({-18, -10, -2, 6, 14}) do put("gr-street-lamp", x + 0.5, 6) end
put("gr-water-tower", 14.5, 20.5, {force = "player"})
rails(-111, 151, 25)
stop(-3, 23, defines.direction.west, "Virginia City")
stop(-105, 23, defines.direction.west, "Carson")
train(66, 25, defines.direction.west, ]] .. cars .. [[, {
  {station = "Virginia City", wait_conditions = {{type = "time", ticks = 360}}},
  {station = "Carson", wait_conditions = {{type = "time", ticks = 600}}},
})
local herd = {{"gr-wild-horse", -30, -20}, {"gr-wild-horse-dun", -33, -18}, {"gr-foal", -31, -17}}
for _, h in ipairs(herd) do walk(busy(put(h[1], h[2], h[3])), h[2] + 70, h[3] - 6) end
for _, p in ipairs({{"gr-saguaro", -28, -4}, {"gr-saguaro", 26, -12}, {"gr-prickly-pear", 24, 8}, {"gr-prickly-pear", -26, 12},
    {"gr-snag", 30, 30}, {"gr-hoodoo", -34, 32}, {"gr-skull", 22, 31}, {"gr-wagon-wreck", -24, 33}}) do
  put(p[1], p[2], p[3])
end
scatter("gr-sagebrush", -60, -40, 60, 50, 23, 1)
scatter("gr-stones", -60, -40, 60, 50, 41, 5)
scatter("gr-grass-tuft", -60, -40, 60, 50, 29, 3)
camera(0, 8, 0.85, 0.1)
]]

-- The prairie towards evening: a freight crossing open country past a herd of buffalo.
local prairie_init = prelude .. [[
clear(-150, -40, 150, 40)
if DIRT then ground(-150, -40, 150, 40, GRASS, DIRT, 5) end
rails(-149, 149, 1)
stop(141, 3, defines.direction.east, "Sacramento")
put("gr-water-tower", 6.5, -3.5, {force = "player"})
train(-50, 1, defines.direction.east, ]] .. cars .. [[, {
  {station = "Sacramento", wait_conditions = {{type = "time", ticks = 600}}},
})
local i = 0
for _, row in ipairs({{-22, 12}, {-16, 15}, {-10, 11}, {-4, 14}, {2, 12}, {-13, 19}, {-7, 18}}) do
  i = i + 1
  local kind = (i % 3 == 0) and "gr-buffalo-calf" or "gr-buffalo"
  walk(busy(put(kind, row[1], row[2])), row[1] + 60, row[2] + 4)
end
for _, h in ipairs({{"gr-wild-horse", 10, -18}, {"gr-wild-horse-dun", 13, -20}, {"gr-foal", 12, -16}}) do
  walk(busy(put(h[1], h[2], h[3])), h[2] - 50, h[3] - 4)
end
for _, p in ipairs({{"gr-hoodoo", -24, -16}, {"gr-hoodoo", 28, 22}, {"gr-snag", 20, -12}, {"gr-skull", -6, 24},
    {"gr-prickly-pear", -30, 6}, {"gr-saguaro", 32, -6}}) do
  put(p[1], p[2], p[3])
end
for _, x in ipairs({-29, -19, -9, 1, 11, 21, 31}) do put("gr-street-lamp", x + 0.5, -2) end
scatter("gr-lupines", -60, -40, 60, 40, 19, 2)
scatter("gr-sunflowers", -60, -40, 60, 40, 31, 7)
scatter("gr-sagebrush", -60, -40, 60, 40, 17, 4)
scatter("gr-grass-tuft", -60, -40, 60, 40, 11, 6)
camera(0, 2, 0.9, 0.31)
]]

-- The desert at noon: a short train waiting at a tower in the middle of nowhere.
local desert_init = prelude .. [[
clear(-120, -40, 120, 40)
if DIRT then ground(-120, -40, 120, 40, DIRT, DIRT2, 6) end
rails(-119, 119, -1)
stop(3, 1, defines.direction.east, "Water stop")
stop(111, 1, defines.direction.east, "Los Angeles")
put("gr-water-tower", 1.5, 3.5, {force = "player"})
put("gr-depot", -8.5, -4.5, {force = "player"})
train(-70, -1, defines.direction.east, {"gr-tender", "gr-express-car", "gr-express-car"}, {
  {station = "Water stop", wait_conditions = {{type = "time", ticks = 480}}},
  {station = "Los Angeles", wait_conditions = {{type = "time", ticks = 600}}},
})
for _, p in ipairs({{"gr-saguaro", -14, 8}, {"gr-saguaro", 16, -10}, {"gr-saguaro", 24, 12}, {"gr-saguaro", -26, -12},
    {"gr-prickly-pear", -6, 10}, {"gr-prickly-pear", 12, 9}, {"gr-hoodoo", 30, -14}, {"gr-skull", -18, 14},
    {"gr-wagon-wreck", 20, 16}, {"gr-snag", -30, 4}}) do
  put(p[1], p[2], p[3])
end
scatter("gr-sagebrush", -60, -40, 60, 40, 13, 8)
scatter("gr-stones", -60, -40, 60, 40, 23, 9)
camera(0, 0, 1, 0.2)
]]

return {
  gr_virginia_city = town_init,
  gr_prairie = prairie_init,
  gr_water_stop = desert_init,
}
