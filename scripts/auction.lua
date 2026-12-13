-- Land auctions. A parcel the land office has for sale goes to the highest bidder when two or
-- more companies have a player in the game. Whoever wants it opens the bidding at the parcel's
-- price or more; the others have C.AUCTION.time to beat that. Every bid is announced to
-- everyone. A bid must beat the standing one by
-- C.AUCTION.raise of it, and one placed with less than C.AUCTION.extend left puts that much back
-- on the clock, so the last word is never a matter of timing. A bid's money is held from the
-- moment it is made: it comes back when the bid is beaten, and is the price when the bid wins.
-- With only one company in the game there is nobody to bid against, and the deed is sold at
-- once at its price (Land.buy_parcel).
--
-- Deeds that companies sell each other are not auctioned: the seller names the price.
local C = require("scripts.config")
local E = require("scripts.economy")
local Land = require("scripts.land")
local A = {}

function A.init()
  storage.auctions = storage.auctions or {}   -- parcel id -> {parcel, bidder, bid, ends, bids}
end

-- How many companies have a player in the game.
function A.active()
  if storage.active_companies then return storage.active_companies end   -- set by the tests, which have no players
  local seen, n = {}, 0
  for _, player in pairs(game.connected_players) do
    local fi = storage.player_company and storage.player_company[player.index]
    if fi and not seen[fi] then
      seen[fi] = true
      n = n + 1
    end
  end
  return n
end

-- Is land auctioned just now, or sold at its price?
function A.bidding() return A.active() >= C.AUCTION.active end

function A.get(parcel_id) return storage.auctions[parcel_id] end

-- The least that may be bid for a parcel: its price to open, or enough over the standing bid.
function A.next_bid(parcel_id)
  local au = storage.auctions[parcel_id]
  if not au then return C.PARCEL_BY_ID[parcel_id].price end
  return math.ceil(au.bid * (1 + C.AUCTION.raise) * 100 - 1e-6) / 100
end

-- What a company has standing in bids. It is still the company's money, and counts in its net worth.
function A.held(force_index) return E.account(force_index).held or 0 end

local function hold(force_index, amount)
  local a = E.account(force_index)
  a.balance = E.round2(a.balance - amount)
  a.held = E.round2((a.held or 0) + amount)
end

-- A bid that has been beaten, or has won: the money is no longer held. Given back, it comes in
-- as any money does, paying first whatever the company has come to owe the others while its
-- money was held (E.credit): tolls that could not be paid from an empty balance, say. So a
-- company is left where it would have been had it never bid, and nothing is gained by putting
-- cash out of a creditor's reach in a bid that is sure to be beaten.
local function release(force_index, amount, back)
  local a = E.account(force_index)
  a.held = math.max(0, E.round2((a.held or 0) - amount))
  if back then E.credit(force_index, amount) end
end

-- Bid for a parcel the land office has for sale, or buy it outright where there is no bidding.
-- amount: what to bid; nil for the least that will do. expected: the least bid the bidder was
-- shown; if that has gone up since, nothing is bid.
-- Returns "bought", "opened" or "raised" and the auction (nil when bought); or false and why.
function A.bid(force_index, parcel_id, amount, expected)
  local p, def = storage.parcels[parcel_id], C.PARCEL_BY_ID[parcel_id]
  if not (p and def) or p.open then return false, "no-parcel" end
  if p.owner then return false, "sold" end
  local au = storage.auctions[parcel_id]
  -- Auctions are closed once a second (A.settle): one whose time is up but which has not been
  -- closed yet takes no more bids, or a late bid would put time back on a clock that had run out.
  if au and game.tick >= au.ends then return false, "bid-closed" end
  local least = A.next_bid(parcel_id)
  if expected and math.abs(least - expected) > 0.005 then return false, "price-changed" end
  if not au and not A.bidding() then
    local ok, why = Land.buy_parcel(force_index, parcel_id, expected, 0)
    if not ok then return false, why end
    return "bought"
  end
  if au and au.bidder == force_index then return false, "bid-yours" end
  -- The bidding opens at the parcel's price or more; after that a bid is the least that will
  -- do, or more.
  amount = E.round2(amount or least)
  if amount ~= amount or amount < least - 0.005 or amount > C.DEED.max_asking then return false, "bid-low" end
  if E.balance(force_index) < amount then return false, "no-money" end
  local tick = game.tick
  if au then
    release(au.bidder, au.bid, true)
    local beaten = au.bidder
    hold(force_index, amount)
    au.bidder, au.bid, au.bids = force_index, amount, au.bids + 1
    if au.ends - tick < C.AUCTION.extend then au.ends = tick + C.AUCTION.extend end
    return "raised", au, beaten
  end
  hold(force_index, amount)
  au = {parcel = parcel_id, bidder = force_index, bid = amount, ends = tick + C.AUCTION.time, bids = 1}
  storage.auctions[parcel_id] = au
  return "opened", au
end

-- Close the auctions whose time is up: the parcel is the last bidder's, for what was bid.
-- Returns {parcel, bidder, bid} for each. Asked once a second, and only while something is
-- being bid for.
function A.settle(now)
  local done = {}
  for parcel_id, au in pairs(storage.auctions) do
    if (now or game.tick) >= au.ends then done[#done + 1] = au end
  end
  table.sort(done, function(x, y) return x.parcel < y.parcel end)
  for _, au in ipairs(done) do
    storage.auctions[au.parcel] = nil
    release(au.bidder, au.bid, false)
    Land.grant(au.bidder, au.parcel, au.bid)
  end
  return done
end

return A
