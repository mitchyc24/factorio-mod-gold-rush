-- Freight depots: a company's own store. A depot is a warehouse on the company's land. Its
-- owner sets a price list: for each good, a price to sell at, a price to buy at, or both. Other
-- companies' trains that stop at the depot's station trade with it on their standing orders,
-- just as they do in a town, and their owners can trade by hand when they stand beside it.
--
-- Goods are real: a depot sells only what is in its warehouse and what it buys is put there.
-- Money goes straight from buyer to seller. Nothing is sold on credit.
local C = require("scripts.config")
local E = require("scripts.economy")
local Depot = {}

function Depot.init()
  storage.depots = storage.depots or {}   -- unit number -> {entity, prices = {item -> {sell, buy, want, slide}}, sold, bought}
  -- Which store a station serves, and which station serves a store, are found by searching
  -- round about. What is found is kept until a station or a store is built, taken away or
  -- changes hands anywhere (the count below goes up), and looked for afresh every so often
  -- all the same, in case a script has built one without saying so.
  storage.store_epoch = storage.store_epoch or 0
  storage.stop_depot = {}                 -- a station's unit number -> {epoch, stale, depot = unit number or false}
  for _, d in pairs(storage.depots) do d.station = nil end
end

local LOOKUP_KEPT = 600
local function fresh(cache)
  return cache and cache.epoch == storage.store_epoch and game.tick < cache.stale
end
local function stamp(cache, unit_number)
  cache.epoch, cache.stale = storage.store_epoch, game.tick + LOOKUP_KEPT + 60 * (unit_number % 7)
  return cache
end

-- A station or a store has been built or taken away.
function Depot.changed(entity)
  if entity and entity.valid and (entity.type == "train-stop" or entity.name == C.DEPOT.name) then
    storage.store_epoch = storage.store_epoch + 1
    if entity.type == "train-stop" then storage.stop_depot[entity.unit_number] = nil end
  end
end

-- A depot that changes hands (its land was sold) starts again with an empty price list: the
-- new owner must not be left buying and selling at prices the old one wrote.
local function current(d)
  local owner = d.entity.force.index
  if d.owner ~= owner then
    if d.owner then d.prices, d.sold, d.bought, d.station = {}, 0, 0, nil end
    d.owner = owner
  end
  return d
end

function Depot.register(entity)
  if not (entity and entity.valid and entity.name == C.DEPOT.name) then return nil end
  local d = storage.depots[entity.unit_number]
  if not d then
    d = {entity = entity, owner = entity.force.index, prices = {}, sold = 0, bought = 0}
    storage.depots[entity.unit_number] = d
    storage.store_epoch = storage.store_epoch + 1
  end
  return current(d)
end

function Depot.remove(entity)
  if entity and entity.valid and entity.name == C.DEPOT.name then storage.depots[entity.unit_number] = nil end
end

function Depot.get(id)
  local d = storage.depots[id]
  if d and not d.entity.valid then
    storage.depots[id] = nil
    return nil
  end
  return d and current(d)
end

function Depot.owner(d) return d.entity.force.index end

-- Every depot still standing, oldest first.
function Depot.list()
  local out = {}
  for id in pairs(storage.depots) do
    local d = Depot.get(id)
    if d then out[#out + 1] = d end
  end
  table.sort(out, function(a, b) return a.entity.unit_number < b.entity.unit_number end)
  return out
end

local function dist2(a, b)
  local dx, dy = a.x - b.x, a.y - b.y
  return dx * dx + dy * dy
end

-- The depot a station serves: the nearest one of the same company within reach.
function Depot.of_stop(stop)
  local un = stop.unit_number
  local cache = storage.stop_depot[un]
  if fresh(cache) then
    if not cache.depot then return nil end
    local d = Depot.get(cache.depot)
    if d then return d end
  end
  local best, bd
  for _, e in pairs(stop.surface.find_entities_filtered{name = C.DEPOT.name, force = stop.force, position = stop.position, radius = C.DEPOT.reach}) do
    local d2 = dist2(e.position, stop.position)
    if not bd or d2 < bd or (d2 == bd and e.unit_number < best.unit_number) then best, bd = e, d2 end
  end
  local d = best and Depot.register(best) or nil
  -- (stamped after the depot is registered: a store first seen here moves the count on)
  storage.stop_depot[un] = stamp({depot = best and best.unit_number or false}, un)
  return d
end

-- A depot's station: the nearest of its company's stops that serves it.
function Depot.station(d)
  local cache = d.station
  if fresh(cache) and (cache.stop == false or cache.stop.valid) then return cache.stop or nil end
  local e = d.entity
  local stops = e.surface.find_entities_filtered{type = "train-stop", force = e.force, position = e.position, radius = C.DEPOT.reach}
  table.sort(stops, function(a, b)
    local da, db = dist2(a.position, e.position), dist2(b.position, e.position)
    if da ~= db then return da < db end
    return a.unit_number < b.unit_number
  end)
  local found
  for _, stop in ipairs(stops) do
    if Depot.of_stop(stop) == d then found = stop break end
  end
  d.station = stamp({stop = found or false}, e.unit_number)
  return found
end

function Depot.station_name(d)
  local stop = Depot.station(d)
  return stop and stop.backer_name or nil
end

local function inventory(d) return d.entity.get_inventory(defines.inventory.chest) end

function Depot.stock(d, item) return inventory(d).get_item_count{name = item, quality = "normal"} end

-- The goods a depot deals in, in display order.
function Depot.goods(d)
  local out = {}
  for _, item in ipairs(C.STORE_ITEMS) do
    local p = d.prices[item]
    if p and (p.sell or p.buy) then out[#out + 1] = item end
  end
  return out
end

-- Sliding prices. An owner can let a good's prices move with the stock, the way a town's do:
-- the listed prices hold when the depot has exactly the amount under "Up to"; they rise as it
-- empties and fall as it fills, between the same limits a town's prices keep to.
local function factor(p, stock)
  if not (p.slide and p.want and p.want > 0) then return 1 end
  local f = (p.want / math.max(stock, 1)) ^ C.ELASTICITY
  return math.max(C.PRICE_FLOOR, math.min(C.PRICE_CEILING, f))
end

-- What a visitor pays for one when the depot holds `stock`.
-- A sliding price never slides below a cent.
local function ask_at(p, stock) return math.max(0.01, E.round2(p.sell * factor(p, stock))) end
-- What a visitor is paid for one when the depot holds `stock`. As in a town, the unit is priced
-- as if it were already in the depot, so buying one and selling it back never pays.
local function bid_at(p, stock) return math.max(0.01, E.round2(p.buy * factor(p, stock + 1))) end

-- What a visitor pays for one, or nil if it isn't for sale.
function Depot.ask(d, item)
  local p = d.prices[item]
  return p and p.sell and ask_at(p, Depot.stock(d, item)) or nil
end

-- What a visitor is paid for one, or nil if the depot isn't buying.
function Depot.bid(d, item)
  local p = d.prices[item]
  return p and p.buy and bid_at(p, Depot.stock(d, item)) or nil
end

-- How many more the depot will take.
function Depot.wanted(d, item)
  local p = d.prices[item]
  if not (p and p.buy) then return 0 end
  local room = inventory(d).get_insertable_count{name = item, quality = "normal"}
  if p.want then return math.max(0, math.min(room, p.want - Depot.stock(d, item))) end
  return room
end

-- Set one entry of the price list. field is "sell", "buy", "want" or "slide"; nil clears it.
function Depot.set_price(d, item, field, value)
  if not C.STORE_ITEM_SET[item] then return false end
  if field == "slide" then
    value = value and true or nil
  elseif value ~= nil then
    value = tonumber(value)
    if not value or value < 0 then return false end
    if value ~= value or value == math.huge then return false end
    if field == "want" then value = math.floor(math.min(value, 1e9)) else value = E.round2(math.min(value, C.DEPOT.max_price)) end
    -- A price of nothing is no price: goods are never given away or taken for free by mistake.
    if field ~= "want" and value <= 0 then value = nil end
  end
  local p = d.prices[item] or {}
  p[field] = value
  d.prices[item] = (p.sell or p.buy or p.want or p.slide) and p or nil
  return true
end

-- A visitor buys up to n from the depot. Returns units bought, total cost and, if it stopped
-- short, why. The caller takes delivery of the goods.
function Depot.buy(force_index, d, item, n, max_price)
  if force_index == Depot.owner(d) then return 0, 0, "own-depot" end
  local p = d.prices[item]
  if not (p and p.sell) then return 0, 0, "not-sold" end
  local have = Depot.stock(d, item)
  local a = E.account(force_index)
  local purse = math.max(a.balance, 0)
  -- One at a time, so that a sliding price moves with each unit.
  local count, cost, why = 0, 0, nil
  while count < n do
    local price = ask_at(p, have - count)
    if max_price and price > max_price then why = "price" break end
    if have - count < 1 then why = "no-stock" break end
    if price > 0 and purse - cost < price - 1e-9 then why = "no-money" break end
    count = count + 1
    cost = cost + price
  end
  if count < 1 then return 0, 0, why end
  local taken = inventory(d).remove{name = item, count = count, quality = "normal"}
  if taken < count then
    count, cost = taken, 0
    for i = 0, count - 1 do cost = cost + ask_at(p, have - i) end
  end
  cost = E.round2(cost)
  a.balance = E.round2(a.balance - cost)
  E.credit(Depot.owner(d), cost)
  d.sold = E.round2(d.sold + cost)
  return count, cost, why
end

-- A visitor sells up to n to the depot. Returns units sold, total revenue and, if it stopped
-- short, why. The caller hands over the goods.
function Depot.sell(force_index, d, item, n, min_price)
  local owner = Depot.owner(d)
  if force_index == owner then return 0, 0, "own-depot" end
  local p = d.prices[item]
  if not (p and p.buy) then return 0, 0, "not-bought" end
  local have = Depot.stock(d, item)
  local wanted = Depot.wanted(d, item)
  local a = E.account(owner)
  local purse = math.max(a.balance, 0)
  local count, revenue, why = 0, 0, nil
  while count < n do
    local price = bid_at(p, have + count)
    if min_price and price < min_price then why = "price" break end
    if count >= wanted then why = "depot-full" break end
    if price > 0 and purse - revenue < price - 1e-9 then why = "no-treasury" break end
    count = count + 1
    revenue = revenue + price
  end
  if count < 1 then return 0, 0, why end
  local put = inventory(d).insert{name = item, count = count, quality = "normal"}
  if put < count then
    count, revenue = put, 0
    for i = 0, count - 1 do revenue = revenue + bid_at(p, have + i) end
  end
  revenue = E.round2(revenue)
  a.balance = E.round2(a.balance - revenue)
  E.credit(force_index, revenue)
  d.bought = E.round2(d.bought + revenue)
  return count, revenue, why
end

return Depot
