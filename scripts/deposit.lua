-- What is in the ground of a parcel: which ore lies on which tile, and how much of it.
--
-- Nothing here is kept in the save. A deposit is worked out from the parcel and the game's own
-- seed (storage.deposit_seed, taken from the map's when the game began), and comes out the same
-- every time it is asked for: that is what lets a parcel be prospected long before its ore is
-- put in the ground (scripts/prospect.lua, W.lay_deposit). The numbers are C.DEPOSIT.
local C = require("scripts.config")
local Dep = {}

-- A stream of numbers from 0 up to 1 that depends on nothing but its seed. (The game's own
-- math.random can't be used: what it gives depends on everything that has asked before.)
local function stream(seed)
  local s = seed % 2147483647
  if s <= 0 then s = s + 2147483646 end
  local function draw()
    s = (s * 48271) % 2147483647
    return (s - 1) / 2147483646
  end
  for _ = 1, 4 do draw() end   -- seeds close together start close together: run them apart
  return draw
end

local function id_number(id)
  local h = 7
  for i = 1, #id do h = (h * 31 + id:byte(i)) % 2147483647 end
  return h
end

-- Has a parcel of this kind ore under it? (Timber and bare ground have none.)
function Dep.mineral(def) return C.PARCEL_RESOURCE[def.kind] ~= nil end

-- How far a parcel's deposit reaches from the middle of the parcel.
function Dep.radius(def) return (def.ore and def.ore.radius) or C.PARCEL_SIZES[def.size].radius end

local made = {}   -- parcel id -> {seed, deposit}: worked out once in a session, never saved

-- The deposit under a parcel:
--   tiles: {x, y, ore, amount} for each tile, x and y counted from the middle of the parcel
--   ores: ore -> {tiles, amount}; tiles and amount: the whole deposit; richness
-- ore is a key of C.PARCEL_RESOURCE. nil for a parcel with no ore under it.
function Dep.layout(def)
  if not Dep.mineral(def) then return nil end
  local seed = storage.deposit_seed or 0
  local kept = made[def.id]
  if kept and kept.seed == seed then return kept.deposit end

  local D = C.DEPOSIT
  local draw = stream(id_number(def.id) + seed)
  local function between(range) return range[1] + (range[2] - range[1]) * draw() end
  local size, own = C.PARCEL_SIZES[def.size], def.ore or {}
  local radius = Dep.radius(def)
  local richness = between(D.richness)
  local golden = def.kind == "gold"
  local per_tile = {}
  for _, ore in ipairs(D.ores) do per_tile[ore] = own.amount or size.amount end
  per_tile.gold = (own.gold or size.gold) * (golden and 1 or D.trace_amount)

  -- How much of the deposit each ore is meant to be: the district's own ore leads, gold is a
  -- trace (or, in gold country, rather more), and the others share out the rest by lot.
  local share = {gold = between(golden and D.gold_lead or D.trace)}
  if not golden then share[def.kind] = between(D.lead) end
  local rest, lots, sum = 1, {}, 0
  for _, ore in ipairs(D.ores) do
    if share[ore] then
      rest = rest - share[ore]
    else
      lots[ore] = 0.5 + draw()
      sum = sum + lots[ore]
    end
  end
  for _, ore in ipairs(D.ores) do
    if lots[ore] then share[ore] = rest * lots[ore] / sum end
  end

  -- Each ore lies thickest towards its own side of the deposit.
  local side = {}
  for _, ore in ipairs(D.ores) do
    local angle = draw() * 2 * math.pi
    side[ore] = {x = math.cos(angle), y = math.sin(angle), pull = (ore == "gold") and D.pocket or D.grain}
  end
  local spots = {}
  for x = -radius, radius do
    for y = -radius, radius do
      if x * x + y * y <= radius * radius then spots[#spots + 1] = {x = x, y = y} end
    end
  end
  local function lean(ore, spot)
    local s = side[ore]
    return math.exp(s.pull * (spot.x * s.x + spot.y * s.y) / radius)
  end
  -- (An ore's lean is evened out over the whole deposit, so that leaning does not make it more
  -- or less of the whole than its share.)
  local even = {}
  for _, ore in ipairs(D.ores) do
    local total = 0
    for _, spot in ipairs(spots) do total = total + lean(ore, spot) end
    even[ore] = total / #spots
  end

  -- How many tiles each ore gets: its share of them, to the nearest tile, and never none.
  local quota, given, over = {}, 0, {}
  for _, ore in ipairs(D.ores) do
    local exact = share[ore] * #spots
    quota[ore] = math.max(1, math.floor(exact))
    given = given + quota[ore]
    over[#over + 1] = {ore = ore, part = exact - math.floor(exact)}
  end
  table.sort(over, function(a, b)
    if a.part ~= b.part then return a.part > b.part end
    return a.ore < b.ore
  end)
  local turn = 0
  while given < #spots do   -- the tiles left over go to the ores that were rounded down the most
    turn = turn % #over + 1
    quota[over[turn].ore] = quota[over[turn].ore] + 1
    given = given + 1
  end
  while given > #spots do   -- (a deposit too small for its shares: the biggest gives way)
    local most = D.ores[1]
    for _, ore in ipairs(D.ores) do
      if quota[ore] > quota[most] then most = ore end
    end
    quota[most] = quota[most] - 1
    given = given - 1
  end

  -- The tiles are dealt out in no order. Each goes to one of the ores that still has tiles
  -- to come, likeliest to the one that leans its way and has the most still to come.
  local order = {}
  for i = 1, #spots do order[i] = i end
  for i = #order, 2, -1 do
    local j = 1 + math.floor(draw() * i)
    order[i], order[j] = order[j], order[i]
  end
  local tiles, ores = {}, {}
  for _, ore in ipairs(D.ores) do ores[ore] = {tiles = 0, amount = 0} end
  for _, i in ipairs(order) do
    local spot = spots[i]
    local weights, total = {}, 0
    for _, ore in ipairs(D.ores) do
      weights[ore] = quota[ore] * lean(ore, spot) / even[ore]
      total = total + weights[ore]
    end
    local pick, chosen = draw() * total, nil
    for _, ore in ipairs(D.ores) do
      if quota[ore] > 0 then
        chosen = ore
        pick = pick - weights[ore]
        if pick <= 0 then break end
      end
    end
    quota[chosen] = quota[chosen] - 1
    tiles[i] = {x = spot.x, y = spot.y, ore = chosen, jitter = 1 - D.spread + 2 * D.spread * draw()}
  end

  local all = 0
  for _, t in ipairs(tiles) do
    t.amount = math.max(1, math.floor(per_tile[t.ore] * richness * t.jitter + 0.5))
    t.jitter = nil
    ores[t.ore].tiles = ores[t.ore].tiles + 1
    ores[t.ore].amount = ores[t.ore].amount + t.amount
    all = all + t.amount
  end
  local deposit = {tiles = tiles, ores = ores, count = #tiles, amount = all, richness = richness}
  made[def.id] = {seed = seed, deposit = deposit}
  return deposit
end

-- What a prospector reports: for each ore, in the order of C.DEPOSIT.ores, how many tiles
-- hold it, what share of the deposit's tiles that is, and how much ore they hold between them.
function Dep.assay(def)
  local deposit = Dep.layout(def)
  if not deposit then return nil end
  local out = {tiles = deposit.count, amount = deposit.amount, richness = deposit.richness, ores = {}}
  for _, ore in ipairs(C.DEPOSIT.ores) do
    local o = deposit.ores[ore]
    out.ores[#out.ores + 1] = {ore = ore, name = C.PARCEL_RESOURCE[ore], tiles = o.tiles, share = o.tiles / deposit.count, amount = o.amount}
  end
  return out
end

return Dep
