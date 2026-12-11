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
  for _, surf in pairs(game.surfaces) do
    for _, e in pairs(surf.find_entities_filtered{type = "locomotive"}) do S.register(e) end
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

function S.register(entity)
  if entity and entity.valid and entity.type == "locomotive" and not storage.locos[entity.unit_number] then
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
function S.sample()
  local seen, newly_dry, stuck, slow = {}, {}, {}, {}
  local n = C.SAMPLE
  for un, rec in pairs(storage.locos) do
    local e = rec.entity
    if not e.valid then
      storage.locos[un] = nil
    else
      local train = e.train
      local info = seen[train.id]
      if not info then
        info = {train = train, speed = math.abs(train.speed), wet = 0}
        seen[train.id] = info
      end
      if info.speed > 0 and rec.water > 0 then
        rec.water = math.max(0, rec.water - info.speed * n * thirst(e))
      end
      if rec.water <= 0 and not rec.dry then
        rec.dry = true
        newly_dry[#newly_dry + 1] = e
      end
      if rec.dry then draw_fire(rec) else info.wet = info.wet + 1 end
    end
  end
  for id, info in pairs(seen) do
    local train = info.train
    local payer = train.front_stock.force.index
    local owner = train.front_end.rail.force
    if info.speed > 0 then
      if info.wet == 0 then storage.braking[id] = train end
      if info.speed <= C.COUPLE.speed and train.manual_mode then slow[#slow + 1] = train end
      if owner.index ~= payer and F.is_company(owner.index) and F.is_company(payer) then
        E.charge_toll(payer, owner.index, info.speed * n)
      end
    end
    -- Town track: dues for every second inside the station loop, moving or not.
    local town_id
    if (owner.name == "neutral" or train.back_end.rail.force.name == "neutral") and F.is_company(payer) then
      town_id = W.town_holding(train)
    end
    if town_id then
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
      storage.held[id] = nil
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

local function take_water(rec, cap)
  local e = rec.entity
  local towers = e.surface.find_entities_filtered{name = "gr-water-tower", position = e.position, radius = C.WATER.tower_radius}
  for _, tower in pairs(towers) do
    local want = math.min(cap - rec.water, C.WATER.fill)
    if want <= 0 then return end
    local take = math.min(want, tower.get_fluid_count("water"))
    local got = take > 0 and tower.extract_fluid{name = "water", amount = take} or 0
    if got > 0 then
      rec.water = rec.water + got
      local payer, owner = e.force.index, tower.force.index
      if payer ~= owner and F.is_company(owner) and F.is_company(payer) then
        E.pay(payer, owner, E.round2(got * C.WATER.fee))
      end
    end
  end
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

-- Once a second: stoke fireboxes from tenders, and water engines standing by a tower.
function S.service()
  for _, rec in pairs(storage.locos) do
    local e = rec.entity
    if e.valid then
      local train = e.train
      if train.speed == 0 then
        local cap = capacity(e)
        if rec.water < cap then take_water(rec, cap) end
        -- A rescued engine waits until its tank is half full before it sets off again.
        if rec.dry and rec.water >= cap * C.WATER.relight then relight(rec) end
      end
      if not rec.dry then feed_from_tender(rec) end
    end
  end
end

return S
