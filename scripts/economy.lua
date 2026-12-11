-- Money, town stocks and prices. Nothing here is random: a price is a pure function of stock,
-- and stock changes only through trades and each town's fixed rates.
local C = require("scripts.config")
local E = {}

local function round2(x) return math.floor(x * 100 + 0.5) / 100 end
E.round2 = round2

local strike_rings   -- defined with the accounts, below

function E.init()
  storage.accounts = storage.accounts or {}
  -- A save from before debts were kept free of rings.
  for fi, a in pairs(storage.accounts) do
    local creditors = {}
    for creditor in pairs(a.debts or {}) do creditors[#creditors + 1] = creditor end
    for _, creditor in ipairs(creditors) do strike_rings(fi, creditor) end
  end
  storage.towns = storage.towns or {}
  for _, def in ipairs(C.TOWNS) do
    local town = storage.towns[def.id]
    if not town then
      town = {id = def.id, treasury = def.treasury, goods = {}}
      storage.towns[def.id] = town
    end
    town.level = town.level or 1
    town.progress = town.progress or 0
    town.suppliers = town.suppliers or {}   -- force index -> value of what it has supplied since the town last grew
    for item, g in pairs(def.goods) do
      if not town.goods[item] then
        -- Start at rest: makers full, users empty.
        town.goods[item] = {stock = (g.rate > 0) and g.target * C.STOCK_CAP or 0}
      end
    end
  end
end

-- Accounts ------------------------------------------------------------------------------------
-- Accounts are per force, so the same code serves a shared team or one force per player.

function E.account(force_index)
  local a = storage.accounts[force_index]
  if not a then
    a = {balance = 0, orders = {}}
    storage.accounts[force_index] = a
  end
  a.debts = a.debts or {}                 -- creditor force index -> dollars owed
  a.toll_rate = a.toll_rate or C.TOLL.default
  a.tolls_paid = a.tolls_paid or 0
  a.tolls_earned = a.tolls_earned or 0
  a.deeds = a.deeds or 0                  -- what this company has paid for land
  a.loan = a.loan or 0                    -- owed to the bank
  a.interest_paid = a.interest_paid or 0
  a.tax_paid = a.tax_paid or 0
  a.dues_paid = a.dues_paid or 0
  a.supplied = a.supplied or 0            -- value of goods delivered to towns that use them
  a.bonus_earned = a.bonus_earned or 0    -- growth purses won
  a.water_paid = a.water_paid or 0        -- paid for water at other companies' towers
  a.water_earned = a.water_earned or 0    -- taken for water at this company's towers
  return a
end

function E.balance(force_index) return E.account(force_index).balance end

-- Debts never run in a ring. If A owes B, B owes C and C owes A, the smallest of the three is
-- struck off each of them: nobody is better or worse off, and money paid in can't be passed
-- round the ring a cent at a time. Two companies owing each other is the shortest ring.
local function way_back(from, to, seen)
  seen[from] = true
  for creditor in pairs(E.account(from).debts) do
    if creditor == to then return {{from, creditor}} end
    if not seen[creditor] then
      local path = way_back(creditor, to, seen)
      if path then
        path[#path + 1] = {from, creditor}
        return path
      end
    end
  end
end

function strike_rings(debtor, creditor)
  if debtor == creditor then return end
  local debts = E.account(debtor).debts
  while debts[creditor] do
    local ring = way_back(creditor, debtor, {})
    if not ring then return end
    ring[#ring + 1] = {debtor, creditor}
    local least = math.huge
    for _, link in ipairs(ring) do least = math.min(least, E.account(link[1]).debts[link[2]]) end
    for _, link in ipairs(ring) do
      local d = E.account(link[1]).debts
      local left = round2(d[link[2]] - least)
      d[link[2]] = (left > 0) and left or nil
    end
  end
end

-- Money coming in pays off debts first. What a creditor receives pays off its own debts in
-- turn, worked through a queue. With no rings of debt, that always ends.
function E.credit(force_index, amount)
  local queue, i = {{force_index, amount}}, 1
  while i <= #queue do
    local fi, left = queue[i][1], queue[i][2]
    i = i + 1
    local a = E.account(fi)
    for creditor, owed in pairs(a.debts) do
      if left <= 0 then break end
      local pay = math.min(left, owed)
      left = round2(left - pay)
      owed = round2(owed - pay)
      a.debts[creditor] = (owed > 0) and owed or nil
      queue[#queue + 1] = {creditor, pay}
    end
    a.balance = round2(a.balance + left)
  end
  return E.account(force_index).balance
end

-- Plain adjustment (may be negative), used by tests and other mods.
function E.add_balance(force_index, amount)
  if amount > 0 then return E.credit(force_index, amount) end
  local a = E.account(force_index)
  a.balance = round2(a.balance + amount)
  return a.balance
end

-- One company pays another. Whatever it can't pay becomes a debt, so no money is ever created.
function E.pay(from, to, amount)
  if from == to or amount <= 0 then return 0 end
  local a = E.account(from)
  -- Book it as owed, set it against anything owed the other way, and pay what is left from the
  -- balance. Done in that order, a company never ends up with cash in hand and a new debt.
  a.debts[to] = round2((a.debts[to] or 0) + amount)
  strike_rings(from, to)
  local owed = a.debts[to] or 0
  local paid = math.min(math.max(a.balance, 0), owed)
  if paid > 0 then
    a.balance = round2(a.balance - paid)
    owed = round2(owed - paid)
    a.debts[to] = (owed > 0) and owed or nil
    E.credit(to, paid)
  end
  return paid
end

function E.total_debt(force_index)
  local sum = 0
  for _, owed in pairs(E.account(force_index).debts) do sum = sum + owed end
  return round2(sum)
end

-- The bank ---------------------------------------------------------------------------------
-- The bank lends against land and property. Interest falls due every period and is taken from
-- the balance. Interest that can't be met is added to the loan, and the bank lends nothing more
-- until a period's interest has been paid in full again. There is no ceiling on what a company
-- can end up owing.

function E.loan_limit(force_index)
  local nw = storage.networth and storage.networth[force_index]
  local collateral = nw and (nw.land + nw.property) or 0
  return round2(C.LOAN.base_limit + C.LOAN.collateral * collateral)
end

function E.can_borrow(force_index)
  local a = E.account(force_index)
  if a.arrears then return 0 end
  return math.max(0, round2(E.loan_limit(force_index) - a.loan))
end

function E.borrow(force_index, amount)
  local a = E.account(force_index)
  amount = round2(amount)
  if amount <= 0 then return false, "bad-amount" end
  if a.arrears then return false, "arrears" end
  if amount > E.can_borrow(force_index) then return false, "over-limit" end
  a.loan = round2(a.loan + amount)
  E.credit(force_index, amount)
  return true
end

-- Pay back up to this much. Returns what was actually repaid.
function E.repay(force_index, amount)
  local a = E.account(force_index)
  amount = round2(math.min(amount, a.loan, math.max(a.balance, 0)))
  if amount <= 0 then return 0 end
  a.balance = round2(a.balance - amount)
  a.loan = round2(a.loan - amount)
  if a.loan == 0 then a.arrears = nil end
  return amount
end

-- Something owed to the bank or the land office. What the balance can't cover goes on the loan.
function E.charge_bank(force_index, amount)
  local a = E.account(force_index)
  local paid = math.min(math.max(a.balance, 0), amount)
  a.balance = round2(a.balance - paid)
  local short = round2(amount - paid)
  if short > 0 then
    a.loan = round2(a.loan + short)
    a.arrears = true
  end
  return paid, short
end

-- Collect a period's interest from every borrower. Returns {force_index, due, short} for each.
function E.collect_interest()
  local out = {}
  for fi, a in pairs(storage.accounts) do
    if (a.loan or 0) > 0 then
      local due = round2(a.loan * C.LOAN.rate)
      if due > 0 then
        local paid, short = E.charge_bank(fi, due)
        a.interest_paid = round2((a.interest_paid or 0) + paid)
        if short == 0 then a.arrears = nil end
        out[#out + 1] = {force_index = fi, due = due, short = short}
      end
    end
  end
  return out
end

-- Prices ------------------------------------------------------------------------------------

function E.is_bank_good(town_id, item)
  return item == C.GOLD_BAR and C.TOWN_BY_ID[town_id].bank == true
end

function E.trades(town_id, item)
  return E.is_bank_good(town_id, item) or C.TOWN_BY_ID[town_id].goods[item] ~= nil
end

-- Each level a town has grown multiplies its rates, targets, income and treasury cap.
function E.scale(town_id)
  return 1 + C.GROWTH.per_level * (storage.towns[town_id].level - 1)
end

-- How many people live in a town (C.POPULATION): for show only, never used in trade or growth.
function E.population(town_id)
  local P, def, town = C.POPULATION, C.TOWN_BY_ID[town_id], storage.towns[town_id]
  local times = P.levels[town.level] or P.levels[#P.levels]
  return math.floor(P.base * (def.size or 1) * times / P.round + 0.5) * P.round
end

-- A company's share of what has been delivered to a town since it last grew, 0 to 1. The purse a
-- town pays when it grows is shared out by these.
function E.supply_share(town_id, force_index)
  local total, mine = 0, 0
  for fi, v in pairs(storage.towns[town_id].suppliers) do
    total = total + v
    if fi == force_index then mine = v end
  end
  return total > 0 and mine / total or 0
end

-- What a town pays out when it next grows, or nil at the top level.
function E.next_purse(town_id)
  local town = storage.towns[town_id]
  local purse = C.GROWTH.purse[town.level + 1]
  return purse and purse * (C.TOWN_BY_ID[town_id].size or 1) or nil
end

local function mid_at(target, base, stock)
  local floor_stock = target * 0.05
  if stock < floor_stock then stock = floor_stock end
  local m = base * (target / stock) ^ C.ELASTICITY
  local lo, hi = base * C.PRICE_FLOOR, base * C.PRICE_CEILING
  if m < lo then m = lo elseif m > hi then m = hi end
  return m
end

local function mid(town_id, item, more)
  local dg = C.TOWN_BY_ID[town_id].goods[item]
  if not dg then return nil end
  return mid_at(dg.target * E.scale(town_id), C.GOODS[item], storage.towns[town_id].goods[item].stock + (more or 0))
end

-- What the town charges for one unit right now.
function E.ask(town_id, item)
  if E.is_bank_good(town_id, item) then return C.GOLD_PEG end
  local m = mid(town_id, item)
  return m and round2(m * (1 + C.SPREAD / 2))
end

-- What the town pays for one unit right now. The unit is priced as if it were already on the
-- shelf: otherwise, where a town holds only a few of something, it would pay more for one than
-- it had just charged for it, and buying and selling the same engine would mint money.
function E.bid(town_id, item)
  if E.is_bank_good(town_id, item) then return C.GOLD_PEG end
  local m = mid(town_id, item, 1)
  return m and round2(m * (1 - C.SPREAD / 2))
end

-- Trading -----------------------------------------------------------------------------------

-- Buy up to n units from the town, one at a time so each unit moves the price.
-- Returns units bought, total cost and, if it stopped short, why.
function E.buy(force_index, town_id, item, n, max_price)
  local a, town = E.account(force_index), storage.towns[town_id]
  local bank = E.is_bank_good(town_id, item)
  local g = town.goods[item]
  if not bank and not g then return 0, 0, "no-stock" end
  local bought, cost, why = 0, 0, nil
  while bought < n do
    local p = E.ask(town_id, item)
    if max_price and p > max_price then why = "price" break end
    if not bank and g.stock < 1 then why = "no-stock" break end
    if a.balance < p then why = "no-money" break end
    a.balance = round2(a.balance - p)
    if not bank then
      g.stock = g.stock - 1
      town.treasury = round2(town.treasury + p)
    end
    bought = bought + 1
    cost = cost + p
  end
  -- Buying back what a town uses undoes the credit for supplying it.
  if bought > 0 and not bank and C.TOWN_BY_ID[town_id].goods[item].rate < 0 and town.suppliers[force_index] then
    local left = round2(town.suppliers[force_index] - cost)
    town.suppliers[force_index] = (left > 0) and left or nil
  end
  return bought, round2(cost), why
end

-- Sell up to n units to the town. Returns units sold, total revenue and, if it stopped short, why.
function E.sell(force_index, town_id, item, n, min_price)
  local town = storage.towns[town_id]
  local bank = E.is_bank_good(town_id, item)
  local g = town.goods[item]
  if not bank and not g then return 0, 0, "no-treasury" end
  local sold, revenue, why = 0, 0, nil
  while sold < n do
    local p = E.bid(town_id, item)
    if min_price and p < min_price then why = "price" break end
    if not bank and town.treasury < p then why = "no-treasury" break end
    E.credit(force_index, p)
    if not bank then
      g.stock = g.stock + 1
      town.treasury = round2(town.treasury - p)
    end
    sold = sold + 1
    revenue = revenue + p
  end
  -- Keeping a town in what it uses is what makes it grow: remember who did it.
  if sold > 0 and not bank and C.TOWN_BY_ID[town_id].goods[item].rate < 0 then
    local a = E.account(force_index)
    a.supplied = round2(a.supplied + revenue)
    town.suppliers[force_index] = round2((town.suppliers[force_index] or 0) + revenue)
  end
  return sold, round2(revenue), why
end

-- The company that has supplied a town most since it last grew, and its share.
function E.chief_supplier(town_id)
  local best, most, total = nil, 0, 0
  for fi, v in pairs(storage.towns[town_id].suppliers) do
    total = total + v
    if v > most or (v == most and best and fi < best) then best, most = fi, v end
  end
  if not best then return nil end
  return best, most / total
end

-- The goods a town is short of: it won't grow until these are stocked.
function E.shortages(town_id)
  local def, town, scale, out = C.TOWN_BY_ID[town_id], storage.towns[town_id], E.scale(town_id), {}
  for _, item in ipairs(C.GOODS_ORDER) do
    local dg = def.goods[item]
    if dg and dg.rate < 0 and town.goods[item].stock < dg.target * scale * C.GROWTH.supplied then out[#out + 1] = item end
  end
  return out
end

-- When a town grows it pays a purse, shared among the companies that supplied it in proportion
-- to what each delivered. Returns the purse and each company's share of it.
local function pay_purse(def, town)
  local purse = (C.GROWTH.purse[town.level] or 0) * (def.size or 1)
  local total, shares = 0, {}
  for _, v in pairs(town.suppliers) do total = total + v end
  if purse > 0 and total > 0 then
    for fi, v in pairs(town.suppliers) do
      local amount = round2(purse * v / total)
      if amount > 0 then
        E.credit(fi, amount)
        local a = E.account(fi)
        a.bonus_earned = round2(a.bonus_earned + amount)
        shares[#shares + 1] = {force_index = fi, amount = amount, share = v / total}
      end
    end
    table.sort(shares, function(x, y)
      if x.amount ~= y.amount then return x.amount > y.amount end
      return x.force_index < y.force_index
    end)
  end
  town.suppliers = {}
  return purse, shares
end

-- Standing orders: orders[market][item] = {sell, sell_min, buy, buy_max, buy_qty, skip}. A market
-- is a town's id or a depot's key. orders[E.EVERYWHERE] are the company's orders for every
-- market: one of them is followed wherever the market has no order of its own for that good
-- (neither sell nor buy), unless the market's order says to skip the good there.
E.EVERYWHERE = "everywhere"

function E.order(force_index, town_id, item)
  local a = E.account(force_index)
  a.orders[town_id] = a.orders[town_id] or {}
  local o = a.orders[town_id][item]
  if not o then
    -- sell_min and buy_max are nil when there is no price limit.
    o = {sell = false, buy = false, buy_qty = 0}
    a.orders[town_id][item] = o
  end
  return o
end

-- The order a company's trains follow for one good at a market, and whether it is the one for
-- everywhere. nil if there is none.
function E.order_at(force_index, key, item)
  local orders = E.account(force_index).orders
  local own = orders[key] and orders[key][item]
  if own and (own.sell or own.buy) then return own, false end
  if own and own.skip then return nil end
  local all = orders[E.EVERYWHERE] and orders[E.EVERYWHERE][item]
  if all and (all.sell or all.buy) then return all, true end
  return nil
end

-- Every order a company's trains follow at a market, as {item, order}: the market's own first.
function E.orders_at(force_index, key)
  local orders = E.account(force_index).orders
  local list, seen = {}, {}
  for _, from in ipairs({key, E.EVERYWHERE}) do
    for item in pairs(orders[from] or {}) do
      if not seen[item] then
        seen[item] = true
        local o = E.order_at(force_index, key, item)
        if o then list[#list + 1] = {item = item, order = o} end
      end
    end
  end
  return list
end

-- Station dues -------------------------------------------------------------------------------
-- A train pays the town for every second it spends inside the station loop. Fractions of a cent
-- are carried forward. What the company can't pay goes on its bank loan.

function E.charge_dues(force_index, town_id, seconds)
  storage.dues_carry = storage.dues_carry or {}
  local key = force_index .. ":" .. town_id
  local due = (storage.dues_carry[key] or 0) + seconds * C.TOWN_BY_ID[town_id].dues
  local cents = math.floor(due * 100) / 100
  storage.dues_carry[key] = due - cents
  if cents > 0 then
    local paid = E.charge_bank(force_index, cents)
    local town = storage.towns[town_id]
    town.treasury = round2(town.treasury + paid)
    local a = E.account(force_index)
    a.dues_paid = round2(a.dues_paid + cents)
  end
  return cents
end

-- Tolls ------------------------------------------------------------------------------------

-- The rate a company charges per tile. A raise only takes effect after a notice period.
function E.toll_rate(force_index)
  local a = E.account(force_index)
  local p = a.toll_pending
  if p and game.tick >= p.tick then
    a.toll_rate = p.rate
    a.toll_pending = nil
  end
  return a.toll_rate
end

function E.set_toll_rate(force_index, rate)
  local a = E.account(force_index)
  rate = math.max(0, math.min(C.TOLL.cap, rate))
  if rate <= E.toll_rate(force_index) then
    a.toll_rate = rate
    a.toll_pending = nil
  else
    a.toll_pending = {rate = rate, tick = game.tick + C.TOLL.notice}
  end
end

-- Charge for tiles travelled on someone else's track. Fractions of a cent are carried forward.
function E.charge_toll(payer, owner, tiles)
  storage.toll_carry = storage.toll_carry or {}
  local key = payer .. ":" .. owner
  local due = (storage.toll_carry[key] or 0) + tiles * E.toll_rate(owner)
  local cents = math.floor(due * 100) / 100
  storage.toll_carry[key] = due - cents
  if cents > 0 then
    E.pay(payer, owner, cents)
    local a, b = E.account(payer), E.account(owner)
    a.tolls_paid = round2(a.tolls_paid + cents)
    b.tolls_earned = round2(b.tolls_earned + cents)
  end
  return cents
end

-- Water taken at another company's tower, at the fee its owner has set. Paid like a toll:
-- what can't be paid becomes a debt.
function E.charge_water(payer, owner, amount)
  amount = round2(amount)
  if amount <= 0 or payer == owner then return 0 end
  E.pay(payer, owner, amount)
  local a, b = E.account(payer), E.account(owner)
  a.water_paid = round2(a.water_paid + amount)
  b.water_earned = round2(b.water_earned + amount)
  return amount
end

-- Town life ---------------------------------------------------------------------------------

local function town_supplied(def, town, scale)
  local uses_anything = false
  for item, dg in pairs(def.goods) do
    if dg.rate < 0 then
      uses_anything = true
      if town.goods[item].stock < dg.target * scale * C.GROWTH.supplied then return false end
    end
  end
  return uses_anything
end

-- Towns make and use goods, collect income, and grow while they are kept supplied.
-- Returns the towns that grew, as {id, level, purse, shares}.
function E.update()
  local step = C.ECONOMY_INTERVAL / 3600   -- minutes
  local grew = {}
  for _, def in ipairs(C.TOWNS) do
    local town = storage.towns[def.id]
    local scale = E.scale(def.id)
    for item, dg in pairs(def.goods) do
      local g = town.goods[item]
      local s = g.stock + dg.rate * scale * step
      local cap = dg.target * scale * C.STOCK_CAP
      if dg.rate > 0 then
        -- Production never pushes stock past the cap, but stock sold in above it stays.
        if g.stock < cap then g.stock = math.min(s, cap) end
      else
        g.stock = math.max(s, 0)
      end
    end
    local cap = def.treasury_cap * scale
    if town.treasury < cap then
      town.treasury = round2(math.min(town.treasury + def.income * scale * step, cap))
    end
    local need = C.GROWTH.minutes[town.level]
    if need then
      if town_supplied(def, town, scale) then
        town.progress = town.progress + step
        if town.progress >= need then
          town.level = town.level + 1
          town.progress = 0
          local purse, shares = pay_purse(def, town)
          grew[#grew + 1] = {id = def.id, level = town.level, purse = purse, shares = shares}
        end
      else
        town.progress = math.max(0, town.progress - step * 0.5)
      end
    end
  end
  return grew
end

return E
