-- Who may build what, where; and the land office.
local C = require("scripts.config")
local E = require("scripts.economy")
local W = require("scripts.world")
local F = require("scripts.companies")
local T = require("scripts.trains")
local P = require("scripts.prospect")
local Land = {}

local function inside(centre, half, pos)
  return pos.x >= centre.x - half and pos.x < centre.x + half and pos.y >= centre.y - half and pos.y < centre.y + half
end

-- Returns the kind of land at a position and, for deeded land, the owning force index.
function Land.zone(position)
  for _, claim in ipairs(storage.claims) do
    if inside(claim.centre, claim.half, position) then return "claim", claim.force_index end
  end
  for _, def in ipairs(C.PARCELS) do
    local p = storage.parcels[def.id]
    if p and not p.open and inside(p.centre, p.half, position) then return "parcel", p.owner end
  end
  if W.in_town(position) then return "town" end
  return "range"
end

-- The parcel a position lies on, if it is still deeded land: its record and its definition.
function Land.parcel_at(position)
  for _, def in ipairs(C.PARCELS) do
    local p = storage.parcels[def.id]
    if p and not p.open and inside(p.centre, p.half, position) then return p, def end
  end
end

-- The claim or parcel a position lies on, as an area, and the company that holds it.
function Land.holding_at(position)
  for _, claim in ipairs(storage.claims) do
    if inside(claim.centre, claim.half, position) then
      local c, h = claim.centre, claim.half
      return {{c.x - h, c.y - h}, {c.x + h, c.y + h}}, claim.force_index
    end
  end
  local p = Land.parcel_at(position)
  if p then
    local c, h = p.centre, p.half
    return {{c.x - h, c.y - h}, {c.x + h, c.y + h}}, p.owner
  end
end

-- Trees on a claim or a parcel belong to whoever holds it, and to nobody while a parcel is for
-- sale. True if this company may not fell a tree here.
function Land.timber_kept_from(force_index, position)
  local area, owner = Land.holding_at(position)
  return area ~= nil and owner ~= force_index
end

-- What lies on a company's land, and what rides on its conveyors, is the company's. The game
-- lets anybody pick things up off the ground or off a belt, whoever built it, and does not say
-- where a thing that was picked up had lain. So goods are kept from a company that stands on
-- another's claim or parcel, or within reach of another's conveyor from outside its own land
-- (a conveyor can only be on its owner's land, and a person picks up from a tile away).
local REACH = 2
function Land.goods_kept_from(force_index, surface, position)
  local _, holder = Land.holding_at(position)
  if holder then return holder ~= force_index end
  for _, belt in pairs(surface.find_entities_filtered{type = "transport-belt", position = position, radius = REACH}) do
    local owner = belt.force.index
    if owner ~= force_index and F.is_company(owner) then return true end
  end
  return false
end

-- May this company build this thing here?
function Land.allowed(force_index, position, name, type)
  local zone, owner = Land.zone(position)
  -- A buggy is set down wherever its driver gets down: it can be driven anywhere in any case.
  if name == C.BUGGY.name then return true, zone end
  if zone == "claim" or zone == "parcel" then return owner == force_index, zone end
  if zone == "town" then return false, zone end
  return C.RANGE_TYPES[type] == true or C.RANGE_NAMES[name] == true, zone
end

-- Engines and cars are set down on your own track, and never coupled to someone else's train:
-- a car left on a rival's line would block it, and a train is charged tolls and trades in the
-- name of whoever owns its front.
local function stock_allowed(entity)
  local train = entity.train
  for _, c in pairs(train.carriages) do
    if c.force ~= entity.force then return false, "coupled" end
  end
  if #train.carriages == 1 then
    for _, rail_end in pairs({train.front_end, train.back_end}) do
      local rail = rail_end and rail_end.rail
      if rail and rail.valid and rail.force ~= entity.force then return false, "their-track" end
    end
  end
  return true
end

-- Signals and stations go on your own track. One company's signal on another's line could stop
-- its trains dead, and a station there would park trains on it.
local function fittings_allowed(entity, type)
  local rails
  if type == "train-stop" then
    rails = {entity.connected_rail}
  else
    rails = entity.get_connected_rails()
  end
  for _, rail in pairs(rails) do
    if rail.valid and rail.force ~= entity.force then return false, "their-track" end
  end
  return true
end
local FITTINGS = {["rail-signal"] = true, ["rail-chain-signal"] = true, ["train-stop"] = true}

-- Undo a build that breaks the rules. Returns true if the entity was allowed to stay.
function Land.check_built(entity, player)
  if not (entity and entity.valid) then return true end
  if not F.is_company(entity.force.index) then return true end
  local ghost = entity.type == "entity-ghost"
  local name = ghost and entity.ghost_name or entity.name
  local type = ghost and entity.ghost_type or entity.type
  local ok, zone = Land.allowed(entity.force.index, entity.position, name, type)
  if ok and not ghost and entity.train then ok, zone = stock_allowed(entity) end
  if ok and not ghost and FITTINGS[type] then ok, zone = fittings_allowed(entity, type) end
  if ok then return true end
  if player then
    player.create_local_flying_text{text = {"gold-rush.cant-build-" .. zone}, position = entity.position}
  end
  if not (player and not ghost and player.mine_entity(entity, true)) then
    if entity.valid then entity.destroy() end
  end
  return false
end

-- A signal or station left standing beside no track of its owner's is in the way of whoever
-- lays track there. It is taken down, and waits for its owner in the nearest town's yard.
local RAILS = {}
for _, type in ipairs(C.RAIL_TYPES) do RAILS[type] = true end

local function evict_fittings(rail)
  local out = {}
  for _, f in pairs(rail.surface.find_entities_filtered{type = {"rail-signal", "rail-chain-signal", "train-stop"}, position = rail.position, radius = 9}) do
    if f.force ~= rail.force and F.is_company(f.force.index) then
      local rails = (f.type == "train-stop") and {f.connected_rail} or f.get_connected_rails()
      local touches, own = false, false
      for _, r in pairs(rails) do
        if r == rail then touches = true end
        if r.force == f.force then own = true end
      end
      if touches and not own then
        -- The fitting itself goes back to its owner, in the yard of the nearest town, as a
        -- towed train does. Paying its price instead made money from nothing: towns sell
        -- signals and stations for well under their base price.
        local owner, town = f.force.index, W.nearest_town(f.position)
        local items = f.prototype.items_to_place_this
        local item = items and items[1]
        if item and town then
          T.yard_put(owner, town, {name = item.name, count = item.count or 1, quality = f.quality.name})
        end
        out[#out + 1] = {owner = owner, name = f.name, position = f.position, town = town}
        f.destroy{raise_destroy = true}
      end
    end
  end
  return out
end

-- Returns the fittings of other companies that had to be taken down, if any.
function Land.on_built(e)
  local player = e.player_index and game.get_player(e.player_index) or nil
  local entity = e.entity
  if Land.check_built(entity, player) and entity.valid and RAILS[entity.type] and F.is_company(entity.force.index) then
    return evict_fittings(entity)
  end
  return {}
end

local function parcel_area(p)
  return {{p.centre.x - p.half, p.centre.y - p.half}, {p.centre.x + p.half, p.centre.y + p.half}}
end

-- What a company has built on a parcel. Its people don't count, nor does its buggy: a player
-- standing on their own land to hand it back, or a buggy left there, is nothing built. (The
-- buggy is set down anywhere, Land.allowed, and stays its company's when the land is sold.)
local function buildings(p, force_index)
  local surf = game.surfaces[p.surface_index]
  local out = {}
  for _, e in pairs(surf.find_entities_filtered{area = parcel_area(p), force = game.forces[force_index]}) do
    if e.type ~= "character" and e.name ~= C.BUGGY.name then out[#out + 1] = e end
  end
  return out
end

-- Has the company anything standing on a parcel?
local function built_on(p, force_index)
  local surf = game.surfaces[p.surface_index]
  local area, force = parcel_area(p), game.forces[force_index]
  return surf.count_entities_filtered{area = area, force = force}
    > surf.count_entities_filtered{area = area, force = force, type = "character"}
      + surf.count_entities_filtered{area = area, force = force, name = C.BUGGY.name}
end

function Land.tax(def) return E.round2(def.price * C.DEED.tax_rate) end

-- What the land office was paid for a parcel: its price, or the bid that won it at auction.
-- A deed that passes between companies carries that figure with it, whatever they agreed between
-- themselves: it is what the deed counts for in net worth, and half of it is what the office
-- gives to have it back. (So no money can be made by passing a deed about at a silly price.)
function Land.paid(p, def) return p.paid or def.price end
function Land.sell_back_price(def, p)
  return E.round2(Land.paid(p or storage.parcels[def.id], def) * C.DEED.sell_back)
end

-- The deed is the company's: the land office has been paid `price` for it. If the company has
-- prospected the land already, its ore is found there and then (scripts/prospect.lua); if not,
-- there is nothing to dig until it has.
function Land.grant(force_index, parcel_id, price)
  local p = storage.parcels[parcel_id]
  local a = E.account(force_index)
  p.paid = E.round2(price)
  a.deeds = E.round2(a.deeds + p.paid)
  p.owner = force_index
  p.asking = nil
  W.mark_parcel(parcel_id, F.name(force_index))
  P.granted(parcel_id)
end

-- Buy a parcel: from the land office at its fixed price (the money leaves the economy), or from
-- another company at the price it is asking, buildings and all.
-- `expected` is the price the buyer was shown and `expected_owner` who was selling it (0 for
-- the land office). If either has changed since, nothing is sold.
-- (The land office sells at its price only while there is nobody to bid against. Otherwise its
-- land goes by auction, which is what the land office window asks for: scripts/auction.lua.)
function Land.buy_parcel(force_index, parcel_id, expected, expected_owner)
  local p, def = storage.parcels[parcel_id], C.PARCEL_BY_ID[parcel_id]
  if not p or p.open then return false, "no-parcel" end
  local a = E.account(force_index)
  if p.owner and (p.owner == force_index or not p.asking) then return false, "sold" end
  if not p.owner and storage.auctions and storage.auctions[parcel_id] then return false, "at-auction" end
  local price = p.owner and p.asking or def.price
  if expected and math.abs(price - expected) > 0.005 then return false, "price-changed" end
  if expected_owner and expected_owner ~= (p.owner or 0) then return false, "price-changed" end
  if p.owner then
    if a.balance < p.asking then return false, "no-money" end
    local seller = p.owner
    a.balance = E.round2(a.balance - p.asking)
    E.credit(seller, p.asking)
    local sa = E.account(seller)
    local worth = Land.paid(p, def)
    sa.deeds = math.max(0, E.round2(sa.deeds - worth))
    for _, e in pairs(buildings(p, seller)) do
      if e.valid and not e.train then
        e.force = game.forces[force_index]
        W.fix_stop_name(e)   -- a station that changes hands can't keep a name its old company still uses
      end
    end
    -- Track, stations and stores have changed hands: whatever was remembered about them is stale.
    storage.rail_epoch = (storage.rail_epoch or 0) + 1
    storage.store_epoch = (storage.store_epoch or 0) + 1
    Land.grant(force_index, parcel_id, worth)
  else
    if a.balance < def.price then return false, "no-money" end
    a.balance = E.round2(a.balance - def.price)
    Land.grant(force_index, parcel_id, def.price)
  end
  return true
end

-- Sell a deed back to the land office for half of what the office was paid for it. The tax on
-- it stops, and the parcel is for sale again. The land must be cleared first. This is the only
-- way a company's land leaves it against no buyer: a parcel that is worked out, empty or bare
-- stays its holder's, and stays taxed, for as long as the holder keeps it.
function Land.sell_parcel(force_index, parcel_id)
  local p, def = storage.parcels[parcel_id], C.PARCEL_BY_ID[parcel_id]
  if not p or p.open or p.owner ~= force_index then return false, "not-yours" end
  if built_on(p, force_index) then return false, "clear-first" end
  local a = E.account(force_index)
  a.deeds = math.max(0, E.round2(a.deeds - Land.paid(p, def)))
  E.credit(force_index, Land.sell_back_price(def, p))
  p.owner, p.asking, p.paid = nil, nil, nil
  W.mark_parcel(parcel_id, nil)
  return true
end

-- Offer a deed to the other companies at a price, or withdraw the offer (price nil or 0).
function Land.list_parcel(force_index, parcel_id, price)
  local p = storage.parcels[parcel_id]
  if not p or p.open or p.owner ~= force_index then return false, "not-yours" end
  if price and (price ~= price or price > C.DEED.max_asking) then return false, "bad-amount" end
  price = price and E.round2(price)
  p.asking = (price and price > 0) and price or nil
  return true
end

-- Charge every deed holder a period's tax. Returns force index -> {tax, short}.
function Land.collect_tax()
  local out = {}
  for _, def in ipairs(C.PARCELS) do
    local p = storage.parcels[def.id]
    if p and p.owner then
      local tax = Land.tax(def)
      local paid, short = E.charge_bank(p.owner, tax)
      local a = E.account(p.owner)
      a.tax_paid = E.round2(a.tax_paid + paid)
      local o = out[p.owner] or {tax = 0, short = 0}
      o.tax, o.short = E.round2(o.tax + tax), E.round2(o.short + short)
      out[p.owner] = o
    end
  end
  return out
end

return Land
