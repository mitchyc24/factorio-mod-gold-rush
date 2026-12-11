-- A market is somewhere to trade: a town, or a company's freight depot. Trains and windows deal
-- with both through this one interface. A town's key is its id; a depot's is "depot-<number>".
local C = require("scripts.config")
local E = require("scripts.economy")
local Depot = require("scripts.depots")
local M = {}

function M.depot_key(d) return "depot-" .. d.entity.unit_number end

function M.is_depot(key) return type(key) == "string" and key:find("^depot%-%d+$") ~= nil end

function M.depot(key)
  local n = type(key) == "string" and key:match("^depot%-(%d+)$")
  return n and Depot.get(tonumber(n)) or nil
end

function M.exists(key)
  if M.is_depot(key) then return M.depot(key) ~= nil end
  return storage.towns[key] ~= nil
end

-- The company that owns the market, or nil for a town.
function M.owner(key)
  local d = M.depot(key)
  return d and Depot.owner(d) or nil
end

function M.position(key)
  local d = M.depot(key)
  if d then return d.entity.position, d.entity.surface_index end
  local town = storage.towns[key]
  if town then return town.position, town.surface_index end
end

-- The name trains are sent to.
function M.station_name(key)
  local d = M.depot(key)
  if d then return Depot.station_name(d) end
  local def = C.TOWN_BY_ID[key]
  return def and def.name or nil
end

-- The goods traded there, in display order.
function M.goods(key)
  local d = M.depot(key)
  if d then return Depot.goods(d) end
  local def, list = C.TOWN_BY_ID[key], {}
  if not def then return list end
  if def.bank then list[#list + 1] = C.GOLD_BAR end
  for _, item in ipairs(C.GOODS_ORDER) do
    if def.goods[item] then list[#list + 1] = item end
  end
  return list
end

-- Units in stock, or nil where that doesn't apply (a bank's gold).
function M.stock(key, item)
  local d = M.depot(key)
  if d then return Depot.stock(d, item) end
  if E.is_bank_good(key, item) then return nil end
  local g = storage.towns[key].goods[item]
  return g and g.stock or nil
end

-- What one unit costs there now, or nil if it isn't sold.
function M.ask(key, item)
  local d = M.depot(key)
  if d then return Depot.ask(d, item) end
  return E.ask(key, item)
end

-- What one unit fetches there now, or nil if it isn't bought.
function M.bid(key, item)
  local d = M.depot(key)
  if d then return Depot.bid(d, item) end
  return E.bid(key, item)
end

function M.buy(force_index, key, item, n, max_price)
  if M.is_depot(key) then
    local d = M.depot(key)
    if not d then return 0, 0, "gone" end
    return Depot.buy(force_index, d, item, n, max_price)
  end
  return E.buy(force_index, key, item, n, max_price)
end

function M.sell(force_index, key, item, n, min_price)
  if M.is_depot(key) then
    local d = M.depot(key)
    if not d then return 0, 0, "gone" end
    return Depot.sell(force_index, d, item, n, min_price)
  end
  return E.sell(force_index, key, item, n, min_price)
end

-- The market a train stop belongs to: a town's platform, or a depot's station.
function M.of_stop(stop)
  local town_id = storage.stop_town[stop.unit_number]
  if town_id then return town_id end
  if stop.force.name == "neutral" then return nil end
  local d = Depot.of_stop(stop)
  return d and M.depot_key(d) or nil
end

return M
