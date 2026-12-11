-- GoldRush feasibility experiments. Everything is logged with a "GRP" prefix.
--   S1-S3  cross-force rails under three force relations (enemy / cease-fire / friend), with toll metering
--   S4     a schedule that targets another force's train stop
--   S5     crossing another force's rail
--   S6     water gauge: run an engine dry, watch it stop, refill it
local function L(...) log("GRP " .. table.concat({...}, " ")) end
local function f(x, d) if x == nil then return "nil" end return string.format("%." .. (d or 2) .. "f", x) end
local state_names = {}
for k, v in pairs(defines.train_state) do state_names[v] = k end

local function ensure_force(name) return game.forces[name] or game.create_force(name) end

-- Horizontal line of rails at row y. owner_of(x) picks the force for each rail.
local function build_line(surf, y, x1, x2, owner_of)
  for x = x1, x2, 2 do
    local r = surf.create_entity{name = "straight-rail", position = {x, y}, direction = defines.direction.east, force = owner_of(x)}
    if not r then L("FAILED rail at", tostring(x), tostring(y)) end
  end
end

local function build_stops(surf, y, xw, xe, name, force_w, force_e)
  local w = surf.create_entity{name = "train-stop", position = {xw, y - 2}, direction = defines.direction.west, force = force_w}
  local e = surf.create_entity{name = "train-stop", position = {xe, y + 2}, direction = defines.direction.east, force = force_e}
  if not (w and e) then L("FAILED stops for", name) return end
  w.backer_name = name .. "-West"; e.backer_name = name .. "-East"
end

local function build_train(surf, y, x, force, name)
  local a = surf.create_entity{name = "locomotive", position = {x, y}, direction = defines.direction.east, force = force}
  local b = surf.create_entity{name = "locomotive", position = {x - 7, y}, direction = defines.direction.west, force = force}
  if not (a and b) then L("FAILED train for", name) return end
  a.insert{name = "coal", count = 50}; b.insert{name = "coal", count = 50}
  local t = a.train
  t.schedule = {current = 1, records = {
    {station = name .. "-East", wait_conditions = {{type = "time", ticks = 120}}},
    {station = name .. "-West", wait_conditions = {{type = "time", ticks = 120}}},
  }}
  t.manual_mode = false
  L(name, "train built: carriages", tostring(#t.carriages), "state", state_names[t.state], "has_path", tostring(t.has_path))
  return a
end

local function setup()
  local surf = game.surfaces[1]
  surf.request_to_generate_chunks({0, 60}, 8); surf.force_generate_chunk_requests()
  local area = {{-130, -20}, {130, 140}}
  for _, e in pairs(surf.find_entities(area)) do if e.valid and e.type ~= "character" then e.destroy() end end
  local tiles = {}
  for x = -130, 130 do for y = -20, 140 do tiles[#tiles + 1] = {name = "grass-1", position = {x, y}} end end
  surf.set_tiles(tiles)

  storage.trains = {}
  -- S1-S3: owner's rails at both ends, a stranger's rails in the middle (x in [-41, 41] = 42 rails = 84 tiles)
  local cases = {
    {name = "S1", y = 1, a = "alice", b = "bob", rel = "enemy (default)"},
    {name = "S2", y = 21, a = "carol", b = "dave", rel = "cease-fire"},
    {name = "S3", y = 41, a = "erin", b = "frank", rel = "friend"},
  }
  for _, c in ipairs(cases) do
    local fa, fb = ensure_force(c.a), ensure_force(c.b)
    if c.rel == "cease-fire" then fa.set_cease_fire(fb, true); fb.set_cease_fire(fa, true) end
    if c.rel == "friend" then fa.set_friend(fb, true); fb.set_friend(fa, true) end
    build_line(surf, c.y, -99, 99, function(x) return (x >= -41 and x <= 41) and fb or fa end)
    build_stops(surf, c.y, -95, 95, c.name, fa, fa)
    local loco = build_train(surf, c.y, -70, fa, c.name)
    storage.trains[c.name] = {loco = loco, owner = c.a, rel = c.rel, dist = {}, arrivals = 0}
  end

  -- S4: alice's rails and train, but the east stop belongs to bob (enemy)
  local alice, bob = game.forces.alice, game.forces.bob
  build_line(surf, 61, -99, 99, function() return alice end)
  build_stops(surf, 61, -95, 95, "S4", alice, bob)
  storage.trains.S4 = {loco = build_train(surf, 61, -70, alice, "S4"), owner = "alice", rel = "east stop owned by enemy", dist = {}, arrivals = 0}

  -- S5: bob lays a rail across alice's line
  build_line(surf, 81, -21, 21, function() return alice end)
  local can = surf.can_place_entity{name = "straight-rail", position = {1, 79}, direction = defines.direction.north, force = bob, build_check_type = defines.build_check_type.manual}
  local can_cross = surf.can_place_entity{name = "straight-rail", position = {1, 81}, direction = defines.direction.north, force = bob, build_check_type = defines.build_check_type.manual}
  local n = 0
  for y = 75, 87, 2 do
    if surf.create_entity{name = "straight-rail", position = {1, y}, direction = defines.direction.north, force = bob} then n = n + 1 end
  end
  L("S5 crossing: can_place beside", tostring(can), "can_place on the crossing tile", tostring(can_cross), "bob rails created", tostring(n), "of 7")
  local sig = surf.create_entity{name = "rail-signal", position = {-1.5, 79.5}, direction = defines.direction.north, force = bob}
  L("S5 bob signal next to crossing created:", tostring(sig ~= nil))

  -- S6: water gauge
  build_line(surf, 101, -99, 99, function() return alice end)
  build_stops(surf, 101, -95, 95, "S6", alice, alice)
  storage.trains.S6 = {loco = build_train(surf, 101, -70, alice, "S6"), owner = "alice", rel = "water test", dist = {}, arrivals = 0}
  storage.water = {phase = "running"}

  -- S7: same, but the script brakes the dry engine instead of letting it coast
  build_line(surf, 121, -99, 99, function() return alice end)
  build_stops(surf, 121, -95, 95, "S7", alice, alice)
  storage.trains.S7 = {loco = build_train(surf, 121, -70, alice, "S7"), owner = "alice", rel = "water test, scripted brake", dist = {}, arrivals = 0}
  storage.brake = {phase = "running"}

  -- S8: tender. Engines start with 1 coal each; a cargo wagon coupled between them holds 200.
  build_line(surf, 131, -99, 99, function() return alice end)
  build_stops(surf, 131, -95, 95, "S8", alice, alice)
  local la = surf.create_entity{name = "locomotive", position = {-70, 131}, direction = defines.direction.east, force = alice}
  local wg = surf.create_entity{name = "cargo-wagon", position = {-77, 131}, direction = defines.direction.east, force = alice}
  local lb = surf.create_entity{name = "locomotive", position = {-84, 131}, direction = defines.direction.west, force = alice}
  la.insert{name = "coal", count = 1}; lb.insert{name = "coal", count = 1}; wg.insert{name = "coal", count = 200}
  local t8 = la.train
  t8.schedule = {current = 1, records = {
    {station = "S8-East", wait_conditions = {{type = "time", ticks = 120}}},
    {station = "S8-West", wait_conditions = {{type = "time", ticks = 120}}},
  }}
  t8.manual_mode = false
  L("S8 train built: carriages", tostring(#t8.carriages))
  storage.trains.S8 = {loco = la, owner = "alice", rel = "tender", dist = {}, arrivals = 0}
  storage.tender = {la = la, lb = lb, wg = wg}
  storage.setup = true
end

local function run_dry(train)
  local stash = {}
  for i, loco in pairs(train.carriages) do
    local b = loco.burner
    local s = {items = b.inventory.get_contents(), rem = b.remaining_burning_fuel}
    local cur = b.currently_burning
    if cur then s.cur = {name = cur.name.name, quality = cur.quality.name} end
    b.inventory.clear()
    local ok, err = pcall(function() b.currently_burning = nil end)
    if not ok then L("S6 currently_burning=nil failed:", tostring(err)) end
    L("S6 dry loco", tostring(i), "stashed burning", tostring(s.cur and s.cur.name), "remaining J", f(s.rem, 0), "items", serpent.line(s.items), "-> now burning", tostring(b.currently_burning), "rem", f(b.remaining_burning_fuel, 0))
    stash[i] = s
  end
  return stash
end

local function refill(train, stash)
  for i, loco in pairs(train.carriages) do
    local b, s = loco.burner, stash[i]
    for _, it in pairs(s.items) do b.inventory.insert{name = it.name, count = it.count, quality = it.quality} end
    if s.cur then
      local ok, err = pcall(function() b.currently_burning = s.cur; b.remaining_burning_fuel = s.rem end)
      if not ok then L("S6 restore failed:", tostring(err)) end
    end
    L("S6 refilled loco", tostring(i), "burning", tostring(b.currently_burning and b.currently_burning.name.name), "rem", f(b.remaining_burning_fuel, 0))
  end
end

script.on_event(defines.events.on_train_changed_state, function(e)
  if not storage.setup then return end
  for name, rec in pairs(storage.trains) do
    if rec.loco and rec.loco.valid and rec.loco.train.id == e.train.id then
      local st = e.train.state
      if st == defines.train_state.wait_station then
        rec.arrivals = rec.arrivals + 1
        local parts = {}
        for fname, d in pairs(rec.dist) do parts[#parts + 1] = fname .. "=" .. f(d, 1) end
        local stop = e.train.station
        L(name, "ARRIVED tick", tostring(e.tick), "at", tostring(stop and stop.backer_name), "(stop force " .. tostring(stop and stop.force.name) .. ")", "metered tiles:", table.concat(parts, " "))
        rec.dist = {}
      elseif st == defines.train_state.no_path or st == defines.train_state.destination_full or st == defines.train_state.no_schedule then
        L(name, "STATE tick", tostring(e.tick), state_names[st])
      end
    end
  end
end)

local SAMPLE = 5
script.on_event(defines.events.on_tick, function(e)
  local t = e.tick
  if not storage.setup then setup() return end
  -- toll meter: every SAMPLE ticks, charge the distance covered to whoever owns the rail under the front of the train
  if t % SAMPLE == 0 then
    for _, rec in pairs(storage.trains) do
      if rec.loco and rec.loco.valid then
        local tr = rec.loco.train
        local v = math.abs(tr.speed)
        if v > 0 then
          local owner = tr.front_end.rail.force.name
          rec.dist[owner] = (rec.dist[owner] or 0) + v * SAMPLE
        end
      end
    end
  end
  if t % 600 == 0 then
    for name, rec in pairs(storage.trains) do
      if rec.loco and rec.loco.valid then
        local tr = rec.loco.train
        L(name, "[" .. rec.rel .. "]", "tick", tostring(t), "state", state_names[tr.state], "has_path", tostring(tr.has_path), "x", f(rec.loco.position.x, 1), "speed", f(tr.speed, 3), "arrivals", tostring(rec.arrivals))
      end
    end
  end
  -- S6 water gauge
  local w, rec = storage.water, storage.trains.S6
  if rec and rec.loco and rec.loco.valid then
    local tr = rec.loco.train
    if w.phase == "running" and t > 300 and math.abs(tr.speed) > 0.5 and math.abs(rec.loco.position.x) < 20 then
      L("S6 RUN DRY tick", tostring(t), "x", f(rec.loco.position.x, 1), "speed", f(tr.speed, 3))
      w.stash = run_dry(tr); w.phase = "dry"; w.t0 = t; w.x0 = rec.loco.position.x
    elseif w.phase == "dry" then
      if (t - w.t0) % 60 == 0 then L("S6 dry +" .. tostring(t - w.t0), "speed", f(tr.speed, 3), "x", f(rec.loco.position.x, 1), "state", state_names[tr.state]) end
      if tr.speed == 0 and not w.stopped then
        w.stopped = t
        L("S6 STOPPED after", tostring(t - w.t0), "ticks, coasted", f(math.abs(rec.loco.position.x - w.x0), 1), "tiles, state", state_names[tr.state], "manual_mode", tostring(tr.manual_mode))
      end
      if w.stopped and t == w.stopped + 300 then
        refill(tr, w.stash); w.phase = "refilled"
        L("S6 REFILL tick", tostring(t), "state", state_names[tr.state])
      end
    elseif w.phase == "refilled" and math.abs(tr.speed) > 0.3 then
      L("S6 MOVING AGAIN tick", tostring(t), "speed", f(tr.speed, 3), "state", state_names[tr.state])
      w.phase = "done"
    end
  end
  -- S8 tender
  local td = storage.tender
  if td and t % 300 == 0 and td.la.valid then
    L("S8 tick", tostring(t), "front engine coal", tostring(td.la.burner.inventory.get_item_count("coal")), "rear engine coal", tostring(td.lb.burner.inventory.get_item_count("coal")), "wagon coal", tostring(td.wg.get_item_count("coal")), "speed", f(td.la.train.speed, 3))
  end
  -- S7 scripted brake
  local bk, r7 = storage.brake, storage.trains.S7
  if r7 and r7.loco and r7.loco.valid then
    local tr = r7.loco.train
    if bk.phase == "running" and t > 300 and math.abs(tr.speed) > 0.5 and math.abs(r7.loco.position.x) < 20 then
      L("S7 RUN DRY tick", tostring(t), "x", f(r7.loco.position.x, 1), "speed", f(tr.speed, 3))
      bk.stash = run_dry(tr); bk.phase = "dry"; bk.t0 = t; bk.x0 = r7.loco.position.x
    elseif bk.phase == "dry" then
      local v = tr.speed
      if v ~= 0 then
        local nv = math.abs(v) - 0.006
        if nv < 0 then nv = 0 end
        local ok, err = pcall(function() tr.speed = (v > 0) and nv or -nv end)
        if not ok and not bk.err then bk.err = true; L("S7 speed write failed:", tostring(err)) end
      elseif not bk.stopped then
        bk.stopped = t
        L("S7 STOPPED after", tostring(t - bk.t0), "ticks, travelled", f(math.abs(r7.loco.position.x - bk.x0), 1), "tiles, state", state_names[tr.state], "manual_mode", tostring(tr.manual_mode))
      end
      if bk.stopped and t == bk.stopped + 300 then
        L("S7 still at x", f(r7.loco.position.x, 1), "speed", f(tr.speed, 3), "state", state_names[tr.state])
        refill(tr, bk.stash); bk.phase = "refilled"
      end
    elseif bk.phase == "refilled" and math.abs(tr.speed) > 0.3 then
      L("S7 MOVING AGAIN tick", tostring(t), "state", state_names[tr.state]); bk.phase = "done"
    end
  end
end)
