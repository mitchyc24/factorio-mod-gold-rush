-- Trains standing at a town's platform, or at another company's freight depot, trade on their
-- owner's standing orders. A train with no more business is sent on its way, so it doesn't hold
-- the place up for nothing.
local C = require("scripts.config")
local E = require("scripts.economy")
local M = require("scripts.market")
local S = require("scripts.steam")
local D = {}

function D.init() storage.docked = storage.docked or {} end

function D.on_train_changed_state(e)
  local train = e.train
  if train.state == defines.train_state.wait_station then
    local stop = train.station
    local key = stop and stop.valid and M.of_stop(stop)
    -- A company's own trains load at its own depot with inserters, like anywhere else on its land.
    if key and M.owner(key) ~= train.front_stock.force.index then
      storage.docked[train.id] = {train = train, market = key, last = game.tick}
    end
  else
    storage.docked[train.id] = nil
  end
end

-- A train's cargo is what is in its boxcars. The tender is fuel: nothing is ever sold out of
-- it, and the only thing bought into it is coal.
local function inventories(train, fi)
  local cargo, tenders = {}, {}
  for _, wagon in pairs(train.cargo_wagons) do
    if wagon.force.index == fi then   -- never anyone else's car, however it came to be in the train
      local inv = wagon.get_inventory(defines.inventory.cargo_wagon)
      if wagon.name == "gr-tender" then tenders[#tenders + 1] = inv else cargo[#cargo + 1] = inv end
    end
  end
  return cargo, tenders
end

-- Towns and stores deal in goods of normal quality only. Counting, taking and putting all name
-- it, so that what is counted is what is taken: a count of every quality with a removal of only
-- normal ones would pay for goods that never left the train.
local function count(invs, item)
  local n = 0
  for _, inv in ipairs(invs) do n = n + inv.get_item_count{name = item, quality = "normal"} end
  return n
end

local function room(invs, item)
  local n = 0
  for _, inv in ipairs(invs) do n = n + inv.get_insertable_count{name = item, quality = "normal"} end
  return n
end

-- Returns how many could not be taken (none, as long as they were counted first).
local function take(invs, item, n)
  for _, inv in ipairs(invs) do
    if n <= 0 then break end
    n = n - inv.remove{name = item, count = n, quality = "normal"}
  end
  return n
end

local function put(invs, item, n)
  for _, inv in ipairs(invs) do
    if n <= 0 then break end
    n = n - inv.insert{name = item, count = n, quality = "normal"}
  end
  return n
end

-- Carry out one round of a train's orders at a market. Returns true if anything changed hands.
-- An order may both sell and buy: the train sells where the price meets the order's minimum and
-- buys where it is within its maximum, which is how one order for everywhere carries a good from
-- the towns that make it to the towns that want it. visit is what the train has done at this
-- stop, {sold = {item = true}, bought = {item = true}}: what it has sold here it doesn't buy
-- back, and what it has bought here it doesn't sell, or an order with no limits, or with limits
-- that overlap, would pass the same crates back and forth and lose the spread every round.
local function trade(train, fi, key, visit)
  local orders = E.orders_at(fi, key)   -- the market's own, and the company's orders for everywhere
  if #orders == 0 then return false end
  visit = visit or {}
  visit.sold, visit.bought = visit.sold or {}, visit.bought or {}
  local cargo, tenders = inventories(train, fi)
  -- A town's prices keep within fixed bounds. A store's are whatever its owner writes, and can be
  -- rewritten at any moment, so at a store an order only runs if it names its price limit.
  local store = M.is_depot(key)
  local traded = false
  for _, entry in ipairs(orders) do
    local item, o = entry.item, entry.order
    if o.sell and not visit.bought[item] and (o.sell_min or not store) then
      local n = math.min(count(cargo, item), C.DOCK_BATCH)
      if n > 0 then
        local sold = M.sell(fi, key, item, n, o.sell_min)
        if sold > 0 then
          local short = take(cargo, item, sold)
          if short > 0 then log("GoldRush: a train sold " .. sold .. " " .. item .. " but only " .. (sold - short) .. " could be taken") end
          S.forget(fi, item, sold - short)
          visit.sold[item] = true
          traded = true
        end
      end
    end
    if o.buy and (o.buy_max or not store) then
      -- Coal goes to the tender first, then to the boxcars up to the quantity asked for. The
      -- tender is never sold out of, so filling it is no buying back.
      local fuel = (item == "coal") and room(tenders, item) or 0
      local freight = visit.sold[item] and 0 or math.min(math.max(0, (o.buy_qty or 0) - count(cargo, item)), room(cargo, item))
      local n = math.min(C.DOCK_BATCH, fuel + freight)
      if n > 0 then
        local bought = M.buy(fi, key, item, n, o.buy_max)
        if bought > 0 then
          local for_tender = math.min(bought, fuel)
          local left = (for_tender > 0) and put(tenders, item, for_tender) or 0
          local for_cargo = bought - for_tender + left
          if for_cargo > 0 then
            put(cargo, item, for_cargo)
            visit.bought[item] = true
          end
          traded = true
        end
      end
    end
  end
  return traded
end

D.trade = trade

-- Move a train on to the next stop in its schedule.
local function send_on(train)
  if train.manual_mode then return end
  local schedule = train.schedule
  if schedule and #schedule.records > 1 then
    train.go_to_station(schedule.current % #schedule.records + 1)
  end
end

-- Returns the set of force indexes whose balance changed.
function D.process()
  local changed = {}
  for id, d in pairs(storage.docked) do
    local train = d.train
    local key = d.market or d.town
    if not train.valid or train.state ~= defines.train_state.wait_station or not M.exists(key) then
      storage.docked[id] = nil
    else
      local fi = train.front_stock.force.index
      d.visit = d.visit or {}   -- a record from before 0.8.1 has none
      if trade(train, fi, key, d.visit) then
        d.last = game.tick
        changed[fi] = true
        local owner = M.owner(key)
        if owner then changed[owner] = true end
      elseif game.tick - d.last >= C.STATION.idle then
        storage.docked[id] = nil
        send_on(train)
      end
    end
  end
  return changed
end

return D
