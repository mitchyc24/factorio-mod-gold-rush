-- A busy game for the speed benchmark (see ../../README.md): eight companies, each with a yard
-- of parked trains, trains left on a neighbour's track, stores with stations, a train running
-- up and down a line, logging camps at work on its claim, and the telegraph along its track;
-- four of them with a train trading at a town; herds of buffalo and horses that are frightened
-- now and then, hawks and tumbleweed; and somebody riding across the country, so that new
-- chunks of map are made all the while. Nothing here is checked; the run is timed.
local GR = "GoldRush"
local function call(...) return remote.call(GR, ...) end
local function has(name) return remote.interfaces[GR] and remote.interfaces[GR][name] end

local COMPANIES = 8
local YARD = 20          -- trains parked on the company's own sidings
local AWAY = 5           -- trains left standing on the next company's track
local STORES = 3
local TOWN_TRAINS = 4    -- companies with a train trading at a town
local HERDS = 10         -- as many as the game keeps near its players
local CAMPS = 2          -- logging camps on each company's claim
local ORIGIN = {x = 601, y = -399}
local BLOCK = 140        -- tiles from one company's yard to the next
local RANGE_X = 400      -- the herds' range starts this far east of the yards' west end, well clear of any track
local east, west, north = defines.direction.east, defines.direction.west, defines.direction.north

-- Rails are laid as a player lays them (raise_built), so that each gets its telegraph pole.
local function line(surf, y, x1, x2, force)
  for x = x1, x2, 2 do
    surf.create_entity{name = "straight-rail", position = {x, y}, direction = east, force = force, raise_built = true}
  end
end

-- An engine, a tender and three boxcars, standing at x with the engine leading east.
local function train(surf, x, y, force, water)
  local engine = surf.create_entity{name = "locomotive", position = {x, y}, direction = east, force = force, raise_built = true}
  engine.insert{name = "coal", count = 20}
  local tender = surf.create_entity{name = "gr-tender", position = {x - 7, y}, direction = east, force = force, raise_built = true}
  tender.insert{name = "coal", count = 100}
  for i = 2, 4 do
    local car = surf.create_entity{name = "cargo-wagon", position = {x - 7 * i, y}, direction = east, force = force, raise_built = true}
    car.insert{name = "iron-plate", count = 200}
  end
  if water then call("set_water", engine, water) end
  return engine
end

-- Track to a town's station, laid as tests/core lays it (a turtle on rail ends) ------------------

local function rail_end(rail, heading)
  for _, d in pairs({defines.rail_direction.front, defines.rail_direction.back}) do
    local re = rail.get_rail_end(d)
    if re.location.direction == heading then return re end
  end
end

local function extend(surf, re, turn, force)
  local cur = re.location.direction
  local cd = defines.rail_connection_direction
  for _, x in pairs(re.get_rail_extensions("rail")) do
    if (x.goal.direction - cur) % 16 == turn % 16 then
      local e = surf.create_entity{name = x.name, position = x.position, direction = x.direction, force = force, raise_built = true}
      re.move_forward(turn == 0 and cd.straight or (turn < 0 and cd.left or cd.right))
      return e
    end
  end
  error("no rail to extend with")
end

-- Out of a town by the south port of its east face and back in by the north port, with a stop
-- of the company's own on the way. Returns the middle rail of the straight beside the stop.
local function town_loop(surf, cx, cy, force, stopname)
  local re
  for _, rail in pairs(surf.find_entities_filtered{type = "straight-rail", position = {cx + 56, cy + 22}}) do re = re or rail_end(rail, east) end
  if not re then error("no way out at the east face") end
  for _ = 1, 4 do extend(surf, re, -1, force) end
  local middle
  for i = 1, 9 do
    local rail = extend(surf, re, 0, force)
    if i == 5 then middle = rail end
    if i == 8 then
      local p, d = rail.position, re.location.direction
      local stop = surf.create_entity{name = "train-stop", position = {p.x + ((d == defines.direction.south) and -2 or 2), p.y}, direction = d, force = force, raise_built = true}
      stop.backer_name = stopname
    end
  end
  for _ = 1, 4 do extend(surf, re, -1, force) end
  return middle
end

-- A company's train that sells gold and whiskey at a town and buys rails there, over and over.
local function town_train(surf, force, town_id)
  local t = call("get_town", town_id)
  local cx, cy = t.position.x, t.position.y
  surf.request_to_generate_chunks({cx + 66, cy}, 2)
  surf.force_generate_chunk_requests()
  local box = {{cx + 58, cy - 30}, {cx + 76, cy + 30}}
  for _, e in pairs(surf.find_entities(box)) do
    if e.valid and e.type ~= "character" then e.destroy() end
  end
  local tiles = {}
  for x = box[1][1], box[2][1] do for y = box[1][2], box[2][2] do tiles[#tiles + 1] = {name = "grass-1", position = {x, y}} end end
  surf.set_tiles(tiles)
  local home = force.name .. " home"
  local rail = town_loop(surf, cx, cy, force, home)
  local pos = rail.position
  local la = surf.create_entity{name = "locomotive", position = pos, direction = north, force = force, raise_built = true}
  local car = surf.create_entity{name = "cargo-wagon", position = {pos.x, pos.y + 7}, direction = north, force = force, raise_built = true}
  la.insert{name = "coal", count = 50}
  call("set_water", la, 1e7)
  car.insert{name = "gr-gold-bar", count = 1000}
  car.insert{name = "gr-whiskey", count = 500}
  la.train.schedule = {current = 1, records = {
    {station = t.name, wait_conditions = {{type = "time", ticks = 3600}}},
    {station = home, wait_conditions = {{type = "time", ticks = 120}}},
  }}
  la.train.manual_mode = false
  local fi = force.index
  call("set_order", fi, town_id, "gr-gold-bar", {sell = true})
  call("set_order", fi, town_id, "gr-whiskey", {sell = true, sell_min = 1})
  call("set_order", fi, town_id, "rail", {buy = true, buy_qty = 150})
end

-- Logging camps on the company's claim, and trees for them to fell.
local function camps(surf, force)
  local claim
  for _, c in pairs(call("get_claims")) do
    if c.force_index == force.index then claim = c end
  end
  if not claim then return 0 end
  local c = claim.centre
  for i = 0, 29 do
    local at = surf.find_non_colliding_position("tree-01", {c.x - 18 + (i % 10) * 3, c.y + 12 + math.floor(i / 10) * 3}, 3, 0.5)
    if at then surf.create_entity{name = "tree-01", position = at} end
  end
  local n = 0
  for k = 1, CAMPS do
    local at = surf.find_non_colliding_position("gr-logging-camp", {c.x - 16 + 6 * k, c.y + 6}, 8, 1)
    if at then
      local camp = surf.create_entity{name = "gr-logging-camp", position = at, force = force, raise_built = true}
      if camp then
        camp.insert{name = "gr-tools", count = 5}
        n = n + 1
      end
    end
  end
  return n
end

-- Herds on the range east of the yards. Each is kept (nobody is playing here, and a herd with
-- no player near is taken away), and the ones lost are put back now and then.
local function range_spot(k)
  return ORIGIN.x + RANGE_X + 60 * (k % 2), ORIGIN.y + 30 + 70 * math.floor(k / 2)
end

local function top_up_herds()
  if not (has("wild_spawn") and has("wild_keep") and has("wild_herd")) then return end
  local p = storage.perf
  local alive = {}
  for _, id in ipairs(p.herds) do
    if call("wild_herd", id) then alive[#alive + 1] = id end
  end
  p.herds = alive
  for _ = 1, 32 do
    if #p.herds >= HERDS then break end
    local x, y = range_spot(p.next_spot)
    p.next_spot = (p.next_spot + 1) % 32
    local id = call("wild_spawn", (p.next_spot % 3 == 0) and "horse" or "buffalo", x + 0.5, y + 0.5)
    if id then
      call("wild_keep", id)
      p.herds[#p.herds + 1] = id
    end
  end
end

-- One herd is frightened, from the west and from the east by turns, so that the herds wander
-- about the range rather than off it.
local function frighten()
  local p = storage.perf
  if #p.herds == 0 or not has("wild_scare") then return end
  p.scares = p.scares + 1
  local id = p.herds[p.scares % #p.herds + 1]
  local herd = call("wild_herd", id)
  if herd then call("wild_scare", id, herd.x + ((p.scares % 2 == 0) and -5 or 5), herd.y) end
end

local function flyers()
  if not (has("flyers") and has("add_hawk") and has("add_weed")) then return end
  local hawks, weeds = call("flyers")
  local x, y = range_spot(game.tick % 32)
  if (hawks or 0) < 4 then call("add_hawk", x, y) end
  if (weeds or 0) < 6 then call("add_weed", x - 40, y + 10, 0.1, 0.01) end
end

local function build()
  local surf = game.surfaces[1]
  local x1, y1 = ORIGIN.x - 20, ORIGIN.y - 20
  local x2, y2 = ORIGIN.x + RANGE_X + 140, ORIGIN.y + COMPANIES * BLOCK + 20
  for cx = math.floor(x1 / 32), math.floor(x2 / 32) do
    for cy = math.floor(y1 / 32), math.floor(y2 / 32) do surf.request_to_generate_chunks({cx * 32 + 16, cy * 32 + 16}, 0) end
  end
  surf.force_generate_chunk_requests()
  -- Level ground, with nothing standing on it.
  local tiles = {}
  for x = x1, x2 do for y = y1, y2 do tiles[#tiles + 1] = {name = "grass-1", position = {x, y}} end end
  surf.set_tiles(tiles)
  for _, e in pairs(surf.find_entities_filtered{area = {{x1, y1}, {x2, y2}}}) do
    if e.valid and e.type ~= "character" then e.destroy() end
  end

  local forces = {}
  for i = 1, COMPANIES do
    forces[i] = game.forces[call("create_company", "Perf " .. i, true)]
    call("add_balance", forces[i].index, 1000000)
  end
  local engines, camps_built, towns = 0, 0, {}
  for i, force in ipairs(forces) do
    local neighbour = forces[i % COMPANIES + 1]
    local bx, by = ORIGIN.x, ORIGIN.y + (i - 1) * BLOCK
    -- The yard: trains on the company's own sidings. Every other engine is short of water, and
    -- there is no tower anywhere near.
    for k = 0, YARD - 1 do
      local y = by + 4 * k
      line(surf, y, bx, bx + 60, force)
      train(surf, bx + 41, y, force, (k % 2 == 0) and 200 or nil)
      engines = engines + 1
    end
    -- Trains left on a neighbour's track.
    for k = 0, AWAY - 1 do
      local y = by + 4 * (YARD + k)
      line(surf, y, bx, bx + 60, neighbour)
      train(surf, bx + 41, y, force)
      engines = engines + 1
    end
    -- Stores, each with a station of its own.
    for k = 0, STORES - 1 do
      local y = by + 30 * k
      line(surf, y, bx + 80, bx + 120, force)
      local stop = surf.create_entity{name = "train-stop", position = {bx + 101, y + 2}, direction = east, force = force, raise_built = true}
      stop.backer_name = "Perf " .. i .. " store " .. (k + 1)
      local depot = surf.create_entity{name = "gr-depot", position = {bx + 101, y + 6}, force = force, raise_built = true}
      depot.insert{name = "coal", count = 500}
      call("set_price", depot, "coal", "sell", 3)
      call("set_price", depot, "iron-plate", "buy", 4)
    end
    -- A train running up and down a line of its own.
    local y = by + 4 * (YARD + AWAY) + 8
    line(surf, y, bx, bx + 300, force)
    local w = surf.create_entity{name = "train-stop", position = {bx + 31, y - 2}, direction = west, force = force, raise_built = true}
    local e = surf.create_entity{name = "train-stop", position = {bx + 291, y + 2}, direction = east, force = force, raise_built = true}
    w.backer_name, e.backer_name = "Perf " .. i .. " West", "Perf " .. i .. " East"
    local la = surf.create_entity{name = "locomotive", position = {bx + 161, y}, direction = east, force = force, raise_built = true}
    local lb = surf.create_entity{name = "locomotive", position = {bx + 154, y}, direction = west, force = force, raise_built = true}
    la.insert{name = "coal", count = 50}; lb.insert{name = "coal", count = 50}
    call("set_water", la, 100000); call("set_water", lb, 100000)
    la.train.schedule = {current = 1, records = {
      {station = e.backer_name, wait_conditions = {{type = "time", ticks = 60}}},
      {station = w.backer_name, wait_conditions = {{type = "time", ticks = 60}}},
    }}
    la.train.manual_mode = false
    engines = engines + 2
    camps_built = camps_built + camps(surf, force)
  end

  -- Trains trading at towns. A town whose east face can't be reached this way is passed over.
  local candidates = {"denver", "cheyenne", "omaha", "kansas-city", "salt-lake-city", "santa-fe", "st-louis", "chicago"}
  for _, id in ipairs(candidates) do
    if #towns >= TOWN_TRAINS then break end
    local ok, err = pcall(town_train, surf, forces[#towns + 1], id)
    if ok then
      towns[#towns + 1] = id
      engines = engines + 1
    else
      log("GRP no train at " .. id .. ": " .. tostring(err))
    end
  end

  storage.perf = {herds = {}, next_spot = 0, scares = 0}
  top_up_herds()
  -- Somebody riding east across the country from out in the Pacific, at about the speed of a
  -- fast train: the map is made around them as they go.
  local sf = call("tile", 37.77, -122.42)
  storage.perf.ride = {x = sf.x - 300, y = sf.y}

  log("GRP built: " .. COMPANIES .. " companies, " .. engines .. " engines, " .. #game.train_manager.get_trains{} .. " trains, "
    .. camps_built .. " logging camps, " .. #storage.perf.herds .. " herds, trains trading at " .. table.concat(towns, " "))
end

script.on_event(defines.events.on_tick, function(e)
  local tick = e.tick
  if tick == 10 and not storage.built then
    storage.built = true
    build()
    return
  end
  local p = storage.perf
  if not p then return end
  if tick % 240 == 120 then frighten() end
  if tick % 600 == 300 then top_up_herds() end
  if tick % 300 == 150 then flyers() end
  -- (from tick 600, when the timing starts: one tile a tick, the chunks within three of the rider)
  if tick >= 600 and tick % 32 == 0 then
    game.surfaces[1].request_to_generate_chunks({p.ride.x + (tick - 600), p.ride.y}, 3)
  end
end)
