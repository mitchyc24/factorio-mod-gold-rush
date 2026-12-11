-- Steam engines: water, tenders, running dry, and the toll meter that rides along with them.
local C = require("scripts.config")
local E = require("scripts.economy")
local F = require("scripts.companies")
local W = require("scripts.world")
local S = {}

function S.init()
  storage.locos = storage.locos or {}       -- unit number -> {entity, water, dry, stash}
  storage.braking = storage.braking or {}   -- train id -> train, for dry trains still rolling
  storage.held = storage.held or {}         -- train id -> ticks spent held at a signal inside a town
  -- What has been worked out about a train that is standing still, so that it isn't worked out
  -- again every second: train id -> {way = whose way it is in (scripts/trains.lua), town_stale}.
  -- A train's entry is dropped the moment it is seen moving.
  storage.parked = {}
  storage.in_town = storage.in_town or {}   -- train id -> train, for trains inside a town's station loop
  storage.tower_epoch = storage.tower_epoch or 0   -- goes up when a water tower is built
  -- Water towers and the fee each charges other companies: unit number -> {entity, fee, pending,
  -- sign}. fee is nil until the owner sets one; pending is a raise waiting out its notice.
  storage.towers = storage.towers or {}
  storage.tower_raises = storage.tower_raises or {}   -- unit number -> true, for towers with a raise pending
  for un, t in pairs(storage.towers) do
    if not t.entity.valid then
      storage.towers[un] = nil
      storage.tower_raises[un] = nil
    end
  end
  storage.rail_epoch = storage.rail_epoch or 0     -- goes up when track or a signal is laid or taken up, or changes hands
  for _, surf in pairs(game.surfaces) do
    for _, e in pairs(surf.find_entities_filtered{type = "locomotive"}) do S.register(e) end
    -- Towers built before they had a fee of their own get one now (the one every tower had).
    for _, e in pairs(surf.find_entities_filtered{name = "gr-water-tower"}) do S.tower(e) end
  end
end

-- An engine's own tank, and the water it uses for each tile it travels.
local function tank(entity)
  local class = C.ENGINES[entity.name]
  return class and class.tank or C.WATER.loco
end
local function thirst(entity)
  local class = C.ENGINES[entity.name]
  return (class and class.thirst or 1) * C.WATER.per_tile
end
S.tank, S.thirst = tank, thirst

-- Picking an engine up and setting it down again doesn't fill its tank. The water an engine
-- held when it was taken off the track is remembered for its company and class, and the next
-- engine of that class the company sets down gets the least of what is remembered. An engine
-- fresh from the works has nothing remembered, so it starts full.
local function shelf(force_index, name)
  storage.shelved = storage.shelved or {}
  local key = force_index .. ":" .. name
  storage.shelved[key] = storage.shelved[key] or {}
  return storage.shelved[key]
end

local function take_least(list)
  local best
  for i = 1, #list do
    if not best or list[i] < list[best] then best = i end
  end
  return best and table.remove(list, best) or nil
end

-- Water towers' fees ------------------------------------------------------------------------
-- A tower's owner sets what other companies pay for each unit of water their engines take there;
-- their own engines pay nothing. As with tolls, a cut is immediate and a raise waits out a
-- notice, so a train that set off for a tower at one price isn't charged another. The map
-- setting caps every fee, whatever its owner asked for. The fee goes with the tower if its land
-- changes hands: it only ever earns its owner money, so the new owner loses nothing by it.

local function fee_cap()
  local s = settings.global["gr-water-fee-cap"]
  return s and s.value or C.WATER.fee
end

local function dollars(x) return string.format("%.2f", x) end

-- The fee written above the tower, for anyone who looks with Alt held down.
local function draw_sign(t)
  local e = t.entity
  local fee = math.min(t.fee or C.WATER.fee, fee_cap())
  local text = {"gold-rush.tower-sign", dollars(fee)}
  if t.pending then text = {"gold-rush.tower-sign-rising", dollars(fee), dollars(math.min(t.pending.fee, fee_cap()))} end
  if t.sign and t.sign.valid then
    t.sign.text = text
  else
    t.sign = rendering.draw_text{text = text, surface = e.surface, target = {entity = e, offset = {0, -4.2}},
      color = {r = 0.65, g = 0.85, b = 1}, scale = 1.1, alignment = "center", only_in_alt_mode = true}
  end
end

-- A tower's record, made the first time it is asked for (a script may build a tower without
-- saying so).
function S.tower(entity)
  if not (entity and entity.valid and entity.name == "gr-water-tower") then return nil end
  local un = entity.unit_number
  local t = storage.towers[un]
  if not t then
    t = {entity = entity}
    storage.towers[un] = t
    draw_sign(t)
  end
  return t
end

-- What the tower charges other companies for a unit of water now, and the raise waiting, if any.
function S.tower_fee(entity)
  local t = S.tower(entity)
  if not t then return 0 end
  local p = t.pending
  if p and game.tick >= p.tick then
    t.fee, t.pending = p.fee, nil
    storage.tower_raises[entity.unit_number] = nil
    draw_sign(t)
    p = nil
  end
  local cap = fee_cap()
  return math.min(t.fee or C.WATER.fee, cap), p and math.min(p.fee, cap) or nil, p and p.tick or nil
end

-- The owner sets a new fee. Returns true, or false and why not.
function S.set_tower_fee(entity, by, fee)
  local t = S.tower(entity)
  if not t then return false, "gone" end
  if entity.force.index ~= by then return false, "not-your-tower" end
  fee = math.max(0, math.min(fee_cap(), E.round2(fee)))
  local now = S.tower_fee(entity)
  if fee <= now then
    t.fee, t.pending = fee, nil
    storage.tower_raises[entity.unit_number] = nil
  else
    t.pending = {fee = fee, tick = game.tick + C.WATER.notice}
    storage.tower_raises[entity.unit_number] = true
  end
  draw_sign(t)
  return true
end

-- Every ten seconds: raises whose notice is up take effect, so the signs above the towers say
-- what is charged. Only the towers with a raise pending are looked at.
function S.settle_fees()
  for un in pairs(storage.tower_raises) do
    local t = storage.towers[un]
    if t and t.entity.valid then S.tower_fee(t.entity) else storage.tower_raises[un] = nil end
  end
end

-- The map setting that caps every fee has changed: the signs say what is charged now. Only
-- ever done when an admin changes the setting.
function S.redraw_signs()
  for _, t in pairs(storage.towers) do
    if t.entity.valid then draw_sign(t) end
  end
end

-- A tower taken down.
function S.removed(entity)
  if entity and entity.valid and entity.name == "gr-water-tower" then
    storage.towers[entity.unit_number] = nil
    storage.tower_raises[entity.unit_number] = nil
  end
end

function S.register(entity)
  if not (entity and entity.valid) then return end
  -- A new tower: engines standing by that found none to drink from look again.
  if entity.name == "gr-water-tower" then
    storage.tower_epoch = storage.tower_epoch + 1
    S.tower(entity)
  end
  if entity.type == "locomotive" and not storage.locos[entity.unit_number] then
    local water = tank(entity)
    local remembered = take_least(shelf(entity.force.index, entity.name))
    if remembered then water = math.min(water, remembered) end
    storage.locos[entity.unit_number] = {entity = entity, water = water, dry = false}
  end
end

-- An engine is taken off the track by hand. `buffer` is what the player is about to receive.
function S.on_mined(entity, buffer)
  if not (entity and entity.valid and entity.type == "locomotive") then return end
  local rec = storage.locos[entity.unit_number]
  if not rec then return end
  storage.locos[entity.unit_number] = nil
  local list = shelf(entity.force.index, entity.name)
  list[#list + 1] = rec.water
  -- The fire drawn from a dry engine goes with it.
  local st = rec.stash
  if st then
    for _, it in ipairs(st.items) do
      local stack = {name = it.name, count = it.count, quality = it.quality}
      local put = buffer and buffer.insert(stack) or 0
      if put < it.count then
        stack.count = it.count - put
        entity.surface.spill_item_stack{position = entity.position, stack = stack, force = entity.force}
      end
    end
  end
end

-- An engine sold back to a town is gone for good: forget the emptiest tank remembered.
function S.forget(force_index, name, n)
  if not C.ENGINES[name] then return end
  local list = shelf(force_index, name)
  for _ = 1, n do take_least(list) end
end

-- Water capacity of an engine: its own tank plus an equal share of the train's tenders.
local function capacity(entity)
  local locos, tenders = 0, 0
  for _, c in pairs(entity.train.carriages) do
    if c.type == "locomotive" then locos = locos + 1 elseif c.name == "gr-tender" then tenders = tenders + 1 end
  end
  return tank(entity) + C.WATER.per_tender * tenders / math.max(locos, 1)
end
S.capacity = capacity

-- For a whole train: water held, capacity, and how many tiles it can run on what it holds and
-- on full tanks. The range is that of the engine that would run dry first.
function S.train_water(train)
  local held, cap, range, full = 0, 0, nil, nil
  for _, c in pairs(train.carriages) do
    local rec = c.type == "locomotive" and storage.locos[c.unit_number]
    if rec then
      local cc, use = capacity(c), thirst(c)
      held = held + rec.water
      cap = cap + cc
      range = math.min(range or math.huge, rec.water / use)
      full = math.min(full or math.huge, cc / use)
    end
  end
  return held, cap, range or 0, full or 0
end

-- An engine without water can't make steam: its fire is drawn and set aside.
local function draw_fire(rec)
  local b = rec.entity.burner
  rec.stash = rec.stash or {items = {}}
  local st = rec.stash
  for _, it in pairs(b.inventory.get_contents()) do st.items[#st.items + 1] = it end
  b.inventory.clear()
  local cur = b.currently_burning
  if cur then
    if st.cur then
      st.items[#st.items + 1] = {name = cur.name.name, count = 1, quality = cur.quality.name}
    else
      st.cur = {name = cur.name.name, quality = cur.quality.name}
      st.rem = b.remaining_burning_fuel
    end
    b.currently_burning = nil
  end
end

local function relight(rec)
  local e, st = rec.entity, rec.stash
  rec.dry = false
  rec.stash = nil
  if not st then return end
  local b = e.burner
  if st.cur then
    b.currently_burning = st.cur
    b.remaining_burning_fuel = st.rem
  end
  for _, it in ipairs(st.items) do
    local stack = {name = it.name, count = it.count, quality = it.quality}
    local put = b.inventory.insert(stack)
    if put < it.count then
      stack.count = it.count - put
      e.surface.spill_item_stack{position = e.position, stack = stack, force = e.force}
    end
  end
end

-- Every few ticks: use water, catch engines that run dry, and meter tolls and station dues.
-- Returns engines that ran dry in this step, trains stuck inside a town as {force_index, town_id},
-- and trains being driven by hand slowly enough to couple on to whatever they come up to.
--
-- Only trains that are moving are looked at, and trains inside a town's station loop, which pay
-- dues whether they move or not. The game picks out the moving ones itself; a yard full of
-- parked trains costs nothing here. Engines standing still are seen to once a second (S.service).
function S.sample()
  local newly_dry, stuck, slow = {}, {}, {}
  local n = C.SAMPLE
  local locos, parked, in_town = storage.locos, storage.parked, storage.in_town
  local todo, moving = {}, {}
  for _, train in pairs(game.train_manager.get_trains{is_moving = true}) do
    local id = train.id
    moving[id] = true
    parked[id] = nil
    todo[#todo + 1] = {train = train, id = id, speed = math.abs(train.speed)}
  end
  for id, train in pairs(in_town) do
    if not train.valid then
      in_town[id] = nil
      storage.held[id] = nil
    elseif not moving[id] then
      todo[#todo + 1] = {train = train, id = id, speed = 0}
    end
  end
  for _, info in ipairs(todo) do
    local train, id, speed = info.train, info.id, info.speed
    local wet, known = 0, false
    local movers = train.locomotives
    for _, group in ipairs({movers.front_movers, movers.back_movers}) do
      for _, e in ipairs(group) do
        local rec = locos[e.unit_number]
        if rec then
          known = true
          if speed > 0 then
            rec.spot = nil   -- wherever it stops next, it looks for a water tower afresh
            if rec.water > 0 then rec.water = math.max(0, rec.water - speed * n * thirst(e)) end
          end
          if rec.water <= 0 and not rec.dry then
            rec.dry = true
            newly_dry[#newly_dry + 1] = e
          end
          if rec.dry then draw_fire(rec) else wet = wet + 1 end
        end
      end
    end
    -- A train none of whose engines is on the books (one a script made without saying so) is
    -- left alone, as it always was.
    if known then
      local payer = train.front_stock.force.index
      local owner = train.front_end.rail.force
      if speed > 0 then
        if wet == 0 then storage.braking[id] = train end
        if speed <= C.COUPLE.speed and train.manual_mode then slow[#slow + 1] = train end
        if owner.index ~= payer and F.is_company(owner.index) and F.is_company(payer) then
          E.charge_toll(payer, owner.index, speed * n)
        end
      end
      -- Town track: dues for every second inside the station loop, moving or not.
      local town_id
      if (owner.name == "neutral" or train.back_end.rail.force.name == "neutral") and F.is_company(payer) then
        town_id = W.town_holding(train)
      end
      if town_id then
        in_town[id] = train
        E.charge_dues(payer, town_id, n / 60)
        -- A train that can't get out holds up everybody: say so once a minute.
        if train.state == defines.train_state.wait_signal then
          local held = (storage.held[id] or 0) + n
          storage.held[id] = held
          if held % C.STATION.stuck < n then stuck[#stuck + 1] = {force_index = payer, town_id = town_id} end
        else
          storage.held[id] = nil
        end
      else
        in_town[id] = nil
        storage.held[id] = nil
      end
    end
  end
  return newly_dry, stuck, slow
end

-- Every tick, but only while a dry train is still rolling.
function S.brake()
  for id, train in pairs(storage.braking) do
    if not train.valid or train.speed == 0 then
      storage.braking[id] = nil
    else
      local v = train.speed
      local nv = math.max(0, math.abs(v) - C.WATER.brake)
      train.speed = (v > 0) and nv or -nv
    end
  end
end

local function feed_from_tender(rec)
  local e = rec.entity
  local firebox = e.burner.inventory
  if firebox.get_item_count() >= C.TENDER_FEED_BELOW then return end
  for _, c in pairs(e.train.carriages) do
    if c.name == "gr-tender" then
      local inv = c.get_inventory(defines.inventory.cargo_wagon)
      for _, it in pairs(inv.get_contents()) do
        if prototypes.item[it.name].fuel_value > 0 then
          local put = firebox.insert{name = it.name, count = math.min(it.count, C.TENDER_FEED_BATCH), quality = it.quality}
          if put > 0 then
            inv.remove{name = it.name, count = put, quality = it.quality}
            return
          end
        end
      end
    end
  end
end

-- The water towers within reach of a standing engine. They are looked for once when it stops,
-- and again when a tower is built anywhere, not every second it stands there: most engines
-- that stand short of water stand nowhere near a tower. (S.sample forgets them when it moves.)
-- A tower a script puts up without raising an event is found when the list is next made
-- afresh: every ten seconds and up to nine more, by the engine's number. Engines that stopped
-- in the same second, or that all looked again because a tower was built, would otherwise
-- search on the same tick every ten seconds for as long as they stood: in a yard of a hundred
-- dry engines that was a tick of twice the usual length.
local SPOT_KEPT = 600
local function towers_near(rec)
  local spot, tick = rec.spot, game.tick
  if spot and spot.epoch == storage.tower_epoch and tick < spot.stale then return spot.towers end
  local e = rec.entity
  local towers = e.surface.find_entities_filtered{name = "gr-water-tower", position = e.position, radius = C.WATER.tower_radius}
  rec.spot = {towers = towers, epoch = storage.tower_epoch, stale = tick + SPOT_KEPT + 60 * (e.unit_number % 10)}
  return towers
end

-- Water an engine from the towers beside it. What is paid for it at other companies' towers is
-- added to `paid` as {engine, owner, cost, fee}, for the company to be told.
local function take_water(rec, cap, paid)
  local e = rec.entity
  for _, tower in pairs(towers_near(rec)) do
    local want = math.min(cap - rec.water, C.WATER.fill)
    if want <= 0 then return end
    local take = tower.valid and math.min(want, tower.get_fluid_count("water")) or 0
    local got = take > 0 and tower.extract_fluid{name = "water", amount = take} or 0
    if got > 0 then
      rec.water = rec.water + got
      local payer, owner = e.force.index, tower.force.index
      if payer ~= owner and F.is_company(owner) and F.is_company(payer) then
        local fee = S.tower_fee(tower)
        local cost = E.charge_water(payer, owner, got * fee)
        if cost > 0 and paid then paid[#paid + 1] = {engine = e, owner = owner, cost = cost, fee = fee} end
      end
    end
  end
end

-- The towers an engine standing still has found beside it, if it has looked: nothing is
-- searched for here. For the window beside the train's.
function S.towers_by(train)
  local seen, out = {}, {}
  for _, c in pairs(train.carriages) do
    local rec = c.type == "locomotive" and storage.locos[c.unit_number]
    local spot = rec and rec.spot
    if spot then
      for _, tower in pairs(spot.towers) do
        if tower.valid and not seen[tower.unit_number] then
          seen[tower.unit_number] = true
          out[#out + 1] = tower
        end
      end
    end
  end
  return out
end

-- One engine watered as if a second had passed (for the tests).
function S.top_up(entity)
  local rec = entity and entity.valid and storage.locos[entity.unit_number]
  if not rec then return {} end
  local paid = {}
  take_water(rec, capacity(entity), paid)
  return paid
end

-- Water carried to an engine by hand. A dry engine is relit at once: whoever brought the
-- barrel is standing there, and can bring another.
function S.pour(entity, amount)
  local rec = entity and entity.valid and storage.locos[entity.unit_number]
  if not rec then return 0 end
  local put = math.min(amount, capacity(entity) - rec.water)
  if put <= 0 then return 0 end
  rec.water = rec.water + put
  if rec.dry then relight(rec) end
  return put
end

-- May this company water that engine by hand? Its own, always. Another company's only where it
-- is in the way: on this company's track or a town's. Otherwise a rival could send a stranded
-- train limping on to their own line, to run dry again there and pay them for it.
local function may_water(by, e)
  if not by or e.force.index == by then return true end
  for _, rail in pairs(e.train.get_rails()) do
    if rail.force.index == by or rail.force.name == "neutral" then return true end
  end
  return false
end

-- A barrel of water emptied at a spot. It goes into the engine standing there that needs it
-- most. `by` is the company pouring (nil: no questions asked). Returns the water poured and
-- the engine, or 0 and why not.
function S.barrel(surf, position, by)
  local best, best_share, why
  for _, e in pairs(surf.find_entities_filtered{type = "locomotive", position = position, radius = C.WATER.barrel_reach}) do
    local rec = storage.locos[e.unit_number]
    if rec then
      if e.train.speed ~= 0 then
        why = why or "moving"
      elseif not may_water(by, e) then
        why = "not-yours"
      else
        local share = rec.water / capacity(e)
        if not best_share or share < best_share then best, best_share = e, share end
      end
    end
  end
  if not best then return 0, why or "no-engine" end
  local put = S.pour(best, C.WATER.barrel)
  if put <= 0 then return 0, "tank-full" end
  return put, best
end

-- A train standing inside a town's station loop pays dues like one that drove in (S.sample
-- keeps the list). One that was never seen arriving, because it was set down or coupled
-- together there, is found here. Looked at once for each place a train stands, and again every
-- ten seconds in case the track under it has changed hands. The second look comes up to nine
-- seconds late, by the train's number: trains that stopped in the same second (a yard set down
-- by a blueprint, a game just loaded) would otherwise all be looked at again on one tick, every
-- ten seconds for as long as they stood.
local TOWN_KEPT = 600
local function find_in_town(train, id)
  if storage.in_town[id] then return end
  local p, tick = storage.parked[id], game.tick
  if p and p.town_stale and tick < p.town_stale then return end
  if not p then
    p = {}
    storage.parked[id] = p
  end
  p.town_stale = tick + TOWN_KEPT + (p.town_stale and 0 or 60 * (id % 10))
  if not F.is_company(train.front_stock.force.index) then return end
  if train.front_end.rail.force.name == "neutral" or train.back_end.rail.force.name == "neutral" then
    if W.town_holding(train) then storage.in_town[id] = train end
  end
end

-- An engine's capacity changes only when its train does, and then the game gives the train a
-- new number.
local function capacity_of(rec, e, train_id)
  if rec.cap_train ~= train_id then
    rec.cap_train, rec.cap = train_id, capacity(e)
  end
  return rec.cap
end

-- Once a second: stoke fireboxes from tenders, water engines standing by a tower, and see to
-- the engines that are standing still (S.sample sees only to those that move). Returns the
-- engines found dry, and what was paid for water at other companies' towers.
function S.service()
  local newly_dry, stopped, paid = {}, {}, {}
  for un, rec in pairs(storage.locos) do
    local e = rec.entity
    if not e.valid then
      storage.locos[un] = nil
    else
      local train = e.train
      local id = train.id
      local still = stopped[id]
      if still == nil then
        still = train.speed == 0
        stopped[id] = still
        if still then find_in_town(train, id) end
      end
      if still then
        if rec.water <= 0 and not rec.dry then
          rec.dry = true
          newly_dry[#newly_dry + 1] = e
        end
        if rec.dry then draw_fire(rec) end
        local cap = capacity_of(rec, e, id)
        if rec.water < cap then take_water(rec, cap, paid) end
        -- A rescued engine waits until its tank is half full before it sets off again.
        if rec.dry and rec.water >= cap * C.WATER.relight then relight(rec) end
      end
      if not rec.dry then feed_from_tender(rec) end
    end
  end
  return newly_dry, paid
end

return S
