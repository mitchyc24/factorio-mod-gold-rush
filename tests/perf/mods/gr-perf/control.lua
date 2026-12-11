-- A busy game for the speed benchmark (see ../../README.md): eight companies, each with a yard
-- of parked trains, trains left on a neighbour's track, stores with stations, and a train
-- running up and down a line. Nothing here is checked; the run is timed.
local GR = "GoldRush"
local function call(...) return remote.call(GR, ...) end

local COMPANIES = 8
local YARD = 20          -- trains parked on the company's own sidings
local AWAY = 5           -- trains left standing on the next company's track
local STORES = 3
local ORIGIN = {x = 601, y = -399}
local BLOCK = 140        -- tiles from one company's yard to the next
local east, west = defines.direction.east, defines.direction.west

local function line(surf, y, x1, x2, force)
  for x = x1, x2, 2 do surf.create_entity{name = "straight-rail", position = {x, y}, direction = east, force = force} end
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

local function build()
  local surf = game.surfaces[1]
  local x1, y1 = ORIGIN.x - 20, ORIGIN.y - 20
  local x2, y2 = ORIGIN.x + 340, ORIGIN.y + COMPANIES * BLOCK + 20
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
    forces[i] = game.forces[call("create_company", "Perf " .. i)]
    call("add_balance", forces[i].index, 1000000)
  end
  local engines = 0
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
  end
  log("GRP built: " .. COMPANIES .. " companies, " .. engines .. " engines, " .. #game.train_manager.get_trains{} .. " trains")
end

script.on_event(defines.events.on_tick, function(e)
  if e.tick == 10 and not storage.built then
    storage.built = true
    build()
  end
end)
