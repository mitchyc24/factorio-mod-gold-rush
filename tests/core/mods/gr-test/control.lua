local GC = require("__GoldRush__.scripts.config")   -- the mod's own figures, for the checks to go by
-- Headless checks for GoldRush. Lines are logged with a "GRT" prefix; a line starting FAIL is a failed check.
local GR = "GoldRush"
local function L(...) log("GRT " .. table.concat({...}, " ")) end
local function f(x) if x == nil then return "nil" end return string.format("%.2f", x) end
local function check(name, ok, detail) L(ok and "PASS" or "FAIL", name, detail or "") end
local function near(a, b, tol) return math.abs(a - b) <= (tol or 0.011) end
local function call(...) return remote.call(GR, ...) end
local state_names = {}
for k, v in pairs(defines.train_state) do state_names[v] = k end
local function odd(x) x = math.floor(x); return (x % 2 == 0) and x + 1 or x end
local function reset_balance(fi, amount) call("add_balance", fi, (amount or 0) - call("get_balance", fi)) end

-- World ---------------------------------------------------------------------------------------

-- A town's station, as the trains find it: every way in leads to the platform and the platform
-- to every way out, each of them is a block of its own apart from the loop, and the platform's
-- stop is on the trains' right. Returns what is wrong, if anything.
local function station_ways(id)
  local t = call("get_town", id)
  local right = call("station_hand") == "right"
  local fores, afts = 0, 0
  for i = 1, 4 do
    if t.ports.fore[i] then fores = fores + 1 end
    if t.ports.aft[i] then afts = afts + 1 end
  end
  local ends = call("station_ends", id)
  local platform = t.stop.connected_rail
  local both = {defines.rail_direction.front, defines.rail_direction.back}
  local ways_in, ways_out, apart = 0, 0, 0
  for _, rail in pairs(ends.ins) do
    local starts = {}
    for _, d in pairs(both) do starts[#starts + 1] = {rail = rail, direction = d} end
    if game.train_manager.request_train_path{starts = starts, goals = {{train_stop = t.stop}}, type = "any-goal-accessible"}.found_path then ways_in = ways_in + 1 end
    if not rail.is_rail_in_same_rail_block_as(platform) then apart = apart + 1 end
  end
  local starts = {}
  for _, d in pairs(both) do starts[#starts + 1] = {rail = platform, direction = d} end
  for _, rail in pairs(ends.outs) do
    local goals = {}
    for _, d in pairs(both) do goals[#goals + 1] = {rail = rail, direction = d} end
    if game.train_manager.request_train_path{starts = starts, goals = goals, type = "any-goal-accessible"}.found_path then ways_out = ways_out + 1 end
    if not rail.is_rail_in_same_rail_block_as(platform) then apart = apart + 1 end
  end
  -- no train can come in by a way out (but at Denver, where the companies' own loops lead from the ways out round to the ways in)
  local astray = 0
  for _, rail in pairs(id == "denver" and {} or ends.outs) do
    local starts = {}
    for _, d in pairs(both) do starts[#starts + 1] = {rail = rail, direction = d} end
    if game.train_manager.request_train_path{starts = starts, goals = {{train_stop = t.stop}}, type = "any-goal-accessible"}.found_path then astray = astray + 1 end
  end
  local n_in, n_out = table_size(ends.ins), table_size(ends.outs)
  local dx, dy = t.stop.position.x - t.position.x, t.stop.position.y - t.position.y
  local stop_ok = right and (dx == 2 and dy == 24 and t.stop.direction == defines.direction.east)
    or not right and (dx == -2 and dy == 20 and t.stop.direction == defines.direction.west)
  if n_in == 4 + (right and fores or afts) and n_out == 4 + (right and afts or fores) and ways_in == n_in and ways_out == n_out
    and apart == n_in + n_out and astray == 0 and stop_ok then return nil end
  return tostring(ways_in) .. " of " .. tostring(n_in) .. " ways in reach the platform, " .. tostring(ways_out) .. " of " .. tostring(n_out)
    .. " ways out are reached from it, " .. tostring(apart) .. " of them are blocks of their own, " .. tostring(astray) .. " ways out lead in; stop at "
    .. f(dx) .. "," .. f(dy)
end

local function world_checks()
  local surf = game.surfaces[1]
  if remote.interfaces.freeplay then
    local kit = remote.call("freeplay", "get_created_items")
    check("a newcomer is given a buggy and nothing else", kit["gr-buggy"] == 1 and table_size(kit) == 1)
    check("crash site disabled", remote.call("freeplay", "get_disable_crashsite") == true)
  end
  local ids = call("list_towns")
  -- every piece of town track, counted for the town it is nearest to
  local centres, count = {}, {}
  for _, id in ipairs(ids) do centres[id] = call("get_town", id).position; count[id] = {rails = 0, signals = 0} end
  for _, e in pairs(surf.find_entities_filtered{force = "neutral", type = {"straight-rail", "curved-rail-a", "curved-rail-b", "rail-signal"}}) do
    local best, bd
    for id, c in pairs(centres) do
      local d = (e.position.x - c.x) ^ 2 + (e.position.y - c.y) ^ 2
      if not bd or d < bd then best, bd = id, d end
    end
    local k = (e.type == "rail-signal") and "signals" or "rails"
    count[best][k] = count[best][k] + 1
  end
  check("28 towns", #ids == 28, tostring(#ids))
  local LANDMARK = {boomtown = "gr-grand-hotel", port = "gr-warehouse", rail = "gr-engine-house", camp = "gr-headframe",
    lumber = "gr-bunkhouse", coal = "gr-tipple", forge = "gr-foundry", distillery = "gr-still-house"}
  local kinds_seen = {}
  local banks = 0
  local pieces, short = 0, {}
  for _, id in ipairs(ids) do
    local t = call("get_town", id)
    local post = surf.find_entities_filtered{name = "gr-trading-post", position = t.position, radius = 3}
    local square = {{t.position.x - 21, t.position.y - 21}, {t.position.x + 21, t.position.y + 21}}
    local scenery = surf.count_entities_filtered{type = "simple-entity-with-owner", force = "neutral", area = square}
    local needed = surf.count_entities_filtered{name = {"gr-saloon", "gr-station-house", "gr-town-pump"}, area = square}
    local landmark = surf.count_entities_filtered{name = LANDMARK[t.kind], area = square}
    local loose = surf.count_entities_filtered{type = "straight-rail", force = "neutral", area = {{t.position.x - 18, t.position.y - 18}, {t.position.x + 18, t.position.y + 18}}}
    kinds_seen[t.kind] = true
    if t.bank then banks = banks + 1 end
    local limits = {{t.position.x - 30, t.position.y - 30}, {t.position.x + 30, t.position.y + 30}}
    local dry = call("is_land", t.position.x, t.position.y) and surf.count_tiles_filtered{area = limits, name = {"water", "deepwater"}} == 0
    local reach = {{t.position.x - 60, t.position.y - 60}, {t.position.x + 60, t.position.y + 60}}
    local rails, signals = count[id].rails, count[id].signals
    local under = 0
    for _, r in pairs(surf.find_entities_filtered{area = reach, force = "neutral", type = "straight-rail"}) do
      if surf.get_tile(r.position.x, r.position.y).collides_with("water_tile") then under = under + 1 end
    end
    local named = 0
    for _, stop in pairs(surf.find_entities_filtered{area = reach, force = "neutral", type = "train-stop"}) do
      if stop.backer_name == t.name and not stop.minable_flag then named = named + 1 end
    end
    -- the loop with its four lines, and whatever pieces of its eight ports the town has: a line
    -- carried on to the edge is 14 rails and a signal, a second way in or out 15 and 2
    local runs, seconds, faces = 0, 0, 0
    for i = 1, 4 do
      local before = (i + 2) % 4 + 1
      if t.ports.run[i] then runs = runs + 1 end
      if t.ports.fore[i] then seconds = seconds + 1 end
      if t.ports.aft[i] then seconds = seconds + 1 end
      -- a face has a whole port: at one end the next side's line and this side's second way
      -- ahead, at the other the last side's line carried on and this side's second way behind
      if t.ports.fore[i] or (t.ports.run[before] and t.ports.aft[i]) then faces = faces + 1 end
    end
    pieces = pieces + runs + seconds
    if runs + seconds < 12 then short[#short + 1] = id end
    if rails ~= 188 + 14 * runs + 15 * seconds or signals ~= 12 + runs + 2 * seconds or faces ~= 4
      or named ~= 1 or not t.stop.valid or under ~= 0 or loose ~= 0 then
      check("station built: " .. t.name, false, tostring(rails) .. " rails, " .. tostring(signals) .. " signals, " .. tostring(runs) .. " + " .. tostring(seconds) .. " pieces of ports, "
        .. tostring(faces) .. " faces with a port, " .. tostring(named) .. " platforms, " .. tostring(under) .. " rails over water")
    end
    local wrong = station_ways(id)
    if wrong then check("station ways in and out: " .. t.name, false, wrong) end
    check("town built on dry land: " .. t.name, #post == 1 and scenery >= 20 and needed == 3 and landmark >= 1 and dry,
      "at " .. f(t.position.x) .. "," .. f(t.position.y) .. ", " .. tostring(scenery) .. " other buildings, " .. tostring(landmark) .. " " .. LANDMARK[t.kind])
    -- nothing stands on anything else, or on the track
    local clash = 0
    for _, e in pairs(surf.find_entities_filtered{type = "simple-entity-with-owner", force = "neutral", area = square}) do
      local b = e.bounding_box
      clash = clash + surf.count_entities_filtered{area = b, collision_mask = "object"} - 1
      clash = clash + surf.count_entities_filtered{area = b, type = {"straight-rail", "curved-rail-a", "curved-rail-b", "rail-signal", "train-stop"}}
    end
    if clash ~= 0 then check("town buildings stand clear: " .. t.name, false, tostring(clash) .. " overlaps") end
  end
  check("every town has a station loop, waiting bays and a platform", true)
  -- San Francisco and Sacramento stand too close for both to have every port: each does without two pieces
  table.sort(short)
  check("every town has its eight ports, but for two that stand too close together", pieces == 28 * 12 - 4 and table.concat(short, " ") == "sacramento san-francisco",
    tostring(pieces) .. " pieces; short: " .. table.concat(short, " "))
  check("a bank and land office in every bank town", surf.count_entities_filtered{name = {"gr-bank", "gr-land-office"}} == 2 * banks, tostring(banks) .. " bank towns")
  -- the shape of the continent
  local sf, ny = call("tile", 37.77, -122.42), call("tile", 40.71, -74.01)
  L("San Francisco at", f(sf.x), f(sf.y), "New York at", f(ny.x), f(ny.y))
  check("the gold field is the origin", near(call("tile", 38.73, -120.40).x, 0, 1) and near(call("tile", 38.73, -120.40).y, 0, 1))
  check("New York is about 4,000 km east of San Francisco", ny.x - sf.x > 3700 and ny.x - sf.x < 4300, f(ny.x - sf.x))
  check("the Pacific is water", call("is_land", sf.x - 200, sf.y) == false and call("is_land", 0, 0) == true)
  local sea = {x = sf.x - 200, y = sf.y}
  surf.request_to_generate_chunks(sea, 1); surf.force_generate_chunk_requests()
  check("sea chunks are generated as water", surf.get_tile(sea.x, sea.y).name == "deepwater" and surf.count_tiles_filtered{area = {{sea.x - 16, sea.y - 16}, {sea.x + 16, sea.y + 16}}, name = {"water", "deepwater"}} == 1024, surf.get_tile(sea.x, sea.y).name)
  local rockies = call("tile", 39.3, -106.0)
  check("the Rockies are mountains, the plains are not", call("is_mountain", rockies.x, rockies.y) == true and call("is_mountain", call("tile", 39.0, -98.0).x, call("tile", 39.0, -98.0).y) == false)
  surf.request_to_generate_chunks(rockies, 1); surf.force_generate_chunk_requests()
  local rocks = surf.count_entities_filtered{area = {{rockies.x - 32, rockies.y - 32}, {rockies.x + 32, rockies.y + 32}}, name = {"big-rock", "huge-rock"}}
  check("mountains are strewn with rocks", rocks > 20, tostring(rocks))
  local natural = 0
  for _, t in pairs(surf.find_tiles_filtered{name = {"water", "deepwater"}, area = {{-200, -200}, {200, 200}}}) do
    if call("is_land", t.position.x, t.position.y) then natural = natural + 1 end
  end
  check("no stray lakes on dry land", natural == 0, tostring(natural))
  local kinds, minerals = {}, 0
  local unlike, poor, held, gold_traces = {}, {}, {}, 0
  for _, p in ipairs(call("get_parcels")) do
    local area = {{p.centre.x - p.half, p.centre.y - p.half}, {p.centre.x + p.half, p.centre.y + p.half}}
    local d = math.sqrt(p.centre.x ^ 2 + p.centre.y ^ 2)
    kinds[p.kind] = math.min(kinds[p.kind] or 1e9, d)
    L("PARCEL", p.id, p.kind, tostring(p.size), f(p.centre.x), f(p.centre.y))   -- read by art/make_pitch.py for the map
    local ok, detail = call("zone", p.centre) == "parcel", ""
    local ore = surf.count_entities_filtered{area = area, type = "resource"}
    if p.kind == "timber" then
      local n, want = surf.count_entities_filtered{area = area, type = "tree"}, ({220, 540, 1107})[p.size]
      ok, detail = ok and n == want and ore == 0, tostring(n) .. " trees, wanted " .. tostring(want)
    elseif p.kind == "hub" then
      ok, detail = ok and ore == 0, tostring(ore) .. " tiles of ore on bare ground"
    else
      -- mineral land: nothing in the ground until its holder prospects it, and a deposit of
      -- three ores settled under it: the district's own the main one, 50% to 90% of it, a
      -- second of 10% to 40% and a trace under 10%. Gold is never the main ore: it is the
      -- second in gold country, and nowhere else more than the trace.
      minerals = minerals + 1
      local dep = call("get_deposit", p.id)
      local o1, o2, o3 = dep.ores[1], dep.ores[2], dep.ores[3]
      local three = #dep.ores == 3 and o1.tiles + o2.tiles + o3.tiles == dep.tiles and o3.tiles >= 1
      local sized = three and o1.share >= 0.5 and o1.share <= 0.9 and o2.share >= 0.1 and o2.share <= 0.4 and o3.share < 0.1
      local led
      if not three then
        led = false
      elseif p.kind == "gold" then
        led = o1.ore ~= "gold" and o2.ore == "gold" and o3.ore ~= "gold"
      else
        led = o1.ore == p.kind and o2.ore ~= "gold"
        if o3.ore == "gold" then gold_traces = gold_traces + 1 end
      end
      for _, o in ipairs(dep.ores) do held[o.ore] = (held[o.ore] or 0) + 1 end
      ok = ok and ore == 0 and p.laid == false and three and sized and led
      detail = tostring(ore) .. " tiles of ore in the ground, a deposit of " .. tostring(dep.tiles)
      local line = {}
      for _, o in ipairs(dep.ores) do line[#line + 1] = o.ore .. o.tiles end
      unlike[table.concat(line, ":")] = true
      if dep.richness < 0.75 or dep.richness > 1.35 then poor[#poor + 1] = p.id end
    end
    if not ok then check("parcel " .. p.name .. " is laid out as " .. p.kind, false, detail) end
  end
  check("100 parcels: timber planted, bare ground bare, and mineral land with nothing in the ground yet", #call("get_parcels") == 100 and minerals == 71,
    tostring(#call("get_parcels")) .. " parcels, " .. tostring(minerals) .. " of mineral land")
  check("gold is the trace of some ground outside gold country, and of most it is no part", gold_traces >= 5 and gold_traces <= 35, tostring(gold_traces) .. " deposits")
  check("every ore is wanting from many a deposit", (held.stone or 0) <= 60 and (held.coal or 0) <= 60 and (held.copper or 0) <= 60 and (held.iron or 0) <= 60 and (held.gold or 0) <= 60,
    serpent.line(held))
  check("no two deposits are mixed alike, and each is as rich as the rules allow", table_size(unlike) >= minerals - 3 and #poor == 0,
    tostring(table_size(unlike)) .. " mixes, out of range: " .. table.concat(poor, " "))
  check("coal, iron, copper, stone, gold and timber all lie within 150 km of the gold field",
    kinds.coal < 150 and kinds.iron < 150 and kinds.copper < 150 and kinds.timber < 150 and kinds.stone < 150 and kinds.gold < 150,
    "coal " .. f(kinds.coal) .. " iron " .. f(kinds.iron) .. " copper " .. f(kinds.copper) .. " timber " .. f(kinds.timber) .. " stone " .. f(kinds.stone) .. " gold " .. f(kinds.gold))
  local stray = 0
  for _, e in pairs(surf.find_entities_filtered{type = "resource"}) do
    local z = call("zone", e.position)
    if z ~= "claim" and z ~= "parcel" then stray = stray + 1 end
  end
  check("no ore outside claims and parcels", stray == 0, tostring(stray))
  check("no biters", surf.count_entities_filtered{type = {"unit-spawner", "turret", "unit"}, force = "enemy"} == 0)
end

local function company_checks()
  local surf = game.surfaces[1]
  local a, b = call("create_company", "Alice", true), call("create_company", "Bob", true)
  storage.a, storage.b = a, b
  local claims = call("get_claims")
  check("two claims", #claims == 2, "at " .. f(claims[1].centre.x) .. "," .. f(claims[1].centre.y) .. " and " .. f(claims[2].centre.x) .. "," .. f(claims[2].centre.y))
  local function ore(c) return surf.count_entities_filtered{name = "gr-gold-ore", area = {{c.centre.x - 24, c.centre.y - 24}, {c.centre.x + 24, c.centre.y + 24}}} end
  check("each claim has its vein", ore(claims[1]) == 30 and ore(claims[2]) == 30)
  check("the first claim is at the gold field", claims[1].centre.x == 0 and claims[1].centre.y == 0)
  local own, sac = 0, call("get_town", "sacramento")
  for _, stop in pairs(surf.find_entities_filtered{type = "train-stop", force = game.forces[a]}) do
    if stop.backer_name == "Sacramento" and math.abs(stop.position.x - sac.position.x) < 23 and math.abs(stop.position.y - sac.position.y) < 23 then own = own + 1 end
  end
  check("each company has its own stop at every town", surf.count_entities_filtered{type = "train-stop", force = game.forces[a]} == 28 and own == 1
    and surf.count_entities_filtered{type = "train-stop", force = game.forces[b]} == 28)
  check("companies are at peace", game.forces[a].get_cease_fire(game.forces[b]) and game.forces[b].get_cease_fire(game.forces[a]))
  local enabled = {}
  for name, r in pairs(game.forces[a].recipes) do if r.enabled then enabled[#enabled + 1] = name end end
  table.sort(enabled)
  check("only smelting and a company's own works can make anything", table.concat(enabled, ",") == "copper-plate,gr-conveyor,gr-felling,gr-gold-bar,gr-lumber,gr-rail,gr-tools,iron-plate,stone-brick", table.concat(enabled, ","))
  local by_hand = prototypes.entity["character"].crafting_categories
  check("and nothing but smelting recipes are in reach of a pair of hands", not (by_hand["gr-felling"] or by_hand["gr-sawing"] or by_hand["gr-smithing"]))
end

-- Economy -------------------------------------------------------------------------------------

local function economy_checks()
  local fi, p = storage.a, "sacramento"
  local t0 = call("get_town", p)
  check("can't buy with no money", call("buy", fi, p, "rail", 10) == 0)
  local sold, rev = call("sell", fi, p, "gr-gold-bar", 20)
  check("bank pays the peg", sold == 20 and rev == 1000, "sold " .. tostring(sold) .. " for " .. f(rev))
  check("bank does not touch the treasury", call("get_town", p).treasury == t0.treasury)
  local ask0 = t0.goods.rail.ask
  local bought, cost = call("buy", fi, p, "rail", 100)
  local t1 = call("get_town", p)
  check("bought 100 rails", bought == 100, "cost " .. f(cost) .. " average " .. f(cost / 100))
  check("price rose after buying", t1.goods.rail.ask > ask0, f(ask0) .. " -> " .. f(t1.goods.rail.ask))
  check("stock fell by 100", near(t0.goods.rail.stock - t1.goods.rail.stock, 100, 0.001))
  check("treasury grew by the cost", near(t1.treasury - t0.treasury, cost))
  check("balance fell by the cost", near(call("get_balance", fi), 1000 - cost))
  local s2, r2 = call("sell", fi, p, "rail", 100)
  check("selling straight back loses money", s2 == 100 and r2 < cost, "bought for " .. f(cost) .. " sold for " .. f(r2))
  local bid0 = call("get_town", p).goods["gr-lumber"].bid
  local s3 = call("sell", fi, p, "gr-lumber", 500, bid0 - 0.5)
  check("sell order stops at the minimum price", s3 > 0 and s3 < 500, "sold " .. tostring(s3))
  local tt = call("get_town", "portland")
  local s4, r4, why = call("sell", fi, "portland", "gr-whiskey", 2000)
  local tt2 = call("get_town", "portland")
  check("town stops buying when its treasury is empty", why == "no-treasury" and tt2.treasury < tt2.goods["gr-whiskey"].bid + 0.01, "sold " .. tostring(s4) .. ", treasury " .. f(tt.treasury) .. " -> " .. f(tt2.treasury))
  call("add_balance", fi, 100000)
  local b5, _, why5 = call("buy", fi, p, "locomotive", 50)
  check("town runs out of stock", why5 == "no-stock", "bought " .. tostring(b5) .. " locomotives")
  check("no good a town doesn't deal in", call("buy", fi, "portland", "locomotive", 1) == 0)
  -- buying one of a scarce good and selling it straight back must lose the spread, not mint money
  call("add_balance", fi, 5000)
  local before = call("get_balance", fi)
  local worst = -math.huge
  for i = 1, 3 do
    local nb, cb = call("buy", fi, p, "gr-tender", 1)
    local ns, rs = call("sell", fi, p, "gr-tender", 1)
    if nb == 1 and ns == 1 then worst = math.max(worst, rs - cb) end
    call("buy", fi, p, "gr-tender", 1)   -- and again with one fewer on the shelf
  end
  check("buying a scarce good and selling it straight back loses money", worst < 0 and call("get_balance", fi) < before, "best round trip " .. f(worst))
  call("sell", fi, p, "gr-tender", 3)
  call("add_balance", fi, before - 5000 - call("get_balance", fi))

  -- debts
  local a, b = storage.a, storage.b
  reset_balance(a, 10); reset_balance(b, 0)
  local paid = call("pay", a, b, 30)
  check("a payment beyond the balance becomes a debt", paid == 10 and call("get_balance", a) == 0 and call("get_balance", b) == 10 and call("get_account", a).total_debt == 20)
  call("add_balance", a, 50)
  check("income pays the debt off first", call("get_balance", a) == 30 and call("get_balance", b) == 30 and call("get_account", a).total_debt == 0)
  -- two companies never owe each other at once
  reset_balance(a, 0); reset_balance(b, 0)
  call("pay", a, b, 400); call("pay", b, a, 300)
  check("what two companies owe each other is set off", call("get_account", a).total_debt == 100 and call("get_account", b).total_debt == 0)
  call("add_balance", a, 100)
  check("and settles", call("get_account", a).total_debt == 0 and call("get_balance", a) == 0 and call("get_balance", b) == 100)
  reset_balance(a, 0); reset_balance(b, 0)
  -- Bob owes Alice 3; Alice has 5 and has to pay Bob 10: the 3 is set off first
  call("pay", b, a, 3)
  call("add_balance", a, 5)
  call("pay", a, b, 10)
  check("a payment is set against what is owed the other way before any cash moves",
    call("get_balance", a) == 0 and call("get_account", a).total_debt == 2 and call("get_balance", b) == 5 and call("get_account", b).total_debt == 0,
    "Alice " .. f(call("get_balance", a)) .. " owing " .. f(call("get_account", a).total_debt) .. ", Bob " .. f(call("get_balance", b)))
  call("add_balance", a, 2)
  reset_balance(a, 0); reset_balance(b, 0)

  storage.c = call("create_company", "Carol", true)  -- runs a second train into Sacramento
  storage.d = call("create_company", "Dave", true)   -- pays tolls
  storage.e = call("create_company", "Erin", true)   -- supplies Los Angeles
  -- a ring of debts is struck off as it forms: Alice owes Carol, Carol owes Dave, Dave owes Alice
  local rc, rd = storage.c, storage.d
  local a0, c0, d0 = call("get_balance", a), call("get_balance", rc), call("get_balance", rd)
  reset_balance(a, 0); reset_balance(rc, 0); reset_balance(rd, 0)
  call("pay", a, rc, 400); call("pay", rc, rd, 300); call("pay", rd, a, 500)
  local ta, tc, td = call("get_account", a).total_debt, call("get_account", rc).total_debt, call("get_account", rd).total_debt
  check("a ring of debts is struck off by its smallest link", ta == 100 and tc == 0 and td == 200, f(ta) .. " " .. f(tc) .. " " .. f(td))
  -- what is left runs one way: Dave owes Alice, Alice owes Carol. A cent paid to Dave ends with Carol.
  call("add_balance", rd, 0.01)
  check("income passes down a chain of debts", near(call("get_balance", rc), 0.01, 0.001) and call("get_balance", a) == 0 and call("get_balance", rd) == 0
    and near(call("get_account", a).total_debt, 99.99, 0.001) and near(call("get_account", rd).total_debt, 199.99, 0.001))
  call("add_balance", rd, 500)
  check("and the chain clears", call("get_account", a).total_debt == 0 and call("get_account", rd).total_debt == 0
    and near(call("get_balance", rd) + call("get_balance", a) + call("get_balance", rc), 500.01, 0.001))
  reset_balance(a, a0); reset_balance(rc, c0); reset_balance(rd, d0)
  reset_balance(a, 0); reset_balance(b, 0)
end

-- Land ----------------------------------------------------------------------------------------

local RANGE = {x = 40, y = 200}

local function land_checks()
  local surf = game.surfaces[1]
  local a, b = storage.a, storage.b
  local t = call("get_town", "sacramento")
  check("claim zone", call("zone", {x = 5, y = 5}) == "claim")
  check("town zone", call("zone", {x = t.position.x + 3, y = t.position.y + 3}) == "town")
  check("open range zone", call("zone", RANGE) == "range" and call("is_land", RANGE.x, RANGE.y))
  check("track allowed on the open range", call("can_build", a, RANGE, "straight-rail", "straight-rail") == true)
  check("water tower allowed on the open range", call("can_build", a, RANGE, "gr-water-tower", "storage-tank") == true)
  check("furnace refused on the open range", call("can_build", a, RANGE, "stone-furnace", "furnace") == false)
  check("furnace allowed on your own claim", call("can_build", a, {x = 5, y = 5}, "stone-furnace", "furnace") == true)
  check("nothing allowed on someone else's claim", call("can_build", b, {x = 5, y = 5}, "straight-rail", "straight-rail") == false)
  check("nothing allowed in town", call("can_build", a, {x = t.position.x + 3, y = t.position.y + 3}, "straight-rail", "straight-rail") == false)
  check("no stations of your own inside the town limits", call("can_build", a, {x = t.position.x + 26, y = t.position.y + 10}, "train-stop", "train-stop") == false
    and call("can_build", a, {x = t.position.x - 28, y = t.position.y - 28}, "straight-rail", "straight-rail") == false)
  local function track(dx, dy) return call("can_build", a, {x = t.position.x + dx, y = t.position.y + dy}, "straight-rail", "straight-rail") end
  check("track can join on at the edge of the station", track(58, -22) == true and track(58, -18) == true and track(-58, -22) == true and track(-58, -18) == true
    and track(18, -58) == true and track(22, -58) == true)
  check("the station's lines are town land", track(-40, -22) == false and track(-40, -26) == true)
  check("the ports are town land: both tracks of each, and the curve of the second",
    track(40, -22) == false and track(40, -18) == false and track(18, -40) == false and track(33, -10) == false and track(10, -33) == false)
  check("the ground between and beside the ports is open", track(40, -14) == true and track(40, 0) == true and track(40, -26) == true and track(33, 0) == true)
  -- San Francisco's station is in the way of the port at the south end of Sacramento's west face
  check("a port that could not be laid is not town land", t.ports.run[3] == false and t.ports.aft[4] == false
    and track(-40, 22) == true and track(-40, 18) == true and track(-30, 22) == true and track(-28, 22) == false)
  local parcel
  for _, p in ipairs(call("get_parcels")) do if p.id == "ione" then parcel = p end end
  check("nothing allowed on an unsold parcel", call("can_build", a, parcel.centre, "straight-rail", "straight-rail") == false)
  local ok, why = call("buy_parcel", a, "ione")
  check("can't buy land without the money", ok == false and why == "no-money")
  reset_balance(a, 2000)
  check("parcel bought at its fixed price", call("buy_parcel", a, "ione") == true and call("get_balance", a) == 1750)
  check("owner can build on the parcel", call("can_build", a, parcel.centre, "burner-mining-drill", "mining-drill") == true)
  check("others can't build on it", call("can_build", b, parcel.centre, "burner-mining-drill", "mining-drill") == false)
  reset_balance(b, 5000)
  local ok2, why2 = call("buy_parcel", b, "ione")
  check("a sold parcel can't be bought again", ok2 == false and why2 == "sold")
  -- the build rule in action
  local furnace = surf.create_entity{name = "stone-furnace", position = {RANGE.x + 0.5, RANGE.y + 0.5}, force = game.forces[a]}
  local stayed = call("check_built", furnace)
  check("a furnace placed on the open range is removed", stayed == false and not furnace.valid)
  local chest = surf.create_entity{name = "wooden-chest", position = {5.5, 5.5}, force = game.forces[a]}
  check("a chest placed on your own claim stays", chest ~= nil and call("check_built", chest) == true and chest.valid)

  -- the conveyor: on your own land and nowhere else
  local belt = prototypes.entity["transport-belt"]
  check("the conveyor carries 7.5 things a second, half the base game's belt, and there is nothing to upgrade it to",
    near(belt.belt_speed * 480, 7.5) and belt.next_upgrade == nil and prototypes.item["transport-belt"].place_result.name == "transport-belt", f(belt.belt_speed * 480))
  -- the game's lists: every item of the game can be chosen as a filter, and what is no part
  -- of the game is in no list
  local unseen, wanted = {}, {"stone"}
  for _, name in ipairs(GC.STORE_ITEMS) do wanted[#wanted + 1] = name end
  for _, name in ipairs(wanted) do
    local item = prototypes.item[name]
    if not (item and item.has_flag("always-show") and not item.hidden) then unseen[#unseen + 1] = name end
  end
  check("every item of the game is shown in the lists always, coal among them: an inserter can be told to take it", #unseen == 0, table.concat(unseen, " "))
  local shown = {}
  for _, name in ipairs({"electronic-circuit", "assembling-machine-1", "automation-science-pack", "submachine-gun", "solar-panel", "uranium-ore", "crude-oil"}) do
    if prototypes.item[name] and not prototypes.item[name].hidden then shown[#shown + 1] = name end
  end
  for _, name in ipairs({"assembling-machine-1", "lab", "solar-panel", "gun-turret", "uranium-ore", "crude-oil", "small-biter", "electric-mining-drill"}) do
    if prototypes.entity[name] and not prototypes.entity[name].hidden then shown[#shown + 1] = "entity " .. name end
  end
  for _, name in ipairs({"crude-oil", "sulfuric-acid"}) do
    if not prototypes.fluid[name].hidden then shown[#shown + 1] = "fluid " .. name end
  end
  for _, name in ipairs({"iron-gear-wheel", "electronic-circuit"}) do
    if not prototypes.recipe[name].hidden then shown[#shown + 1] = "recipe " .. name end
  end
  check("what is no part of the game is hidden from the lists: items, entities, fluids and recipes", #shown == 0, table.concat(shown, ", "))
  local lost = {}
  for _, name in ipairs({"burner-mining-drill", "stone-furnace", "burner-inserter", "transport-belt", "locomotive", "cargo-wagon", "straight-rail", "rail-signal",
    "train-stop", "offshore-pump", "pipe", "wooden-chest", "coal", "iron-ore", "gr-gold-ore", "gr-depot", "gr-buggy", "character"}) do
    if not prototypes.entity[name] or prototypes.entity[name].hidden then lost[#lost + 1] = name end
  end
  if prototypes.fluid.water.hidden then lost[#lost + 1] = "water" end
  for _, name in ipairs({"iron-plate", "gr-gold-bar", "gr-rail", "stone-brick"}) do
    if prototypes.recipe[name].hidden then lost[#lost + 1] = "recipe " .. name end
  end
  check("and what is part of it is not: the things a company builds, the ores, water and its own recipes", #lost == 0, table.concat(lost, ", "))
  local function conveyor(fi, pos) return call("can_build", fi, pos, "transport-belt", "transport-belt") end
  check("a conveyor is allowed on your own claim and your own parcel", conveyor(a, {x = 5, y = 5}) == true and conveyor(a, parcel.centre) == true)
  check("and not on the open range, in town, or on anyone else's land", conveyor(a, RANGE) == false and conveyor(a, {x = t.position.x + 3, y = t.position.y + 3}) == false
    and conveyor(b, {x = 5, y = 5}) == false and conveyor(b, parcel.centre) == false)
  local stray = surf.create_entity{name = "transport-belt", position = {RANGE.x + 0.5, RANGE.y + 2.5}, force = game.forces[a]}
  check("a conveyor set down on the open range is removed", stray ~= nil and call("check_built", stray) == false and not stray.valid)
  local made = {}
  for i = 0, 3 do
    made[#made + 1] = surf.create_entity{name = "transport-belt", position = {12.5 + i, -14.5}, direction = defines.direction.east, force = game.forces[a]}
  end
  check("a conveyor set down on your own claim stays", #made == 4 and call("check_built", made[1]) == true and made[1].valid)
  -- what lies on a company's land or rides on its conveyors is the company's
  check("goods on a claim are kept from a rival standing on it, and not from its holder",
    call("goods_kept_from", b, {x = 5, y = 5}) == true and call("goods_kept_from", a, {x = 5, y = 5}) == false)
  check("goods on the open range are anybody's", call("goods_kept_from", b, RANGE) == false and call("goods_kept_from", a, RANGE) == false)
  local edge = {x = parcel.centre.x + parcel.half - 0.5, y = parcel.centre.y + 0.5}
  made[#made + 1] = surf.create_entity{name = "transport-belt", position = edge, force = game.forces[a]}
  check("a rival standing just off a parcel is in reach of the conveyor at its edge, and four tiles off is not",
    call("goods_kept_from", b, {x = edge.x + 1.6, y = edge.y}) == true and call("goods_kept_from", b, {x = edge.x + 4.5, y = edge.y}) == false
    and call("goods_kept_from", a, {x = edge.x + 1.6, y = edge.y}) == false)
  local thief = surf.create_entity{name = "character", position = {13.5, -13.5}, force = game.forces[b]}
  local owner = surf.create_entity{name = "character", position = {15.5, -13.5}, force = game.forces[a]}
  thief.insert{name = "gr-gold-ore", count = 5}; owner.insert{name = "gr-gold-ore", count = 5}
  local back, kept = call("guard_goods", thief, {name = "gr-gold-ore", count = 3}), call("guard_goods", owner, {name = "gr-gold-ore", count = 3})
  local lying = 0
  for _, e in pairs(surf.find_entities_filtered{type = "item-entity", position = {13.5, -13.5}, radius = 6}) do
    if e.stack.name == "gr-gold-ore" then lying = lying + e.stack.count; e.destroy() end
  end
  for i = 1, 4 do lying = lying + made[i].get_item_count("gr-gold-ore") end
  check("gold a rival picks up beside a company's conveyor is put back, and the company's own people keep what they pick up",
    back == 3 and thief.get_item_count("gr-gold-ore") == 2 and kept == 0 and owner.get_item_count("gr-gold-ore") == 5 and lying == 3,
    tostring(back) .. " put back, " .. tostring(lying) .. " lying there")
  thief.destroy(); owner.destroy()
  for _, e in ipairs(made) do e.destroy() end
  reset_balance(a, 0); reset_balance(b, 0)

  -- holding, selling and leaving land
  reset_balance(a, 1000)
  call("collect_tax")
  check("a deed is taxed at 1% of its price", call("get_balance", a) == 997.5 and call("get_account", a).tax_paid == 2.5, f(call("get_balance", a)))
  local shed = surf.create_entity{name = "wooden-chest", position = {parcel.centre.x + 8.5, parcel.centre.y + 8.5}, force = game.forces[a]}
  local okc, whyc = call("sell_parcel", a, "ione")
  check("land must be cleared before it is handed back", okc == false and whyc == "clear-first")
  shed.destroy()
  check("only the owner can sell a deed", call("sell_parcel", b, "ione") == false)
  reset_balance(a, 400); reset_balance(b, 1000)
  check("a second parcel bought", call("buy_parcel", a, "copperopolis") == true and call("get_account", a).deeds == 650)
  local cop
  for _, p in ipairs(call("get_parcels")) do if p.id == "copperopolis" then cop = p end end
  local drill = surf.create_entity{name = "burner-mining-drill", position = {cop.centre.x + 8, cop.centre.y + 8}, force = game.forces[a]}
  local buggy = surf.create_entity{name = "gr-buggy", position = {cop.centre.x - 6, cop.centre.y - 6}, force = game.forces[a]}
  call("list_parcel", a, "copperopolis", 500)
  local shown = 500
  call("list_parcel", a, "copperopolis", 600)   -- the seller raises the price after the buyer has looked
  local okp, whyp = call("buy_parcel", b, "copperopolis", shown)
  check("a deed isn't sold at a price the buyer wasn't shown", okp == false and whyp == "price-changed" and call("get_balance", b) == 1000,
    tostring(whyp) .. " " .. f(call("get_balance", b)))
  call("list_parcel", a, "copperopolis", 0.004)
  local listed
  for _, p in ipairs(call("get_parcels")) do if p.id == "copperopolis" then listed = p.asking end end
  check("an asking price that rounds to nothing is no listing", listed == nil, tostring(listed))
  check("the land office's price and seller are checked too", call("buy_parcel", b, "ione", 1) == false and call("buy_parcel", b, "copperopolis", 250, a) == false)
  check("an absurd asking price is refused", call("list_parcel", a, "copperopolis", 1 / 0) == false and call("list_parcel", a, "copperopolis", 600) == true)
  check("a deed sells to another company at the asking price, buildings and all",
    call("buy_parcel", b, "copperopolis") == true and call("get_balance", b) == 400 and call("get_balance", a) == 600
    and call("get_account", a).deeds == 250 and call("get_account", b).deeds == 400 and drill.force.index == b
    and call("can_build", b, cop.centre, "stone-furnace", "furnace") == true and call("can_build", a, cop.centre, "stone-furnace", "furnace") == false)
  check("a buggy left on land that is sold stays its company's", buggy ~= nil and buggy.valid and buggy.force.index == a)
  drill.destroy()
  if buggy and buggy.valid then buggy.destroy() end
  -- Bob stands on the land he is handing back, his buggy beside him: neither is a building
  local bob = surf.create_entity{name = "character", position = {cop.centre.x + 4, cop.centre.y + 4}, force = game.forces[b]}
  local trap = surf.create_entity{name = "gr-buggy", position = {cop.centre.x - 6, cop.centre.y - 6}, force = game.forces[b]}
  check("the land office takes a deed back at half price, its owner standing on it and their buggy left there", bob ~= nil and trap ~= nil
    and call("sell_parcel", b, "copperopolis") == true and call("get_balance", b) == 600 and call("get_account", b).deeds == 0)
  if bob and bob.valid then bob.destroy() end
  if trap and trap.valid then trap.destroy() end
  check("a handed-back parcel is for sale again", call("can_build", b, cop.centre, "stone-furnace", "furnace") == false and call("buy_parcel", a, "copperopolis") == true)
  -- land is kept, and taxed, for as long as its holder keeps it: bare, cleared and never prospected
  reset_balance(a, 100)
  local taxed = call("collect_tax")[a]
  check("land with nothing on it and nothing found under it stays its holder's, and stays taxed", call("zone", cop.centre) == "parcel"
    and taxed ~= nil and near(taxed.tax, 6.5) and call("get_balance", a) == 93.5, taxed and f(taxed.tax) or "no tax")
  check("and is sold back when its holder has done with it", call("sell_parcel", a, "copperopolis") == true and call("get_account", a).deeds == 250)
  reset_balance(a, 0); reset_balance(b, 0)
end

-- Prospecting --------------------------------------------------------------------------------

local function prospect_checks()
  local surf = game.surfaces[1]
  local a, b = storage.a, storage.b
  local function parcel(id)
    for _, p in ipairs(call("get_parcels")) do if p.id == id then return p end end
  end
  local function ore_on(p, name)
    return surf.count_entities_filtered{area = {{p.centre.x - p.half, p.centre.y - p.half}, {p.centre.x + p.half, p.centre.y + p.half}}, type = "resource", name = name}
  end
  local function as_found(p, assay)
    for _, o in ipairs(assay.ores) do
      if ore_on(p, o.name) ~= o.tiles then return false end
    end
    return ore_on(p) == assay.tiles
  end
  -- Alice holds Ione, bought unprospected
  local ione = parcel("ione")
  check("land bought unprospected has nothing to dig, and its holder does not know what it holds",
    ore_on(ione) == 0 and ione.laid == false and call("prospected", a, "ione") == false and call("get_assay", a, "ione") == nil)
  local first = call("prospect_stand", a, "ione", 60)
  local mid = call("prospect_stand", a, "ione", 3600)
  check("prospecting takes two minutes on a small parcel, and need not be done in one visit",
    first == "started" and mid == nil and near(call("prospect_progress", a, "ione"), 3660 / 7200, 0.001) and ore_on(ione) == 0,
    tostring(first) .. " " .. tostring(mid) .. " " .. f(call("prospect_progress", a, "ione")))
  local last, found = call("prospect_stand", a, "ione", 3540)
  local assay = call("get_assay", a, "ione")
  check("the holder's prospecting finds the ore: it is put in the ground as the deposit has it",
    last == "done" and found == true and parcel("ione").laid == true and assay ~= nil and as_found(ione, assay) and assay.tiles == 81,
    tostring(last) .. " " .. tostring(found) .. ", " .. tostring(ore_on(ione)) .. " tiles in the ground")
  local sum, top = 0, 0
  for _, o in ipairs(assay.ores) do
    sum = sum + o.share
    if o.ore == "coal" then top = o.share end
  end
  check("coal country is led by coal, between 50% and 90% of it, with two ores more", near(sum, 1, 0.0001) and top >= 0.5 and top <= 0.9 and #assay.ores == 3 and assay.ores[1].ore == "coal", f(top))
  check("ore in the ground is there for all to see", call("prospected", b, "ione") == true and call("get_assay", b, "ione") ~= nil)
  check("there is nothing more to prospect there", call("prospect_stand", a, "ione", 60) == nil and call("prospect_buy", a, "ione", "sacramento") == false)

  -- Bob prospects Black Diamond before he bids: what he learns is his alone
  local diamond = parcel("black-diamond")
  call("prospect_stand", b, "black-diamond", 7200)
  check("what one company finds out, the others do not know", call("prospected", b, "black-diamond") == true and call("get_assay", b, "black-diamond") ~= nil
    and call("prospected", a, "black-diamond") == false and call("get_assay", a, "black-diamond") == nil and ore_on(diamond) == 0)
  -- the town's surveyor, for a fee
  local sac = call("get_town", "sacramento").treasury
  reset_balance(a, 20)
  local fee = call("prospect_fee", "black-diamond")
  local okf, whyf = call("prospect_buy", a, "black-diamond", "sacramento")
  check("the surveyor's fee is a tenth of the parcel's price", fee == 30 and okf == false and whyf == "no-money")
  reset_balance(a, 100)
  check("a fee that is not the one shown is not charged", call("prospect_buy", a, "black-diamond", "sacramento", 25) == false and call("get_balance", a) == 100)
  local okb, foundb = call("prospect_buy", a, "black-diamond", "sacramento", 30)
  check("a town prospects a parcel at once for its fee, which goes into its treasury", okb == true and foundb == false and call("get_balance", a) == 70
    and call("prospected", a, "black-diamond") == true and near(call("get_town", "sacramento").treasury - sac, 30) and ore_on(diamond) == 0,
    tostring(okb) .. " " .. f(call("get_balance", a)))
  -- the deed goes to a company that has prospected: the ore is found there and then
  reset_balance(b, 300)
  check("land bought by a company that has prospected it has its ore found at once", call("buy_parcel", b, "black-diamond") == true
    and parcel("black-diamond").laid == true and as_found(diamond, call("get_assay", b, "black-diamond")))
  -- timber and bare ground are not prospected
  check("timber and bare ground hold nothing to prospect", call("prospect_stand", a, "truckee", 60) == nil and call("prospect_buy", a, "marysville", "sacramento") == false
    and call("get_deposit", "truckee") == nil)
  check("land sold back keeps the ore that was found", call("sell_parcel", b, "black-diamond") == true and call("prospected", storage.c, "black-diamond") == true
    and ore_on(diamond) == 81)
  -- a game from 0.9.0 or 0.9.1, whose deposits were worked out by other rules: ore already in
  -- the ground stays, and the land office shows what is there
  local kept = call("get_assay", a, "ione")
  local unfound = call("regrade_parcels")
  local counted = call("get_assay", a, "ione")
  local same = counted ~= nil and counted.tiles == kept.tiles and counted.amount == kept.amount and #counted.ores == #kept.ores
  for i, o in ipairs(kept.ores) do
    same = same and counted.ores[i] ~= nil and counted.ores[i].ore == o.ore and counted.ores[i].tiles == o.tiles and counted.ores[i].amount == o.amount
  end
  check("in a game from before deposits were three ores, ore already found stays and is shown as it lies", unfound == 69 and same and ore_on(ione) == 81,
    tostring(unfound) .. " parcels unfound")
  -- a game begun before land was prospected: every parcel has its old ore in the ground
  local old = parcel("sierra-iron")
  for x = -2, 2 do surf.create_entity{name = "iron-ore", position = {old.centre.x + x + 0.5, old.centre.y + 0.5}, amount = 300} end
  -- a cliff across where the new deposit will lie
  local function cliffs_on(p)
    return surf.count_entities_filtered{area = {{p.centre.x - 5, p.centre.y - 5}, {p.centre.x + 5, p.centre.y + 5}}, type = "cliff"}
  end
  surf.create_entity{name = "cliff", position = {old.centre.x + 2, old.centre.y + 2}, cliff_orientation = "west-to-east"}
  local cliffs_before = cliffs_on(old)
  local afresh = call("resurvey_parcels", true)
  check("and no cliff is left over the deposit, where a drill could not be set", cliffs_before > 0 and cliffs_on(old) == 0, cliffs_before .. " before, " .. cliffs_on(old) .. " after")
  check("in a game from before prospecting, land still for sale is surveyed afresh and its old ore taken up", afresh == 70 and ore_on(old) == 0
    and ore_on(diamond) == 0 and parcel("black-diamond").laid == false and call("prospected", storage.c, "black-diamond") == false, tostring(afresh) .. " parcels")
  check("and land already sold keeps the ore it was sold with, known to everyone", ore_on(ione) == 81 and parcel("ione").laid == true
    and call("prospected", b, "ione") == true and call("get_assay", a, "ione") == nil and call("resurvey_parcels") == nil)
  -- a drill on mixed ground brings up whatever lies under it: set on Alice's Ione, where two ores meet
  storage.mixed = {}
  local c = ione.centre
  for dx = -4, 3 do
    for dy = -4, 3 do
      local seen, n = {}, 0
      for _, e in pairs(surf.find_entities_filtered{type = "resource", area = {{c.x + dx + 0.1, c.y + dy + 0.1}, {c.x + dx + 1.9, c.y + dy + 1.9}}}) do
        if e.name ~= "gr-gold-ore" and not seen[e.name] then seen[e.name] = true; n = n + 1 end
      end
      if n >= 2 and not storage.mixed.drill then
        -- (a drill digs ten from one tile and then turns to the next: one tile each of two ores
        -- is left under this one, so that the eleventh it digs is the other ore)
        local kept = {}
        for _, e in pairs(surf.find_entities_filtered{type = "resource", area = {{c.x + dx + 0.1, c.y + dy + 0.1}, {c.x + dx + 1.9, c.y + dy + 1.9}}}) do
          if e.name == "gr-gold-ore" or kept[e.name] or table_size(kept) == 2 then e.destroy() else kept[e.name] = true end
        end
        local drill = surf.create_entity{name = "burner-mining-drill", position = {c.x + dx + 1, c.y + dy + 1}, direction = defines.direction.north, force = game.forces[a]}
        local chest = drill and surf.create_entity{name = "wooden-chest", position = drill.drop_position, force = game.forces[a]}
        if drill then drill.insert{name = "coal", count = 5} end
        storage.mixed = {drill = drill, chest = chest, kinds = n}
      end
    end
  end
  reset_balance(a, 0); reset_balance(b, 0)
end

-- What the drill on Ione has brought up in a little under two minutes.
local function mixed_checks()
  local m = storage.mixed
  if not (m and m.drill and m.drill.valid and m.chest and m.chest.valid) then check("a drill was set on mixed ground", false) return end
  local got, kinds, dug = {}, 0, 0
  for _, name in ipairs({"stone", "coal", "iron-ore", "copper-ore"}) do
    local n = m.chest.get_item_count(name)
    dug = dug + n
    if n > 0 then got[#got + 1] = name .. " " .. n; kinds = kinds + 1 end
  end
  check("a drill on mixed ground brings up more than one ore", kinds >= 2, table.concat(got, ", "))
  check("and digs slowly: six a minute", dug >= 4 * m.ticks / 3600 and dug <= 7 * m.ticks / 3600, tostring(dug) .. " in " .. tostring(m.ticks) .. " ticks")
  m.drill.destroy(); m.chest.destroy()
end

-- Auctions ------------------------------------------------------------------------------------

local function auction_checks()
  local a, b = storage.a, storage.b
  local function owner(id)
    for _, p in ipairs(call("get_parcels")) do if p.id == id then return p.owner, p.paid end end
  end
  reset_balance(a, 2000); reset_balance(b, 2000)
  -- one company in the game: nobody to bid against
  call("set_active_companies", 1)
  local r = call("bid", a, "roslyn")
  check("with one company in the game the land office sells at its price", r == "bought" and owner("roslyn") == a and call("get_balance", a) == 1650 and call("bidding") == false)
  call("sell_parcel", a, "roslyn")
  reset_balance(a, 2000)
  -- two: an auction
  call("set_active_companies", 2)
  local low, why_low = call("bid", a, "roslyn", 300)
  check("the opening bid can't be less than the parcel's price", low == false and why_low == "bid-low" and call("get_auction", "roslyn") == nil)
  local t0 = game.tick
  local opened, au = call("bid", a, "roslyn", 400)
  check("the opening bid is the price or more, and starts five minutes of bidding", opened == "opened" and au.bid == 400 and au.bidder == a and au.ends == t0 + 18000
    and call("get_balance", a) == 1600 and call("get_account", a).held == 400 and owner("roslyn") == nil, tostring(opened))
  check("a parcel being bid for can't be bought outright", call("buy_parcel", b, "roslyn") == false)
  check("the next bid must be 5% more", call("next_bid", "roslyn") == 420)
  local own, why_own = call("bid", a, "roslyn", 500)
  local small, why_small = call("bid", b, "roslyn", 419.99)
  check("a company can't bid against itself, and a raise of less than 5% is refused", own == false and why_own == "bid-yours" and small == false and why_small == "bid-low")
  local stale, why_stale = call("bid", b, "roslyn", 500, 400)
  check("a bid made on a figure that has moved on is not placed", stale == false and why_stale == "price-changed")
  local raised, au2, beaten = call("bid", b, "roslyn", 420, 420)
  check("a higher bid takes the lead and the beaten bidder has their money back", raised == "raised" and au2.bid == 420 and au2.bidder == b and beaten == a
    and call("get_balance", a) == 2000 and call("get_account", a).held == 0 and call("get_balance", b) == 1580 and au2.ends == t0 + 18000)
  check("a bid can be for more than the least", call("bid", a, "roslyn", 600) == "raised" and call("next_bid", "roslyn") == 630)
  local poor, why_poor = call("bid", b, "roslyn", 5000)
  check("nobody can bid what they haven't got", poor == false and why_poor == "no-money" and call("get_balance", b) == 2000)
  check("nothing is settled while the clock runs", #call("settle_auctions", t0 + 17999) == 0 and owner("roslyn") == nil)
  -- (the clock itself can't be run forward here, so the last minute is tried on a second parcel)
  local done = call("settle_auctions", t0 + 18000)
  local who, paid = owner("roslyn")
  check("when the time is up the last bidder has the deed for what was bid", #done == 1 and done[1].parcel == "roslyn" and who == a and paid == 600
    and call("get_balance", a) == 1400 and call("get_account", a).held == 0 and call("get_account", a).deeds == 850 and call("get_auction", "roslyn") == nil)
  check("the deed counts for what was paid: tax on the price, half the bid to sell back", call("sell_parcel", a, "roslyn") == true and call("get_balance", a) == 1700
    and call("get_account", a).deeds == 250)
  -- the last minute: no bid can be slipped in as the clock runs out
  reset_balance(a, 2000); reset_balance(b, 2000)
  local _, au3 = call("bid", a, "gallup")
  call("set_auction_ends", "gallup", game.tick + 1800)   -- as if four and a half minutes had gone by
  local _, au4 = call("bid", b, "gallup")
  check("a bid in the last minute puts the clock back to a minute", au3.bid == 350 and au4.bid == 367.5 and au4.ends == game.tick + 3600, tostring(au4.ends - game.tick))
  call("set_auction_ends", "gallup", game.tick + 5000)
  local _, au5 = call("bid", a, "gallup")
  check("a bid with more than a minute left leaves the clock alone", au5.ends == game.tick + 5000)
  call("set_auction_ends", "gallup", game.tick)   -- the time is up, and the auction not yet closed
  local late, why_late = call("bid", b, "gallup")
  check("a bid made after the time is up is refused, and puts nothing back on the clock", late == false and why_late == "bid-closed"
    and call("get_auction", "gallup").ends == game.tick and call("get_auction", "gallup").bidder == a and call("get_balance", b) == 2000, tostring(why_late))
  local done2 = call("settle_auctions", game.tick)
  check("and the parcel goes to whoever bid last", #done2 == 1 and done2[1].bidder == a and call("get_balance", b) == 2000)
  call("sell_parcel", a, "gallup")
  -- money held in a bid is out of a creditor's reach only while it is held
  reset_balance(a, 350); reset_balance(b, 2000)
  call("bid", a, "gallup")
  call("pay", a, b, 40)   -- a toll, say, that Alice can't pay with all her money in her bid
  local owed = call("get_account", a).total_debt
  call("bid", b, "gallup")
  check("a beaten bidder's money pays what they came to owe while it was held", owed == 40 and call("get_account", a).total_debt == 0
    and call("get_balance", a) == 310 and call("get_account", a).held == 0 and call("get_balance", b) == 2000 - 367.5 + 40,
    f(owed) .. " owed, then " .. f(call("get_balance", a)) .. " and " .. f(call("get_balance", b)))
  call("set_auction_ends", "gallup", game.tick)
  call("settle_auctions", game.tick)
  call("sell_parcel", b, "gallup")
  call("set_active_companies", nil)
  reset_balance(a, 0); reset_balance(b, 0)
end

-- The bank ------------------------------------------------------------------------------------

local function loan_checks()
  local fi = storage.c
  call("ranking")
  local acc = call("get_account", fi)
  check("any company can borrow a little", acc.loan == 0 and acc.loan_limit >= 500 and acc.can_borrow == acc.loan_limit, "limit " .. f(acc.loan_limit))
  local a = call("get_account", storage.a)
  check("land and property raise the limit", a.loan_limit > acc.loan_limit, f(a.loan_limit))
  reset_balance(fi, 0)
  check("a loan is paid into the account", call("borrow", fi, 500) == true and call("get_balance", fi) == 500 and call("get_account", fi).loan == 500)
  local ok, why = call("borrow", fi, 1e6)
  check("the bank won't lend past the limit", ok == false and why == "over-limit")
  call("collect_interest")
  acc = call("get_account", fi)
  check("interest is taken from the balance", acc.balance == 492.5 and acc.loan == 500 and acc.arrears == false and acc.interest_paid == 7.5, f(acc.balance))
  reset_balance(fi, 0)
  call("collect_interest")
  acc = call("get_account", fi)
  check("interest that can't be paid is added to the loan", acc.loan == 507.5 and acc.arrears == true, f(acc.loan))
  local ok2, why2 = call("borrow", fi, 10)
  check("no new loans while in arrears", ok2 == false and why2 == "arrears" and acc.can_borrow == 0)
  for _ = 1, 100 do call("collect_interest") end
  local deep = call("get_account", fi).loan
  check("a neglected debt keeps growing past the limit", deep > 2000 and deep > call("get_account", fi).loan_limit, f(deep))
  call("ranking")
  check("the loan counts against net worth", call("net_worth", fi).cash == -deep)
  reset_balance(fi, 100)
  call("collect_interest")
  acc = call("get_account", fi)
  check("meeting the interest restores good standing", acc.arrears == false and near(acc.balance, 100 - deep * 0.015, 0.02), f(acc.balance))
  local repaid = call("repay", fi, 1e9)
  check("repaying takes what the balance allows", near(repaid, acc.balance) and call("get_balance", fi) == 0 and near(call("get_account", fi).loan, deep - repaid))
  reset_balance(fi, call("get_account", fi).loan)
  call("repay", fi, 1e9)
  check("a loan can be cleared in full", call("get_account", fi).loan == 0 and call("get_balance", fi) == 0)
  -- unpaid land tax goes on the loan
  reset_balance(storage.a, 0)
  call("collect_tax")
  acc = call("get_account", storage.a)
  check("unpaid land tax goes on the loan", acc.loan == 2.5 and acc.arrears == true)
  reset_balance(storage.a, 2.5); call("repay", storage.a, 2.5)
  check("clearing the loan clears the arrears", call("get_account", storage.a).loan == 0 and call("get_account", storage.a).arrears == false)
end

-- Freight depots ---------------------------------------------------------------------------------

local function store_checks()
  local surf = game.surfaces[1]
  local a, e = storage.a, storage.e
  local a0, e0 = call("get_balance", a), call("get_balance", e)
  local function bal(fi) return call("get_balance", fi) end
  local claim = call("get_claims")[5]   -- Erin's
  local rx, ry = odd(claim.centre.x - 12), odd(claim.centre.y + 14)
  local pos = {x = rx + 0.5, y = ry + 5.5}
  check("a freight depot may only be built on your own land", call("can_build", e, pos, "gr-depot", "container") == true
    and call("can_build", a, pos, "gr-depot", "container") == false and call("can_build", e, RANGE, "gr-depot", "container") == false)
  local depot = surf.create_entity{name = "gr-depot", position = pos, force = game.forces[e], raise_built = true}
  local d = call("get_depot", depot)
  check("a depot with no station can't be called at", d ~= nil and d.owner == e and d.station == nil)
  surf.create_entity{name = "straight-rail", position = {rx, ry}, direction = defines.direction.east, force = game.forces[e]}
  -- (built as a player builds it, with the event: the mod looks for a store's station again when one is built)
  local stop = surf.create_entity{name = "train-stop", position = {rx, ry + 2}, direction = defines.direction.east, force = game.forces[e], raise_built = true}
  stop.backer_name = "Erin's Store"
  d = call("get_depot", depot)
  check("its company's nearest station serves it", d.station_name == "Erin's Store" and call("market_of_stop", stop) == d.key, tostring(d.station_name))
  depot.insert{name = "coal", count = 100}
  local _, _, w0 = call("market_buy", a, d.key, "coal", 10)
  check("nothing is for sale until a price is set", w0 == "not-sold")
  call("set_price", depot, "coal", "sell", 2)
  reset_balance(a, 100); reset_balance(e, 0)
  local n, cost = call("market_buy", a, d.key, "coal", 30)
  check("another company buys from the depot at its price", n == 30 and cost == 60 and depot.get_item_count("coal") == 70 and bal(a) == 40 and bal(e) == 60)
  local n2, _, why2 = call("market_buy", a, d.key, "coal", 10, 1.5)
  check("a buyer's price limit holds at a depot", n2 == 0 and why2 == "price")
  local n3, _, why3 = call("market_buy", a, d.key, "coal", 100)
  check("a depot sells nothing on credit", n3 == 20 and why3 == "no-money" and bal(a) == 0, tostring(n3) .. " " .. tostring(why3))
  local _, _, why4 = call("market_buy", e, d.key, "coal", 5)
  check("a company can't trade with its own depot", why4 == "own-depot")
  call("set_price", depot, "gr-lumber", "buy", 5); call("set_price", depot, "gr-lumber", "want", 50)
  reset_balance(e, 1000)
  local s1, rev, why5 = call("market_sell", a, d.key, "gr-lumber", 80)
  check("the depot buys up to what its owner asked for", s1 == 50 and rev == 250 and why5 == "depot-full" and depot.get_item_count("gr-lumber") == 50 and bal(e) == 750 and bal(a) == 250)
  call("set_price", depot, "gr-lumber", "want", 200)
  reset_balance(e, 12)
  local s2, _, why6 = call("market_sell", a, d.key, "gr-lumber", 10)
  check("the depot can't buy more than its owner can pay for", s2 == 2 and why6 == "no-treasury" and bal(e) == 2, tostring(s2) .. " " .. tostring(why6))
  local _, _, why7 = call("market_sell", a, d.key, "gr-lumber", 10, 6)
  check("a seller's price limit holds at a depot", why7 == "price")
  d = call("get_depot", depot)
  check("the depot keeps its books", d.sold == 100 and d.bought == 260, f(d.sold) .. " sold, " .. f(d.bought) .. " bought")
  -- sliding prices: 50 coal in the depot, listed at $2 to sell and $1 to buy
  call("set_price", depot, "coal", "buy", 1)
  local ask0, bid0 = call("market_prices", d.key, "coal")
  call("set_price", depot, "coal", "slide", true)
  local ask1 = call("market_prices", d.key, "coal")
  check("a sliding price does nothing without an amount to aim for", ask0 == 2 and bid0 == 1 and ask1 == 2 and depot.get_item_count("coal") == 50)
  call("set_price", depot, "coal", "want", 100)
  local ask2, bid2 = call("market_prices", d.key, "coal")
  check("a sliding price rises as the depot empties", near(ask2, 2 * 2 ^ 0.6, 0.006) and near(bid2, (100 / 51) ^ 0.6, 0.006), f(ask2) .. " " .. f(bid2))
  reset_balance(a, 1000); reset_balance(e, 1000)
  local nb, cb = call("market_buy", a, d.key, "coal", 10)
  check("each unit bought moves a sliding price", nb == 10 and cb > 10 * ask2 + 0.5 and cb < 10 * 2 * (100 / 41) ^ 0.6, f(cb))
  local ns, rs = call("market_sell", a, d.key, "coal", 10)
  check("buying from a depot and selling straight back loses money", ns == 10 and rs < cb / 1.5 and bal(a) < 1000 and depot.get_item_count("coal") == 50,
    "paid " .. f(cb) .. ", got " .. f(rs))
  depot.insert{name = "coal", count = 50}
  local ask3, bid3 = call("market_prices", d.key, "coal")
  depot.insert{name = "coal", count = 900}
  local ask4 = call("market_prices", d.key, "coal")
  check("a sliding price is as listed at the amount aimed for, and falls no lower than a town's would", ask3 == 2 and near(bid3, (100 / 101) ^ 0.6, 0.006)
    and ask4 == 0.8, f(ask3) .. " " .. f(bid3) .. " " .. f(ask4))
  depot.remove_item{name = "coal", count = 999}
  local ask5 = call("market_prices", d.key, "coal")
  call("set_price", depot, "coal", "slide", false)
  check("and rises no higher; unticking it restores the listed price", ask5 == 6 and call("market_prices", d.key, "coal") == 2, f(ask5))
  call("set_price", depot, "coal", "buy", nil); call("set_price", depot, "coal", "want", nil)
  -- nothing for nothing
  call("set_price", depot, "iron-plate", "sell", 0)
  check("a price of nothing is no price", call("get_depot", depot).prices["iron-plate"] == nil)
  depot.insert{name = "iron-plate", count = 100}
  call("set_price", depot, "iron-plate", "sell", 0.01); call("set_price", depot, "iron-plate", "buy", 0.01)
  call("set_price", depot, "iron-plate", "want", 1); call("set_price", depot, "iron-plate", "slide", true)
  local cent_ask, cent_bid = call("market_prices", call("get_depot", depot).key, "iron-plate")
  check("a sliding price never slides below a cent", cent_ask == 0.01 and cent_bid == 0.01, f(cent_ask) .. " " .. f(cent_bid))
  for _, field in ipairs({"sell", "buy", "want", "slide"}) do call("set_price", depot, "iron-plate", field, nil) end
  depot.remove_item{name = "iron-plate", count = 100}
  -- a depot that changes hands starts with a clean price list
  local n_before = #call("get_depot", depot).goods
  depot.force = game.forces[a]
  local handed = call("get_depot", depot)
  check("a depot that changes hands loses its old price list", n_before > 0 and handed.owner == a and #handed.goods == 0 and handed.sold == 0)
  depot.force = game.forces[e]
  call("set_price", depot, "coal", "sell", 2)
  call("set_price", depot, "gr-lumber", "buy", 5); call("set_price", depot, "gr-lumber", "want", 200)
  d = call("get_depot", depot)
  call("set_price", depot, "coal", "sell", nil)
  local _, _, why8 = call("market_buy", a, d.key, "coal", 1)
  check("clearing a price takes the good off sale", why8 == "not-sold" and #call("get_depot", depot).goods == 1)
  check("only goods on the list can be priced", call("set_price", depot, "locomotive-nonsense", "sell", 1) == false and call("set_price", depot, "coal", "sell", -1) == false)
  depot.destroy{raise_destroy = true}
  local _, _, why9 = call("market_buy", a, d.key, "gr-lumber", 1)
  check("a depot that is taken down stops trading", why9 == "gone", tostring(why9))
  stop.destroy()
  reset_balance(a, a0); reset_balance(e, e0)
end

-- Trains --------------------------------------------------------------------------------------

-- Industry: timber parcels, the logging camp, the sawmill and the smithy -----------------------

local function parcel_named(id)
  for _, p in ipairs(call("get_parcels")) do
    if p.id == id then return p end
  end
end
local function parcel_area(p) return {{p.centre.x - p.half, p.centre.y - p.half}, {p.centre.x + p.half, p.centre.y + p.half}} end

local function industry_setup()
  local surf = game.surfaces[1]
  local a, b = storage.a, storage.b
  local fa, fb = game.forces[a], game.forces[b]
  local a0, b0 = call("get_balance", a), call("get_balance", b)
  reset_balance(a, 5000); reset_balance(b, 5000)
  local tr, cal = parcel_named("truckee"), parcel_named("calaveras")
  local spot = {x = tr.centre.x - 3, y = tr.centre.y - 3}
  check("a logging camp is refused on a timber parcel that isn't yours, and on the open range",
    call("can_build", a, spot, "gr-logging-camp", "assembling-machine") == false and call("can_build", a, RANGE, "gr-logging-camp", "assembling-machine") == false)
  check("a timber parcel is sold like any other", call("buy_parcel", a, "truckee") == true and call("buy_parcel", b, "calaveras") == true
    and call("can_build", a, spot, "gr-logging-camp", "assembling-machine") == true and call("can_build", b, spot, "gr-logging-camp", "assembling-machine") == false)
  reset_balance(a, a0); reset_balance(b, b0)   -- the other tests count on what these two hold
  -- whose timber it is
  local function fell(force_index, parcel)
    local tree = surf.find_entities_filtered{area = parcel_area(parcel), type = "tree", limit = 1}[1]
    local buffer = game.create_inventory(2)
    buffer.insert{name = "wood", count = 4}
    local undone = call("guard_timber", force_index, tree, buffer)
    local wood = buffer.get_item_count("wood")
    buffer.destroy()
    tree.destroy()   -- as the game does once the event is over
    return undone, wood, surf.count_entities_filtered{area = parcel_area(parcel), type = "tree"}
  end
  local undone, wood, left = fell(b, tr)
  check("a rival who fells a tree on your timber parcel gets nothing, and the tree is put back", undone == true and wood == 0 and left == 220, tostring(undone) .. ", " .. wood .. " wood, " .. left .. " trees")
  local mog = parcel_named("mogollon")
  undone, wood, left = fell(a, mog)
  check("nobody fells the timber on a parcel that is still for sale", undone == true and wood == 0 and left == 220)
  undone, wood, left = fell(a, tr)
  check("the owner may fell their own by hand", undone == false and wood == 4 and left == 219)
  local lone = surf.create_entity{name = "tree-01", position = {RANGE.x + 6, RANGE.y + 6}}
  check("trees on the open range are anyone's", call("guard_timber", b, lone, nil) == false)
  lone.destroy()
  local claim
  for _, cl in ipairs(call("get_claims")) do
    if cl.force_index == a then claim = cl end
  end
  local at_home = surf.create_entity{name = "tree-01", position = {claim.centre.x - claim.half + 2.5, claim.centre.y + claim.half - 2.5}}
  check("a tree on your claim is yours and no rival's", at_home ~= nil and call("guard_timber", b, at_home, nil) == true and call("guard_timber", a, at_home, nil) == false)
  for _, t in pairs(surf.find_entities_filtered{position = at_home.position, radius = 0.5, type = "tree"}) do t.destroy() end

  -- Alice's works, in the clearing in the middle of her parcel
  local c = tr.centre
  local camp = surf.create_entity{name = "gr-logging-camp", position = {c.x - 3, c.y - 3}, force = fa, raise_built = true}
  local unfed = surf.create_entity{name = "gr-logging-camp", position = {c.x - 3, c.y + 3}, force = fa, raise_built = true}
  local mill = surf.create_entity{name = "gr-sawmill", position = {c.x + 2.5, c.y - 2.5}, force = fa, raise_built = true}
  local forge = surf.create_entity{name = "gr-smithy", position = {c.x + 2.5, c.y + 2.5}, force = fa, raise_built = true}
  check("the works can be set down in the clearing", camp ~= nil and unfed ~= nil and mill ~= nil and forge ~= nil and call("camp_timber", camp) == 219)
  local fed = camp.insert{name = "gr-tools", count = 1}
  mill.insert{name = "coal", count = 5}; mill.insert{name = "wood", count = 20}
  local fixed = mill.get_recipe() and mill.get_recipe().name
  forge.set_recipe("gr-rail")
  local rails_ok = forge.get_recipe() and forge.get_recipe().name == "gr-rail"
  forge.set_recipe("gr-conveyor")
  local belts_ok = forge.get_recipe() and forge.get_recipe().name == "gr-conveyor" and forge.get_recipe().products[1].name == "transport-belt"
    and forge.get_recipe().products[1].amount == 4
  forge.set_recipe("gr-tools")
  forge.insert{name = "coal", count = 5}; forge.insert{name = "iron-plate", count = 4}; forge.insert{name = "gr-lumber", count = 2}
  check("a camp takes tools, a sawmill saws, and a smithy can be set to tools, rails or conveyor belts", fed == 1 and fixed == "gr-lumber" and rails_ok and belts_ok
    and forge.get_recipe().name == "gr-tools",
    fed .. " tools taken, sawmill makes " .. tostring(fixed))
  local camp_fuel, engine_fuel = prototypes.entity["gr-logging-camp"].burner_prototype.fuel_categories, prototypes.entity["locomotive"].burner_prototype.fuel_categories
  -- wood burns in whatever stands still, at half the heat of coal, and never in an engine
  local burns = {}
  for _, name in ipairs({"stone-furnace", "burner-mining-drill", "burner-inserter", "gr-sawmill", "gr-smithy"}) do
    local kinds = prototypes.entity[name].burner_prototype.fuel_categories
    if not (kinds["gr-wood"] and kinds["chemical"]) then burns[#burns + 1] = name end
  end
  local spot = surf.find_non_colliding_position("stone-furnace", c, 40, 1)
  local hearth = spot and surf.create_entity{name = "stone-furnace", position = spot, force = fa}
  local stoked = hearth and hearth.get_fuel_inventory().insert{name = "wood", count = 5} or -1
  if hearth then hearth.destroy() end
  check("wood burns in a furnace, a drill, an inserter, a sawmill and a smithy, at half the heat of coal", #burns == 0 and stoked == 5
    and near(prototypes.item["wood"].fuel_value, 2e6) and near(prototypes.item["coal"].fuel_value, 4e6), table.concat(burns, " ") .. " stoked " .. tostring(stoked))
  check("and not in an engine's firebox, nor in a logging camp", not engine_fuel["gr-wood"] and engine_fuel["chemical"] == true and not camp_fuel["gr-wood"])
  check("tools are no use in a firebox, nor coal in a camp", camp_fuel["gr-tools"] == true and not camp_fuel["chemical"] and not engine_fuel["gr-tools"])
  -- Bob's parcel has been felled bare
  for _, tree in pairs(surf.find_entities_filtered{area = parcel_area(cal), type = "tree"}) do tree.destroy() end
  local bare = surf.create_entity{name = "gr-logging-camp", position = {cal.centre.x, cal.centre.y}, force = fb, raise_built = true}
  bare.insert{name = "gr-tools", count = 1}
  storage.works = {camp = camp, unfed = unfed, mill = mill, forge = forge, bare = bare, tick = game.tick}
end

-- A conveyor at work, out on the range where nothing else is (set down by the test, which no
-- rule stops). Ore put on at one end is carried along and taken off by the company's inserter.
-- A second run ends beside a rival's inserter, as it could where two parcels touch.
local function conveyor_setup()
  local surf = game.surfaces[1]
  local x, y = RANGE.x + 30.5, RANGE.y + 30.5
  for _, e in pairs(surf.find_entities_filtered{area = {{x - 3, y - 3}, {x + 9, y + 12}}, type = {"tree", "simple-entity", "cliff"}}) do e.destroy() end
  local function run_to(y0, taker)
    local fa = game.forces[storage.a]
    local run = {}
    for i = 0, 5 do run[#run + 1] = surf.create_entity{name = "transport-belt", position = {x + i, y0}, direction = defines.direction.east, force = fa} end
    local arm
    for _, dir in ipairs({defines.direction.north, defines.direction.south}) do
      arm = surf.create_entity{name = "burner-inserter", position = {x + 5, y0 + 1}, direction = dir, force = taker}
      if arm and arm.pickup_position.y < arm.position.y then break end
      if arm then arm.destroy(); arm = nil end
    end
    local box = arm and surf.create_entity{name = "wooden-chest", position = {x + 5, y0 + 2}, force = taker}
    if arm then arm.get_fuel_inventory().insert{name = "coal", count = 2} end
    local put = 0
    for _, at in ipairs({0.1, 0.4, 0.7}) do
      for lane = 1, 2 do
        if run[1].get_transport_line(lane).insert_at(at, {name = "gr-gold-ore", count = 1}) then put = put + 1 end
      end
    end
    return {run = run, arm = arm, box = box, put = put}
  end
  storage.conveyor = {own = run_to(y, game.forces[storage.a]), rival = run_to(y + 6, game.forces[storage.b])}
end

local function conveyor_checks()
  local own, rival = storage.conveyor.own, storage.conveyor.rival
  local function riding(c)
    local n = 0
    for _, e in ipairs(c.run) do n = n + e.get_item_count("gr-gold-ore") end
    return n
  end
  local boxed = own.box and own.box.valid and own.box.get_item_count("gr-gold-ore") or -1
  check("a conveyor carries ore along, and the company's inserter takes it off at the far end",
    own.put == 6 and own.run[1].get_item_count("gr-gold-ore") == 0 and boxed == 6, tostring(own.put) .. " put on, " .. tostring(boxed) .. " in the crate")
  local theirs = rival.box and rival.box.valid and rival.box.get_item_count("gr-gold-ore") or -1
  local held = rival.arm and rival.arm.valid and rival.arm.held_stack.valid_for_read and rival.arm.held_stack.count or 0
  check("a rival's inserter takes nothing off a company's conveyor", rival.put == 6 and theirs == 0 and held == 0 and riding(rival) == 6
    and rival.run[6].get_item_count("gr-gold-ore") > 0, tostring(theirs) .. " in the rival's crate, " .. tostring(riding(rival)) .. " still riding")
  for _, c in ipairs({own, rival}) do
    for _, e in ipairs(c.run) do if e.valid then e.destroy() end end
    if c.arm and c.arm.valid then c.arm.destroy() end
    if c.box and c.box.valid then c.box.destroy() end
  end
end

local function industry_checks()
  local surf = game.surfaces[1]
  local w = storage.works
  local a, b = storage.a, storage.b
  local tr, cal = parcel_named("truckee"), parcel_named("calaveras")
  local wood = w.camp.get_output_inventory().get_item_count("wood")
  local left = surf.count_entities_filtered{area = parcel_area(tr), type = "tree"}
  check("a logging camp turns out 20 wood every half minute, and a tree comes down for each load", wood == 40 and left == 217 and w.camp.products_finished == 2,
    wood .. " wood, " .. left .. " trees left, " .. w.camp.products_finished .. " loads")
  check("it wears out its tools as it goes", w.camp.get_fuel_inventory().is_empty() and w.camp.burner.remaining_burning_fuel > 0 and w.camp.burner.remaining_burning_fuel < 3e6)
  check("a camp with no tools fells nothing", w.unfed.products_finished == 0)
  check("a sawmill saws two wood into one lumber", w.mill.get_output_inventory().get_item_count("gr-lumber") == 10 and w.mill.get_item_count("wood") == 0,
    w.mill.get_output_inventory().get_item_count("gr-lumber") .. " lumber")
  check("a smithy forges tools from iron plate and lumber", w.forge.get_output_inventory().get_item_count("gr-tools") == 2 and w.forge.get_item_count("iron-plate") == 0,
    w.forge.get_output_inventory().get_item_count("gr-tools") .. " tools")
  -- no timber, no work
  check("a camp on felled land stands idle", w.bare.active == false and w.bare.products_finished == 0 and w.bare.custom_status ~= nil
    and w.bare.get_fuel_inventory().get_item_count("gr-tools") == 1)
  local sapling = surf.create_entity{name = "tree-01", position = {cal.centre.x + 8, cal.centre.y + 8}}
  call("update_camps")
  check("and goes back to work when there is timber again", w.bare.active == true and w.bare.custom_status == nil)
  sapling.destroy()
  call("update_camps")
  -- more camps than trees: only as many work as there are trees, so the last tree is one load
  local extra = {}
  for i = 1, 3 do
    extra[i] = surf.create_entity{name = "gr-logging-camp", position = {cal.centre.x - 4 + i * 2.5, cal.centre.y + 3}, force = game.forces[b], raise_built = true}
  end
  local two = {surf.create_entity{name = "tree-01", position = {cal.centre.x + 8, cal.centre.y + 8}}, surf.create_entity{name = "tree-02", position = {cal.centre.x - 8, cal.centre.y + 8}}}
  call("update_camps")
  local working = 0
  for _, e in pairs({w.bare, extra[1], extra[2], extra[3]}) do
    if not e.disabled_by_script then working = working + 1 end
  end
  check("a stand never has more camps at work than trees left", working == 2 and w.bare.disabled_by_script == false and extra[3].disabled_by_script == true, working .. " of 4 working on 2 trees")
  for _, t in pairs(two) do t.destroy() end
  for _, e in pairs(extra) do e.destroy() end
  call("update_camps")
  -- a camp lifted the moment a load comes out still costs its tree
  local trees0 = surf.count_entities_filtered{area = parcel_area(tr), type = "tree"}
  local lifted = surf.create_entity{name = "gr-logging-camp", position = {tr.centre.x - 3, tr.centre.y + 3}, force = game.forces[a], raise_built = true}
  local wood_before = lifted.get_output_inventory().get_item_count("wood")
  lifted.products_finished = 1   -- as if a load had just come out, before the once-a-second count
  call("camp_removed", lifted)
  check("a camp picked up just as a load comes out still fells the tree for it", wood_before == 0
    and surf.count_entities_filtered{area = parcel_area(tr), type = "tree"} == trees0 - 1, trees0 .. " trees before")
  lifted.destroy()

  -- a felled parcel is still its holder's
  w.bare.destroy()
  check("a timber parcel that is felled and cleared stays its holder's", call("zone", cal.centre) == "parcel" and parcel_named("calaveras").owner == storage.b)

  -- a parcel that a later version of the mod adds to a game already running
  local mog = parcel_named("mogollon")
  call("forget_parcel", "mogollon")
  local added = call("add_missing_parcels")
  local again = parcel_named("mogollon")
  check("land added by a new version is laid out in a running game", #added == 1 and added[1] == "mogollon" and again ~= nil
    and again.centre.x == mog.centre.x and surf.count_entities_filtered{area = parcel_area(again), type = "tree"} == 220, #added .. " added")
  call("forget_parcel", "mogollon")
  local rail = surf.create_entity{name = "straight-rail", position = {odd(mog.centre.x), odd(mog.centre.y)}, direction = defines.direction.east, force = game.forces[a]}
  added = call("add_missing_parcels")
  check("but not on top of what a company has built", rail ~= nil and #added == 0 and call("zone", mog.centre) == "range")
  rail.destroy()
  call("add_missing_parcels")

  -- Alice hands her parcel back, so that the other tests find her as they expect her
  for _, e in pairs({w.camp, w.unfed, w.mill, w.forge}) do e.destroy() end
  local a1 = call("get_balance", a)
  check("a timber parcel can be handed back once it is cleared", call("sell_parcel", a, "truckee") == true and near(call("get_balance", a) - a1, 125))
  reset_balance(a, a1)
end

-- Cars ------------------------------------------------------------------------------------------

local FIELD = {x = 1, y = -301}   -- an empty stretch of open range for the train tests

local function line(surf, y, x1, x2, owner_of)
  for x = x1, x2, 2 do surf.create_entity{name = "straight-rail", position = {x, y}, direction = defines.direction.east, force = owner_of(x)} end
end

local function stops(surf, y, xw, xe, name, force)
  local w = surf.create_entity{name = "train-stop", position = {xw, y - 2}, direction = defines.direction.west, force = force}
  local e = surf.create_entity{name = "train-stop", position = {xe, y + 2}, direction = defines.direction.east, force = force}
  w.backer_name = name .. " West"; e.backer_name = name .. " East"
end

local function train(surf, y, x, force, name, middle, coal, wait, engine)
  local la = surf.create_entity{name = "locomotive", position = {x, y}, direction = defines.direction.east, force = force, raise_built = true}
  local mid, lb
  if middle then
    mid = surf.create_entity{name = middle, position = {x - 7, y}, direction = defines.direction.east, force = force, raise_built = true}
    lb = surf.create_entity{name = engine or "locomotive", position = {x - 14, y}, direction = defines.direction.west, force = force, raise_built = true}
  else
    lb = surf.create_entity{name = engine or "locomotive", position = {x - 7, y}, direction = defines.direction.west, force = force, raise_built = true}
  end
  la.insert{name = "coal", count = coal or 30}; lb.insert{name = "coal", count = coal or 30}
  local tr = la.train
  tr.schedule = {current = 1, records = {
    {station = name .. " East", wait_conditions = {{type = "time", ticks = wait or 120}}},
    {station = name .. " West", wait_conditions = {{type = "time", ticks = wait or 120}}},
  }}
  tr.manual_mode = false
  return {la = la, lb = lb, mid = mid}
end

-- A turtle for laying track, as the mod's own station builder does.
local function rail_end(rail, heading)
  for _, d in pairs({defines.rail_direction.front, defines.rail_direction.back}) do
    local re = rail.get_rail_end(d)
    if re.location.direction == heading then return re end
  end
end

local function extend(surf, re, turn, force)
  local cur = re.location.direction
  local cd = defines.rail_connection_direction
  for _, x in pairs(re.get_rail_extensions("rail")) do
    if (x.goal.direction - cur) % 16 == turn % 16 then
      local e = surf.create_entity{name = x.name, position = x.position, direction = x.direction, force = force}
      re.move_forward(turn == 0 and cd.straight or (turn < 0 and cd.left or cd.right))
      return e
    end
  end
end

-- From the end of one of a town's ways out: a quarter turn, 9 straight with a stop and another
-- quarter turn the same way, which lands on the way in at the other end of the same face of
-- town: out by one port and in by the other. `turn` is 1 for turns to the right, -1 for the
-- left. Returns the middle rail of the 9.
local function leg(surf, re, force, stopname)
  local middle
  for i = 1, 9 do
    local rail = extend(surf, re, 0, force)
    if i == 5 then middle = rail end
    if i == 8 then
      local p, d = rail.position, re.location.direction
      local stop = surf.create_entity{name = "train-stop", position = {p.x + ((d == defines.direction.south) and -2 or 2), p.y}, direction = d, force = force}
      stop.backer_name = stopname
    end
  end
  return middle
end

local function loop(surf, x, y, heading, turn, force, stopname)
  local re
  for _, rail in pairs(surf.find_entities_filtered{type = "straight-rail", position = {x, y}}) do re = re or rail_end(rail, heading) end
  for _ = 1, 4 do extend(surf, re, turn, force) end
  local last = leg(surf, re, force, stopname)
  for _ = 1, 4 do extend(surf, re, turn, force) end
  return last
end

-- From the end of a way out, round and back to the way in beside it, four tiles to one side:
-- a quarter turn away from the way in, 7 straight, two quarter turns back, 9 straight with a
-- stop, a third quarter turn, and 13 straight. One port, in and out. `turn` is the way of the
-- three turns back. Returns the middle rail of the 9.
local function balloon(surf, x, y, heading, turn, force, stopname)
  local re
  for _, rail in pairs(surf.find_entities_filtered{type = "straight-rail", position = {x, y}}) do re = re or rail_end(rail, heading) end
  for _ = 1, 4 do extend(surf, re, -turn, force) end
  for _ = 1, 7 do extend(surf, re, 0, force) end
  for _ = 1, 8 do extend(surf, re, turn, force) end
  local last = leg(surf, re, force, stopname)
  for _ = 1, 4 do extend(surf, re, turn, force) end
  for _ = 1, 13 do extend(surf, re, 0, force) end
  return last
end

local function loop_train(surf, rail, force, dir, town, home)
  local pos = rail.position
  local la = surf.create_entity{name = "locomotive", position = pos, direction = dir, force = force, raise_built = true}
  local mid = surf.create_entity{name = "cargo-wagon", position = {pos.x, pos.y + ((dir == defines.direction.south) and -7 or 7)}, direction = dir, force = force, raise_built = true}
  la.insert{name = "coal", count = 50}
  call("set_water", la, 1e7)
  la.train.schedule = {current = 1, records = {
    {station = town, wait_conditions = {{type = "time", ticks = 3600}}},
    {station = home, wait_conditions = {{type = "time", ticks = 120}}},
  }}
  la.train.manual_mode = false
  return {la = la, mid = mid}
end

local function train_setup()
  local surf = game.surfaces[1]
  local a, b, d = game.forces[storage.a], game.forces[storage.b], game.forces[storage.d]
  surf.request_to_generate_chunks({FIELD.x, FIELD.y + 30}, 5); surf.force_generate_chunk_requests()
  local area = {{-130, FIELD.y - 20}, {130, FIELD.y + 80}}
  for _, e in pairs(surf.find_entities(area)) do if e.valid then e.destroy() end end
  local tiles = {}
  for x = -130, 130 do for y = FIELD.y - 20, FIELD.y + 80 do tiles[#tiles + 1] = {name = "grass-1", position = {x, y}} end end
  surf.set_tiles(tiles)
  storage.t = {}

  -- tolls: Dave's train crosses 84 tiles of Bob's track on each pass
  local y = FIELD.y
  line(surf, y, -99, 99, function(x) return (x >= -41 and x <= 41) and b or d end)
  stops(surf, y, -95, 95, "Toll", d)
  storage.t.toll = train(surf, y, -70, d, "Toll")
  call("set_water", storage.t.toll.la, 1e7); call("set_water", storage.t.toll.lb, 1e7)
  reset_balance(storage.d, 100)

  -- water: an engine with 150 tiles of water
  y = FIELD.y + 20
  line(surf, y, -99, 99, function() return a end)
  stops(surf, y, -95, 95, "Water", a)
  storage.t.water = train(surf, y, -70, a, "Water")
  local w0, dry0, cap0 = call("get_water", storage.t.water.la)
  check("a new engine is registered with a full tank", w0 == 600 and dry0 == false and cap0 == 600)
  call("set_water", storage.t.water.la, 90); call("set_water", storage.t.water.lb, 90)
  storage.water = {phase = "running"}

  -- tender: engines with 2 coal each and a tender carrying 100
  y = FIELD.y + 40
  line(surf, y, -99, 99, function() return a end)
  stops(surf, y, -95, 95, "Tender", a)
  storage.t.tender = train(surf, y, -70, a, "Tender", "gr-tender", 2)
  storage.t.tender.mid.insert{name = "coal", count = 100}
  local _, _, cap = call("get_water", storage.t.tender.la)
  check("a tender adds water capacity, shared by the engines", cap == 600 + 1800 / 2, tostring(cap))
  call("set_water", storage.t.tender.la, 1e7); call("set_water", storage.t.tender.lb, 1e7)

  -- engine classes: an American and a Consolidation in one train cover the same ground
  y = FIELD.y + 74
  line(surf, y, -99, 99, function() return a end)
  stops(surf, y, -95, 95, "Thirst", a)
  storage.t.thirst = train(surf, y, -70, a, "Thirst", nil, nil, nil, "gr-consolidation")
  local specs = {}
  for _, name in ipairs({"gr-switcher", "locomotive", "gr-consolidation", "gr-mastodon"}) do
    local p = prototypes.entity[name]
    specs[#specs + 1] = name .. " " .. f(p.get_max_speed and p.get_max_speed() or p.speed or 0) .. " " .. f(p.weight)
  end
  local pe = prototypes.entity
  check("the engine classes differ in weight", pe["gr-switcher"].weight < pe["locomotive"].weight and pe["locomotive"].weight < pe["gr-consolidation"].weight
    and pe["gr-consolidation"].weight < pe["gr-mastodon"].weight, table.concat(specs, "; "))
  local _, _, cap_c = call("get_water", storage.t.thirst.lb)
  local w_c = call("get_water", storage.t.thirst.lb)
  check("each class has its own tank", cap_c == 800 and w_c == 800 and call("get_water", storage.t.thirst.la) == 600)
  local wagons = 0
  local slow = train(surf, y, 60, a, "Thirst", "cargo-wagon", nil, nil, "gr-switcher")
  for _, c in pairs(slow.la.train.carriages) do if c.type == "cargo-wagon" then wagons = wagons + 1 end end
  check("a train's top speed is the average of its engines', whatever it pulls",
    near(storage.t.thirst.la.train.max_forward_speed, 1.0, 0.001) and wagons == 1 and near(slow.la.train.max_forward_speed, (1.2 + 0.65) / 2, 0.001),
    f(storage.t.thirst.la.train.max_forward_speed) .. " and " .. f(slow.la.train.max_forward_speed))
  for _, c in pairs(slow.la.train.carriages) do c.destroy() end
  -- the tender is fuel, not freight
  local e1 = surf.create_entity{name = "locomotive", position = {60, y}, direction = defines.direction.east, force = a, raise_built = true}
  local tn = surf.create_entity{name = "gr-tender", position = {53, y}, direction = defines.direction.east, force = a, raise_built = true}
  local bx = surf.create_entity{name = "cargo-wagon", position = {46, y}, direction = defines.direction.east, force = a, raise_built = true}
  tn.insert{name = "coal", count = 100}; bx.insert{name = "coal", count = 50}
  local bal0 = call("get_balance", storage.a)
  reset_balance(storage.a, 500)
  call("set_order", storage.a, "scranton", "coal", {sell = true})
  local sold_any = call("train_trade", e1.train, storage.a, "scranton")
  check("a train never sells out of its tender", sold_any == true and #e1.train.carriages == 3 and tn.get_item_count("coal") == 100 and bx.get_item_count("coal") == 10,
    "tender " .. tn.get_item_count("coal") .. ", boxcar " .. bx.get_item_count("coal"))
  call("set_order", storage.a, "scranton", "coal", {sell = false, buy = true, buy_qty = 0})
  call("train_trade", e1.train, storage.a, "scranton")
  check("a buy order for coal fills the tender, even with no freight asked for", tn.get_item_count("coal") == 140 and bx.get_item_count("coal") == 10,
    "tender " .. tn.get_item_count("coal") .. ", boxcar " .. bx.get_item_count("coal"))
  call("set_order", storage.a, "scranton", "coal", {buy = false, buy_qty = 0})
  -- an order for everywhere, and how a town's own order stands against it
  call("set_order", storage.a, "everywhere", "coal", {sell = true})
  local o_all, is_all = call("order_at", storage.a, "scranton", "coal")
  local sold_all = call("train_trade", e1.train, storage.a, "scranton")
  check("an order for everywhere is followed in a town with no order of its own", o_all ~= nil and o_all.sell == true and is_all == true and sold_all == true
    and bx.get_item_count("coal") == 0 and tn.get_item_count("coal") == 140, "boxcar " .. bx.get_item_count("coal") .. ", tender " .. tn.get_item_count("coal"))
  bx.insert{name = "coal", count = 20}
  call("set_order", storage.a, "scranton", "coal", {skip = true})
  local o_skip = call("order_at", storage.a, "scranton", "coal")
  local traded_skip = call("train_trade", e1.train, storage.a, "scranton")
  check("but not where the town's order says not here", o_skip == nil and traded_skip == false and bx.get_item_count("coal") == 20, "boxcar " .. bx.get_item_count("coal"))
  call("set_order", storage.a, "scranton", "coal", {buy = true, buy_qty = 0})
  local o_own, is_all2 = call("order_at", storage.a, "scranton", "coal")
  call("train_trade", e1.train, storage.a, "scranton")
  check("and a town's own order comes first", o_own ~= nil and o_own.buy == true and is_all2 == false and tn.get_item_count("coal") == 180 and bx.get_item_count("coal") == 20,
    "tender " .. tn.get_item_count("coal") .. ", boxcar " .. bx.get_item_count("coal"))
  call("set_order", storage.a, "scranton", "coal", {buy = false, buy_qty = 0, skip = false})
  call("set_order", storage.a, "everywhere", "coal", {sell = false})
  check("with no order anywhere a train has no business", call("order_at", storage.a, "scranton", "coal") == nil and call("train_trade", e1.train, storage.a, "scranton") == false)
  -- one order that sells and buys: buy where the good is cheap, sell where it is dear
  local dyn = "cliff-explosives"
  local function dyn_on() return bx.get_item_count(dyn) end
  reset_balance(storage.a, 5000)
  call("add_treasury", "deadwood", 5000)
  local cheap, dear = call("get_town", "denver").goods[dyn], call("get_town", "deadwood").goods[dyn]
  local buy_max = cheap.ask + 4
  local sell_min = buy_max + 5
  call("set_order", storage.a, "everywhere", dyn, {sell = true, sell_min = sell_min, buy = true, buy_max = buy_max, buy_qty = 10})
  bx.insert{name = dyn, count = 2}
  local b1, v1 = call("train_trade", e1.train, storage.a, "denver", {})
  check("an order that sells and buys buys where the price is within its maximum", dear.bid > sell_min + 5 and b1 == true and dyn_on() == 10
    and v1.bought[dyn] == true and v1.sold[dyn] == nil,
    "ask " .. f(cheap.ask) .. ", bid there " .. f(dear.bid) .. ", limits " .. f(buy_max) .. " and " .. f(sell_min) .. ", traded " .. tostring(b1) .. ", carries " .. dyn_on())
  check("and has no more business there once it carries what was asked for", call("train_trade", e1.train, storage.a, "denver", v1) == false and dyn_on() == 10, "carries " .. dyn_on())
  local b2, v2 = call("train_trade", e1.train, storage.a, "deadwood", {})
  check("and sells where the price meets its minimum", b2 == true and dyn_on() == 0 and v2.sold[dyn] == true and v2.bought[dyn] == nil,
    "traded " .. tostring(b2) .. ", carries " .. dyn_on() .. ", bid now " .. f(call("get_town", "deadwood").goods[dyn].bid))
  check("and does not buy it back there", call("train_trade", e1.train, storage.a, "deadwood", v2) == false and dyn_on() == 0, "carries " .. dyn_on())
  -- with no limits at all, the same crates must not go back and forth at one stop
  call("set_order", storage.a, "everywhere", dyn, {sell_min = false, buy_max = false})
  bx.insert{name = dyn, count = 6}
  local c1, w1 = call("train_trade", e1.train, storage.a, "denver", {})
  local sold_first = dyn_on()
  local c2 = call("train_trade", e1.train, storage.a, "denver", w1)
  check("an order with no limits sells what the train brought and does not buy it back at that stop", c1 == true and sold_first == 0 and c2 == false and dyn_on() == 0,
    "after one round " .. sold_first .. ", after two " .. dyn_on() .. ", second round traded " .. tostring(c2))
  local c3, w3 = call("train_trade", e1.train, storage.a, "denver", {})
  local c4 = call("train_trade", e1.train, storage.a, "denver", w3)
  check("and what it buys at a stop it does not sell there", c3 == true and c4 == false and dyn_on() == 10, "carries " .. dyn_on() .. ", second round traded " .. tostring(c4))
  -- coal: selling freight doesn't stop the tender being filled, and filling it doesn't stop the selling
  bx.remove_item{name = dyn, count = 10}
  call("set_order", storage.a, "everywhere", dyn, {sell = false, buy = false, buy_qty = 0})
  local coal_box, coal_tender = bx.get_item_count("coal"), tn.get_item_count("coal")
  call("set_order", storage.a, "scranton", "coal", {sell = true, buy = true, buy_qty = 0})
  local k1, x1 = call("train_trade", e1.train, storage.a, "scranton", {})
  local box1, tender1 = bx.get_item_count("coal"), tn.get_item_count("coal")
  bx.insert{name = "coal", count = 15}
  call("train_trade", e1.train, storage.a, "scranton", x1)
  check("a coal order that sells and buys sells the freight and fills the tender, round after round", k1 == true and coal_box == 20 and box1 == 0
    and tender1 == coal_tender + 40 and x1.sold["coal"] == true and x1.bought["coal"] == nil
    and bx.get_item_count("coal") == 0 and tn.get_item_count("coal") == coal_tender + 80,
    "boxcar " .. coal_box .. ", " .. box1 .. ", " .. bx.get_item_count("coal") .. "; tender " .. coal_tender .. ", " .. tender1 .. ", " .. tn.get_item_count("coal"))
  call("set_order", storage.a, "scranton", "coal", {sell = false, buy = false, buy_qty = 0})
  reset_balance(storage.a, bal0)
  -- picking an engine up doesn't fill its tank
  call("set_water", e1, 123)
  call("engine_mined", e1)
  for _, c in pairs({e1, tn, bx}) do c.destroy() end
  local e2 = surf.create_entity{name = "locomotive", position = {60, y}, direction = defines.direction.east, force = a, raise_built = true}
  local e3 = surf.create_entity{name = "locomotive", position = {40, y}, direction = defines.direction.east, force = a, raise_built = true}
  check("an engine picked up and set down again has the water it had", call("get_water", e2) == 123 and call("get_water", e3) == 600,
    f(call("get_water", e2)) .. " " .. f(call("get_water", e3)))
  e2.destroy(); e3.destroy()
  -- engines and cars are set down on your own track
  local own = surf.create_entity{name = "cargo-wagon", position = {60, y}, direction = defines.direction.east, force = a}
  local stays = call("check_built", own)
  local theirs = surf.create_entity{name = "cargo-wagon", position = {21, FIELD.y}, direction = defines.direction.east, force = a}   -- Bob's track
  local goes = call("check_built", theirs)
  check("rolling stock can only be set down on your own track", stays == true and own.valid and goes == false and not theirs.valid)
  own.destroy()
  -- and so are signals and stations
  local function fitting(name, position, dir)
    local e = surf.create_entity{name = name, position = position, direction = dir, force = a}
    return e and call("check_built", e), e
  end
  -- where a signal goes beside the rail at x, on the line at yy
  local function signal_spot(x, yy)
    local rail = surf.find_entities_filtered{type = "straight-rail", position = {x, yy}}[1]
    return rail.get_rail_end(defines.rail_direction.front).out_signal_location, rail
  end
  local spot_own = signal_spot(31, y)
  local spot_theirs, their_rail = signal_spot(31, FIELD.y)
  local sig_own, so = fitting("rail-signal", spot_own.position, spot_own.direction)
  local attached = so and so.valid and #so.get_connected_rails() or 0
  local sig_theirs = fitting("rail-signal", spot_theirs.position, spot_theirs.direction)
  local chain_theirs = fitting("rail-chain-signal", spot_theirs.position, spot_theirs.direction)
  local stop_theirs = fitting("train-stop", {31, FIELD.y + 2}, defines.direction.east)
  local sig_free, sf = fitting("rail-signal", {30.5, y + 20.5}, defines.direction.east)   -- beside no track at all
  check("signals and stations can only go on your own track", sig_own == true and attached > 0 and sig_theirs == false and chain_theirs == false
    and stop_theirs == false and sig_free == true and their_rail.force.index == storage.b,
    tostring(sig_own) .. " (on " .. attached .. " rails) " .. tostring(sig_theirs) .. " " .. tostring(chain_theirs) .. " " .. tostring(stop_theirs) .. " " .. tostring(sig_free))
  if so and so.valid then so.destroy() end
  if sf and sf.valid then sf.destroy() end
  -- station names
  local s1 = surf.create_entity{name = "train-stop", position = {41, y + 2}, direction = defines.direction.east, force = a}
  s1.backer_name = "Denver"
  local town_name = call("name_taken", s1)
  s1.backer_name = "Thirst East"
  local own_name = call("name_taken", s1)
  s1.backer_name = "Toll East"   -- Dave's
  local rival_name = call("name_taken", s1)
  check("a station can't take a town's name or another company's", town_name == true and own_name == false and rival_name == true)
  s1.destroy()
  -- a claim is never staked over a company's track
  local spot
  for dx = 300, 3000, 50 do
    spot = {x = FIELD.x + dx, y = FIELD.y - 200}
    if call("claim_free", spot) then break end
  end
  surf.request_to_generate_chunks(spot, 2); surf.force_generate_chunk_requests()
  for _, old in pairs(surf.find_entities({{spot.x - 3, spot.y - 3}, {spot.x + 9, spot.y + 9}})) do if old.valid then old.destroy() end end
  local tiles2 = {}
  for xx = spot.x - 3, spot.x + 9 do for yy = spot.y - 3, spot.y + 9 do tiles2[#tiles2 + 1] = {name = "grass-1", position = {xx, yy}} end end
  surf.set_tiles(tiles2)
  local free0 = call("claim_free", spot)
  local rail = surf.create_entity{name = "straight-rail", position = {spot.x + 2, spot.y + 4}, direction = defines.direction.east, force = a}
  local free1 = rail and call("claim_free", spot)
  local last_resort = call("claim_free", spot, true)
  if rail then rail.destroy() end
  check("a claim is not staked over a company's track while there is anywhere else", free0 == true and free1 == false and last_resort == true and call("claim_free", spot) == true,
    tostring(free0) .. " " .. tostring(free1) .. " " .. tostring(last_resort))
  local ghost = surf.create_entity{name = "entity-ghost", inner_name = "straight-rail", position = {spot.x + 2, spot.y + 4}, direction = defines.direction.east, force = a}
  check("ghosts scattered over the gold field keep nobody out", ghost ~= nil and call("claim_free", spot) == true)
  if ghost and ghost.valid then ghost.destroy() end
  check("engines and boxcars can be painted", pe["locomotive"].allow_manual_color and pe["gr-mastodon"].allow_manual_color and pe["cargo-wagon"].allow_manual_color and pe["gr-tender"].allow_manual_color)

  -- store: Alice's train calls at Erin's freight depot, on Erin's track
  y = FIELD.y + 60
  local e = game.forces[storage.e]
  line(surf, y, -99, 99, function() return e end)
  stops(surf, y, -95, 95, "Store", e)
  local depot = surf.create_entity{name = "gr-depot", position = {95.5, y + 6.5}, force = e, raise_built = true}
  depot.insert{name = "coal", count = 100}
  call("set_price", depot, "coal", "sell", 2)
  call("set_price", depot, "gr-lumber", "buy", 5); call("set_price", depot, "gr-lumber", "want", 50)
  local key = call("get_depot", depot).key
  storage.t.store = train(surf, y, -70, a, "Store", "cargo-wagon")
  call("set_water", storage.t.store.la, 1e7); call("set_water", storage.t.store.lb, 1e7)
  storage.t.store.mid.insert{name = "gr-lumber", count = 60}
  call("set_order", storage.a, key, "gr-lumber", {sell = true, sell_min = 4})
  call("set_order", storage.a, key, "coal", {buy = true, buy_qty = 40, buy_max = 3})
  -- an order with no price limit is left alone at a store
  depot.insert{name = "iron-plate", count = 20}
  call("set_price", depot, "iron-plate", "sell", 1)
  call("set_order", storage.a, key, "iron-plate", {buy = true, buy_qty = 20})
  call("add_balance", storage.e, 1000)
  storage.store = {depot = depot, visits = 0, e0 = call("get_balance", storage.e)}

  -- station: Alice's train trades at Denver; Carol's train calls there too, from the other side
  local t = call("get_town", "denver")
  local cx, cy = t.position.x, t.position.y
  for _, box in pairs({{{cx + 58, cy - 30}, {cx + 76, cy + 30}}, {{cx - 104, cy - 28}, {cx - 58, cy + 26}}}) do
    for _, e in pairs(surf.find_entities(box)) do if e.valid then e.destroy() end end
    tiles = {}
    for x = box[1][1], box[2][1] do for yy = box[1][2], box[2][2] do tiles[#tiles + 1] = {name = "grass-1", position = {x, yy}} end end
    surf.set_tiles(tiles)
  end
  local c = game.forces[storage.c]
  -- Trains keep to the right: on the east face the way out of the south port is the southern track, and so on.
  local leg_a = loop(surf, cx + 56, cy + 22, defines.direction.east, -1, a, "Alice Home")      -- out by the east face's south port, back in by its north port
  local leg_c = balloon(surf, cx - 56, cy + 18, defines.direction.west, -1, c, "Carol Home")   -- out and back in by the one port at the south end of the west face
  local joined = surf.find_entities_filtered{type = "straight-rail", force = c, position = {cx - 58, cy + 22}}[1]
  check("a loop of company track joins the town's rail ends", leg_a ~= nil and leg_c ~= nil and joined ~= nil)
  storage.t.dock = loop_train(surf, leg_a, a, defines.direction.north, "Denver", "Alice Home")
  storage.t.rival = loop_train(surf, leg_c, c, defines.direction.south, "Denver", "Carol Home")
  storage.leg_a = leg_a
  storage.t.dock.mid.insert{name = "gr-gold-bar", count = 20}
  storage.t.dock.mid.insert{name = "gr-whiskey", count = 30}
  local fi = storage.a
  call("set_order", fi, "denver", "gr-gold-bar", {sell = true})
  call("set_order", fi, "denver", "gr-whiskey", {sell = true, sell_min = 30})
  call("set_order", fi, "denver", "rail", {buy = true, buy_qty = 150})
  call("set_order", fi, "denver", "landfill", {buy = true, buy_qty = 500, buy_max = 4})
  reset_balance(storage.c, 2)
  reset_balance(fi, 10)
  storage.dock = {visits = 0, rival_visits = 0, both = 0, centre = {x = cx, y = cy}, stop = t.stop}
end

function storage_stop_is_town(stop)
  return stop and stop.valid and stop.backer_name == "Denver"
end
-- The side trains keep to at the stations, and stations from before there were ports. A game
-- begun before the ports runs its stations clockwise, with trains keeping to the left, so
-- everything is turned that way first and turned back at the end.
local function station_turn_checks()
  local surf = game.surfaces[1]
  local ids = call("list_towns")
  local function all_ways()
    local wrong = {}
    for _, id in ipairs(ids) do
      local w = station_ways(id)
      if w then wrong[#wrong + 1] = id .. ": " .. w end
    end
    return wrong
  end
  local function all_signals() return surf.count_entities_filtered{force = "neutral", type = "rail-signal"} end
  local n0 = all_signals()
  local turned = call("turn_stations", "left")
  local wrong = all_ways()
  check("the stations can be turned round for trains that keep to the left", turned == true and call("station_hand") == "left" and #wrong == 0 and all_signals() == n0
    and call("turn_stations", "left") == false, table.concat(wrong, "; ") .. " " .. tostring(n0) .. " -> " .. tostring(all_signals()) .. " signals")

  -- A station from before the ports: Cheyenne's is stripped back to the loop, its four bays
  -- and its four short ways out, and Alice has a chest where one of the new tracks would go.
  local ch = call("get_town", "cheyenne").position
  local SIDES = {{1, 0, 0, -1}, {0, 1, 1, 0}, {-1, 0, 0, 1}, {0, -1, -1, 0}}   -- the way trains run along each side, and the way out of town across it
  local function along(p, s) return (p.x - ch.x) * s[1] + (p.y - ch.y) * s[2], (p.x - ch.x) * s[3] + (p.y - ch.y) * s[4] end
  local function old_track(p)
    if math.abs(p.x - ch.x) < 22.01 and math.abs(p.y - ch.y) < 22.01 then return true end
    for _, s in ipairs(SIDES) do
      local k, out = along(p, s)
      if math.abs(out - 22) < 0.01 and k > -57.01 and k < 29.01 then return true end
    end
    return false
  end
  local function old_signal(p)
    for _, s in ipairs(SIDES) do
      local k, out = along(p, s)
      if math.abs(out - 22) < 1.6 and ((k > -58 and k < -23) or (k > 23 and k < 27)) then return true end
    end
    return false
  end
  local reach = {{ch.x - 62, ch.y - 62}, {ch.x + 62, ch.y + 62}}
  local function track()
    return surf.count_entities_filtered{area = reach, force = "neutral", type = {"straight-rail", "curved-rail-a", "curved-rail-b"}},
      surf.count_entities_filtered{area = reach, force = "neutral", type = "rail-signal"}
  end
  local function open_at(dx, dy) return call("can_build", storage.a, {x = ch.x + dx, y = ch.y + dy}, "straight-rail", "straight-rail") end
  for _, e in pairs(surf.find_entities_filtered{area = reach, force = "neutral", type = "rail-signal"}) do
    if not old_signal(e.position) then e.destroy() end
  end
  for _, e in pairs(surf.find_entities_filtered{area = reach, force = "neutral", type = {"straight-rail", "curved-rail-a", "curved-rail-b"}}) do
    if not (old_track(e.get_rail_end(defines.rail_direction.front).location.position) and old_track(e.get_rail_end(defines.rail_direction.back).location.position)) then e.destroy() end
  end
  local r0, s0 = track()
  local chest = surf.create_entity{name = "wooden-chest", position = {ch.x + 40.5, ch.y - 17.5}, force = game.forces[storage.a]}
  local first = call("refit_stations", true)
  local r1, s1 = track()
  local got = call("get_town", "cheyenne").ports
  local open1 = open_at(44, -18) == true and open_at(44, -22) == false
  chest.destroy()
  local second = call("refit_stations", true)
  local r2, s2 = track()
  local third = call("refit_stations")
  check("an older game's stations are given their ports, but for where a company has built",
    r0 == 188 and s0 == 12 and first.laid == 11 and first.left == 1 and r1 == 364 - 15 and s1 == 32 - 2 and got.aft[2] == false and got.fore[2] == true and open1,
    tostring(r0) .. " rails and " .. tostring(s0) .. " signals before; " .. tostring(first.laid) .. " pieces laid, " .. tostring(first.left) .. " left; then " .. tostring(r1) .. " and " .. tostring(s1))
  check("and that port is laid once the ground is clear", second.laid == 1 and second.left == 0 and r2 == 364 and s2 == 32 and open_at(44, -18) == false
    and third.laid == 0 and third.left == 0 and call("get_town", "cheyenne").stop.valid,
    tostring(second.laid) .. " laid, " .. tostring(second.left) .. " left; " .. tostring(r2) .. " rails and " .. tostring(s2) .. " signals")


  local back = call("turn_stations", "right")
  wrong = all_ways()
  check("and turned back for trains that keep to the right", back == true and call("station_hand") == "right" and #wrong == 0 and all_signals() == n0,
    table.concat(wrong, "; ") .. " " .. tostring(all_signals()) .. " signals")
end

-- Trains: whose is whose, and standing in the way. Set up on one tick and checked a little
-- later, so that the engine has been running on its schedule for a while.
local RULE_Y = FIELD.y + 50

local function train_rule_setup()
  local surf = game.surfaces[1]
  local a = game.forces[storage.a]
  line(surf, RULE_Y, -99, 99, function() return a end)
  local engine = surf.create_entity{name = "locomotive", position = {60, RULE_Y}, direction = defines.direction.east, force = a, raise_built = true}
  engine.insert{name = "coal", count = 10}
  -- A schedule to a station that doesn't exist: the train stays where it is, but it is not in manual.
  engine.train.schedule = {current = 1, records = {{station = "Rule Nowhere", wait_conditions = {{type = "time", ticks = 120}}}}}
  engine.train.manual_mode = false
  storage.rule = {engine = engine}
end

local function train_rule_checks()
  local surf = game.surfaces[1]
  local y = RULE_Y
  local a, b, c = game.forces[storage.a], game.forces[storage.b], game.forces[storage.c]
  local engine = storage.rule.engine
  local east = defines.direction.east

  -- Bob sets a car down behind Alice's engine
  local made = storage.trains_made or 0
  local car = surf.create_entity{name = "cargo-wagon", position = {53, y}, direction = east, force = b}
  local parted = car.valid and #engine.train.carriages == 1 and #car.train.carriages == 1
  check("a rival's car coupled to a train is parted from it again", parted and (storage.trains_made or 0) - made >= 3,
    tostring(parted) .. ", " .. ((storage.trains_made or 0) - made) .. " trains made")
  check("and the train goes on running on its schedule", engine.train.manual_mode == false)
  check("and the car is handed back", call("check_built", car) == false and not car.valid and engine.train.manual_mode == false)

  -- Bob brings up an engine with a schedule of its own and couples on
  local theirs = surf.create_entity{name = "locomotive", position = {46, y}, direction = east, force = b}
  theirs.train.schedule = {current = 1, records = {{station = "Toll East", wait_conditions = {{type = "time", ticks = 120}}}}}
  local link = surf.create_entity{name = "cargo-wagon", position = {53, y}, direction = east, force = b}
  local sched = engine.train.schedule
  check("an engine coupled on is parted too, and the train keeps its own schedule", #engine.train.carriages == 1 and #theirs.train.carriages == 2
    and engine.train.manual_mode == false and sched ~= nil and #sched.records == 1 and sched.records[1].station == "Rule Nowhere",
    #engine.train.carriages .. " and " .. #theirs.train.carriages .. " cars; schedule " .. (sched and sched.records[1] and tostring(sched.records[1].station) or "none"))
  theirs.destroy(); link.destroy()

  -- The same with Alice's engine in a train group that one more of her engines is in: the
  -- group's schedule is not rewritten with Bob's, and Bob's train keeps his and no group
  engine.train.group = "GR Test Alice Line"
  -- (Stopped and started, as any running train is before long. The mod writes down what a
  -- train is when the game says its state or its schedule has changed, and the game says
  -- nothing when a train joins a group. Writing the schedule again, as this test once did,
  -- takes the train out of its group in Factorio 2.1, so nothing of a group was tested.)
  engine.train.manual_mode = true
  engine.train.manual_mode = false
  local other = surf.create_entity{name = "locomotive", position = {90, y}, direction = east, force = a}
  other.train.group = "GR Test Alice Line"
  local grouped = engine.train.group == "GR Test Alice Line" and other.train.group == "GR Test Alice Line"
    and other.train.schedule ~= nil and other.train.schedule.records[1].station == "Rule Nowhere"
  check("two trains of a train group share its schedule", grouped,
    "the engine in '" .. tostring(engine.train.group) .. "', the other in '" .. tostring(other.train.group) .. "'")
  theirs = surf.create_entity{name = "locomotive", position = {46, y}, direction = east, force = b}
  theirs.train.schedule = {current = 1, records = {{station = "Toll East", wait_conditions = {{type = "time", ticks = 120}}}}}
  link = surf.create_entity{name = "cargo-wagon", position = {53, y}, direction = east, force = b}
  local function stop_of(tr) local s = tr.schedule; return s and s.records[1] and tostring(s.records[1].station) or "none" end
  local mine, ours, his = stop_of(engine.train), stop_of(other.train), stop_of(theirs.train)
  check("a rival coupled on to a train of a group rewrites neither the group's schedule nor his own",
    #engine.train.carriages == 1 and engine.train.group == "GR Test Alice Line" and other.train.group == "GR Test Alice Line"
    and mine == "Rule Nowhere" and ours == "Rule Nowhere" and his == "Toll East" and theirs.train.group == "",
    "Alice's engine " .. mine .. ", her other engine " .. ours .. ", Bob's " .. his .. " in group '" .. tostring(theirs.train.group) .. "'")
  theirs.destroy(); link.destroy(); other.destroy()
  engine.train.group = ""
  engine.train.schedule = {current = 1, records = {{station = "Rule Nowhere", wait_conditions = {{type = "time", ticks = 120}}}}}
  engine.train.manual_mode = false

  -- Alice sets a car of her own down where it isn't allowed, and gets it back the same tick
  local own = surf.create_entity{name = "cargo-wagon", position = {53, y}, direction = east, force = a}
  local coupled = #engine.train.carriages == 2 and engine.train.manual_mode == true
  own.destroy()
  check("a car handed straight back leaves the train running as it was", coupled and engine.train.manual_mode == false, tostring(coupled))

  -- Bob leaves a car standing on Alice's line
  local squat = surf.create_entity{name = "cargo-wagon", position = {0, y}, direction = east, force = b}
  local idle = surf.create_entity{name = "cargo-wagon", position = {-60, y}, direction = east, force = a}   -- Alice's own, on her own line
  local id = squat.train.id
  local a0, b0 = call("get_balance", storage.a), call("get_balance", storage.b)
  call("demurrage")
  local st = call("standing", id)
  local noted = st ~= nil and st.owner == storage.a and call("standing", idle.train.id) == nil and call("standing", engine.train.id) == nil
  check("a car on another company's line is noticed, and is free at first", noted and call("get_balance", storage.b) == b0)
  call("backdate_standing", id, 1800)
  local _, notices = call("demurrage")
  check("after half a minute it pays the line's owner by the second", near(b0 - call("get_balance", storage.b), 0.25) and near(call("get_balance", storage.a) - a0, 0.25)
    and #notices == 1 and notices[1].kind == "start" and notices[1].payer == storage.b and notices[1].owner == storage.a,
    f(b0 - call("get_balance", storage.b)) .. " paid, " .. #notices .. " notices")
  call("backdate_standing", id, 5 * 3600)
  _, notices = call("demurrage")
  check("and after five minutes everyone is told", #notices == 1 and notices[1].kind == "long" and notices[1].minutes == 5)
  squat.destroy(); idle.destroy()
  call("demurrage")
  check("a train that has gone is forgotten", call("standing", id) == nil)
  reset_balance(storage.a, a0); reset_balance(storage.b, b0)
  -- Bob's engine is on a schedule but can't get on (as it would be if the track ahead were taken up)
  local lost = surf.create_entity{name = "locomotive", position = {0, y}, direction = east, force = b}
  lost.train.schedule = {current = 1, records = {{station = "Rule Nowhere", wait_conditions = {{type = "time", ticks = 120}}}}}
  lost.train.manual_mode = false
  id = lost.train.id
  call("demurrage")
  call("backdate_standing", id, 1800)
  _, notices = call("demurrage")
  local warned = #notices == 1 and notices[1].kind == "warn" and notices[1].minutes == 5 and call("get_balance", storage.b) == b0
  call("backdate_standing", id, 4 * 3600)
  _, notices = call("demurrage")
  local free = #notices == 0 and call("get_balance", storage.b) == b0
  call("backdate_standing", id, 1800)
  _, notices = call("demurrage")
  check("a train on a schedule that can't get on is warned, and pays only after five minutes", lost.train.state == defines.train_state.no_path
    and warned and free and near(b0 - call("get_balance", storage.b), 0.25) and #notices == 2,
    "warned " .. tostring(warned) .. ", free " .. tostring(free) .. ", paid " .. f(b0 - call("get_balance", storage.b)) .. ", state " .. lost.train.state)
  lost.destroy()
  call("demurrage")
  reset_balance(storage.a, a0); reset_balance(storage.b, b0)

  -- What is found out about a standing train is kept, and read again every so often in case a
  -- script has changed the track without saying so: a few trains a second, not all at once.
  -- Six of Bob's cars stand on Alice's line, and the track under them is made Carol's.
  local row, row_ids = {}, {}
  for i, x in ipairs({-30, -20, -10, 0, 10, 20}) do
    row[i] = surf.create_entity{name = "cargo-wagon", position = {x, y}, direction = east, force = b}
    row_ids[i] = row[i].train.id
  end
  local function on_line_of(owner)
    local n = 0
    for _, tid in ipairs(row_ids) do
      local s = call("standing", tid)
      if s and s.owner == owner then n = n + 1 end
    end
    return n
  end
  local reads, owners = {}, {}
  local function second()
    local _, _, read = call("demurrage")
    reads[#reads + 1] = tostring(read)
    owners[#owners + 1] = on_line_of(storage.a) .. "/" .. on_line_of(storage.c)
  end
  second()                                   -- all six read: on Alice's line
  local under = {}
  for _, car in ipairs(row) do
    for _, r in pairs(car.train.get_rails()) do under[#under + 1] = r; r.force = c end
  end
  second()                                   -- nothing read: what was kept is used
  call("age_ways", row_ids)                  -- half a minute and more goes by
  second(); second(); second(); second()     -- four take their turn, then two, then nobody
  check("what is kept about standing trains is read again a few trains a second",
    table.concat(reads, " ") == "6 0 4 2 0 0" and table.concat(owners, " ") == "6/0 6/0 6/0 2/4 0/6 0/6",
    "read " .. table.concat(reads, " ") .. "; on Alice's/Carol's line " .. table.concat(owners, " "))
  for _, r in ipairs(under) do r.force = a end
  for _, car in ipairs(row) do car.destroy() end
  call("demurrage")
  reset_balance(storage.a, a0); reset_balance(storage.b, b0)

  -- Carol's own track crosses Alice's line, and she leaves a car across it
  for yy = y - 6, y + 6, 2 do
    surf.create_entity{name = "straight-rail", position = {-41, yy}, direction = defines.direction.north, force = c}
  end
  local across = surf.create_entity{name = "cargo-wagon", position = {-41, y}, direction = defines.direction.north, force = c}
  call("demurrage")
  st = across and across.valid and call("standing", across.train.id)
  check("a car standing across another company's line is noticed too", st ~= nil and st.owner == storage.a, across and "placed" or "could not place")
  if across and across.valid then across.destroy() end
  -- Alice's line was there first: her own car on it at the crossing is in nobody's way
  -- (set down a little to one side, so that it sits on her line and not on Carol's)
  local first = surf.create_entity{name = "cargo-wagon", position = {-39, y}, direction = east, force = a}
  call("demurrage")
  local fst = first and first.valid and call("standing", first.train.id)
  local hers, over = true, false
  if first and first.valid then
    for _, r in pairs(first.train.get_rails()) do hers = hers and r.force == a end
    for _, r in pairs(surf.find_entities_filtered{type = "straight-rail", position = {-41, y}}) do over = over or r.force == c end
  end
  check("the line laid first has the right of way", first ~= nil and first.valid and hers and over and not fst,
    (fst and ("owner " .. tostring(fst.owner)) or "not standing") .. ", on her own rails " .. tostring(hers) .. ", over Carol's " .. tostring(over))
  if first and first.valid then first.destroy() end
  call("demurrage")

  -- Carol joins a spur of her own to Alice's line with no signal between, and leaves a car on
  -- it: no rail of Alice's is under the car or beside it, but it holds her line at red
  local main = surf.find_entities_filtered{type = "straight-rail", position = {-81, y}}[1]
  local re = rail_end(main, east)
  local spur = {extend(surf, re, 1, c)}
  for i = 2, 9 do spur[i] = spur[i - 1] and extend(surf, re, 0, c) end
  local parked = spur[9] and surf.create_entity{name = "cargo-wagon", position = spur[7].position, force = c, raise_built = true}
  local clear = parked ~= nil and parked.valid
  if clear then
    for _, r in pairs(parked.train.get_rails()) do clear = clear and r.force == c end
    for _, r in pairs(surf.find_entities_filtered{type = "straight-rail", force = a, area = parked.bounding_box}) do clear = false end
  end
  call("demurrage")
  st = parked and parked.valid and call("standing", parked.train.id)
  check("a car on a spur joined to an older line with no signal is in that line's way", clear and st ~= nil and st.owner == storage.a,
    (spur[9] and "spur laid" or "no spur") .. ", on its own rails " .. tostring(clear) .. ", " .. (st and ("owner " .. tostring(st.owner)) or "not standing"))
  -- with a signal where the spur leaves the line, the car is in a block of its own
  local spot = spur[3] and spur[3].get_rail_end(defines.rail_direction.front).out_signal_location
  local lamp = spot and surf.create_entity{name = "rail-signal", position = spot.position, direction = spot.direction, force = c, raise_built = true}
  call("demurrage")
  st = parked and parked.valid and call("standing", parked.train.id)
  check("and behind a signal it is in nobody's way", lamp ~= nil and lamp.valid and clear and not st,
    (lamp and "signalled" or "no signal") .. ", " .. (st and ("owner " .. tostring(st.owner)) or "not standing"))
  if parked and parked.valid then parked.destroy() end
  if lamp and lamp.valid then lamp.destroy{raise_destroy = true} end
  for _, r in pairs(spur) do if r and r.valid then r.destroy{raise_destroy = true} end end
  call("demurrage")

  -- Carol's signal is left standing beside no track of hers; Alice lays track there
  local rail = surf.find_entities_filtered{type = "straight-rail", position = {21, y}}[1]
  local slot = rail.get_rail_end(defines.rail_direction.front).out_signal_location
  rail.destroy()
  local stray = surf.create_entity{name = "rail-signal", position = slot.position, direction = slot.direction, force = c}
  local stands = stray ~= nil and call("check_built", stray) == true
  local c0 = call("get_balance", storage.c)
  rail = surf.create_entity{name = "straight-rail", position = {21, y}, direction = east, force = a}
  local gone = call("on_built", rail)
  -- The signal itself is handed back in the nearest town's yard: paying its price for it made money
  local back = 0
  local yard_town = gone[1] and gone[1].town
  for _, it in ipairs((yard_town and call("yard", storage.c, yard_town)) or {}) do
    if it.name == "rail-signal" then back = back + it.count end
  end
  check("a stray signal goes when someone else lays track past it, and waits for its owner in a yard", stands and #gone == 1 and gone[1].owner == storage.c and not stray.valid
    and back == 1 and near(call("get_balance", storage.c) - c0, 0) and rail.valid,
    tostring(stands) .. ", " .. #gone .. " taken down, " .. back .. " in the yard, balance " .. (call("get_balance", storage.c) - c0))
  if yard_town then
    local takeaway = game.create_inventory(4)
    call("collect_yard", storage.c, yard_town, takeaway)
    takeaway.destroy()
  end
  reset_balance(storage.c, c0)
  -- but a signal on its owner's own track stays when a rival builds beside it
  local theirs = surf.find_entities_filtered{type = "straight-rail", position = {-41, y + 4}}[1]
  local slot2 = theirs.get_rail_end(defines.rail_direction.front).out_signal_location
  local kept = surf.create_entity{name = "rail-signal", position = slot2.position, direction = slot2.direction, force = c}
  local beside = surf.create_entity{name = "straight-rail", position = {-39, y + 4}, direction = defines.direction.north, force = a}
  local gone2 = beside and call("on_built", beside) or {}
  check("a signal on its owner's own track stays", kept ~= nil and kept.valid and #gone2 == 0)

  -- station names
  local board
  for _, s in pairs(surf.find_entities_filtered{type = "train-stop", force = a}) do
    if s.backer_name == "Denver" then board = s end
  end
  board.backer_name = "Somewhere Else"
  local wrong = call("fix_stop_name", board, "Denver")
  check("a company's name board keeps its town's name", wrong == "board" and board.backer_name == "Denver")
  local boards, on_track = surf.find_entities_filtered{name = "gr-name-board", force = a}, 0
  for _, s in pairs(boards) do
    if s.connected_rail then on_track = on_track + 1 end
  end
  check("a company has a name board in every town, beside no track", #boards == 28 and on_track == 0, tostring(#boards) .. " boards, " .. tostring(on_track) .. " on track")

  -- a town from before the boards went out of sight is rebuilt
  local dv = call("get_town", "denver").position
  local sq = {{dv.x - 21, dv.y - 21}, {dv.x + 21, dv.y + 21}}
  local before = surf.count_entities_filtered{type = "simple-entity-with-owner", force = "neutral", area = sq}
  for k = -8, 8, 2 do
    surf.create_entity{name = "straight-rail", position = {dv.x + k, dv.y - 16}, direction = east, force = "neutral"}
  end
  local old_stop = surf.create_entity{name = "train-stop", position = {dv.x - 8, dv.y - 14}, direction = east, force = a}
  old_stop.backer_name = "Denver"
  surf.create_entity{name = "gr-cabin", position = {dv.x - 7, dv.y - 7}, force = "neutral"}
  local laid = surf.count_entities_filtered{type = "straight-rail", force = "neutral", area = {{dv.x - 18, dv.y - 18}, {dv.x + 18, dv.y + 18}}}
  local rebuilt = call("refit_towns", true)
  local left = surf.count_entities_filtered{type = "straight-rail", force = "neutral", area = {{dv.x - 18, dv.y - 18}, {dv.x + 18, dv.y + 18}}}
  local after = surf.count_entities_filtered{type = "simple-entity-with-owner", force = "neutral", area = sq}
  check("an older game's towns are rebuilt to the new plans", rebuilt == 28 and laid == 9 and left == 0 and not old_stop.valid and after == before
    and surf.count_entities_filtered{name = "gr-name-board", force = a} == 28 and call("refit_towns") == 0,
    tostring(rebuilt) .. " towns, " .. tostring(laid) .. " -> " .. tostring(left) .. " loose rails, " .. tostring(before) .. " -> " .. tostring(after) .. " buildings")

  -- a town that a later version of the mod adds to a game already running
  local hl = call("get_town", "helena").position
  local hsq = {{hl.x - 21, hl.y - 21}, {hl.x + 21, hl.y + 21}}
  local houses = surf.count_entities_filtered{type = "simple-entity-with-owner", force = "neutral", area = hsq}
  call("forget_town", "helena")
  local forgotten = call("get_town", "helena").position == nil and surf.count_entities_filtered{name = "gr-trading-post", area = hsq} == 0
  local got = call("add_missing_towns")
  local hn = call("get_town", "helena")
  local boards = surf.count_entities_filtered{name = "gr-name-board", force = a, area = hsq}
  check("a town added by a new version is built in a running game", forgotten and #got.added == 1 and got.added[1] == "helena" and #got.waiting == 0
    and hn.position ~= nil and hn.position.x == hl.x and hn.position.y == hl.y and station_ways("helena") == nil and boards == 1
    and surf.count_entities_filtered{name = "gr-trading-post", area = hsq} == 1
    and surf.count_entities_filtered{type = "simple-entity-with-owner", force = "neutral", area = hsq} == houses
    and #call("add_missing_towns").added == 0,
    #got.added .. " added, " .. #got.waiting .. " waiting, " .. tostring(boards) .. " boards, " .. tostring(station_ways("helena")))
  call("forget_town", "helena")
  local squatter = surf.create_entity{name = "straight-rail", position = {odd(hl.x) + 8, odd(hl.y) + 8}, direction = east, force = a}
  got = call("add_missing_towns")
  check("but not on top of what a company has built", squatter ~= nil and #got.added == 0 and #got.waiting == 1 and call("get_town", "helena").position == nil)
  if squatter then squatter.destroy() end
  got = call("add_missing_towns")
  check("and is built once the ground is clear", #got.added == 1 and call("get_town", "helena").position ~= nil and station_ways("helena") == nil)

  local stop = surf.create_entity{name = "train-stop", position = {41, y + 2}, direction = east, force = a}
  stop.backer_name = "Toll East"   -- Dave's
  wrong = call("fix_stop_name", stop)
  check("a station that takes another company's name is renamed", wrong == "taken" and stop.backer_name ~= "Toll East" and call("name_taken", stop) == false, stop.backer_name)
  stop.destroy()
end

-- Two trains behind the same engine, one of ore cars and one of express cars, set off together.
local RACE_Y = FIELD.y - 10

local function car_setup()
  local surf = game.surfaces[1]
  local a = game.forces[storage.a]
  local slots = {}
  for _, name in ipairs({"cargo-wagon", "gr-ore-car", "gr-express-car"}) do
    slots[name] = prototypes.entity[name].get_inventory_size(defines.inventory.cargo_wagon)
  end
  check("the ore car carries most and the express car least", slots["gr-ore-car"] == 70 and slots["cargo-wagon"] == 40 and slots["gr-express-car"] == 16
    and prototypes.entity["gr-ore-car"].weight == 2400 and prototypes.entity["cargo-wagon"].weight == 1000 and prototypes.entity["gr-express-car"].weight == 450)
  check("both new cars may run on the open range, and are sold where rail supplies are",
    call("can_build", storage.a, RANGE, "gr-ore-car", "cargo-wagon") == true and call("can_build", storage.a, RANGE, "gr-express-car", "cargo-wagon") == true
    and call("get_town", "sacramento").goods["gr-ore-car"] ~= nil and call("get_town", "omaha").goods["gr-express-car"] ~= nil
    and call("get_town", "virginia-city").goods["gr-ore-car"] == nil)
  local race = {}
  for i, car in ipairs({"gr-ore-car", "gr-express-car"}) do
    local y = RACE_Y - (i - 1) * 4
    line(surf, y, -129, 129, function() return a end)
    local stop = surf.create_entity{name = "train-stop", position = {121, y + 2}, direction = defines.direction.east, force = a}
    stop.backer_name = "Race " .. i
    local engine = surf.create_entity{name = "locomotive", position = {-100, y}, direction = defines.direction.east, force = a, raise_built = true}
    engine.insert{name = "coal", count = 20}
    for k = 1, 3 do
      surf.create_entity{name = car, position = {-100 - 7 * k, y}, direction = defines.direction.east, force = a, raise_built = true}
    end
    engine.train.schedule = {current = 1, records = {{station = "Race " .. i, wait_conditions = {{type = "time", ticks = 600}}}}}
    engine.train.manual_mode = false
    race[i] = engine
  end
  storage.race = race
end

local function car_checks()
  local ore, express = storage.race[1], storage.race[2]
  local dx_ore, dx_express = ore.position.x + 100, express.position.x + 100
  check("a train of express cars is quicker away than a train of ore cars", #ore.train.carriages == 4 and #express.train.carriages == 4
    and dx_ore > 5 and dx_express > dx_ore * 1.3, "after 10 seconds: ore cars " .. f(dx_ore) .. " tiles, express cars " .. f(dx_express) .. " tiles")
  L("   speeds after 10 s: ore", f(ore.train.speed * 216), "km/h, express", f(express.train.speed * 216), "km/h")
  local worth = call("net_worth", storage.a).property
  local train = ore.train
  for _, c in pairs(train.carriages) do c.destroy() end
  check("the new cars count as property", near(worth - call("net_worth", storage.a).property, 600 + 3 * 350), f(worth - call("net_worth", storage.a).property))
  for _, c in pairs(express.train.carriages) do c.destroy() end
end

-- Couplings ---------------------------------------------------------------------------------------
local COUPLE_Y = FIELD.y + 8

local function couple_setup(tick)
  local surf = game.surfaces[1]
  local a, b = game.forces[storage.a], game.forces[storage.b]
  local east, west = defines.direction.east, defines.direction.west
  local y = COUPLE_Y
  line(surf, y, -129, 129, function() return a end)
  line(surf, y + 4, -129, 129, function() return a end)
  local function put(name, x, dir, force, yy)
    return surf.create_entity{name = name, position = {x, yy or y}, direction = dir or east, force = force or a, raise_built = true}
  end
  local c = {t0 = tick}
  -- an engine and a car of Alice's, 20 tiles apart, with her cars standing on the next track
  c.e1, c.k1 = put("locomotive", -100), put("cargo-wagon", -80)
  c.p1, c.p2 = put("cargo-wagon", -80, east, a, y + 4), put("cargo-wagon", -87, east, a, y + 4)
  c.p1.disconnect_rolling_stock(defines.rail_direction.front); c.p1.disconnect_rolling_stock(defines.rail_direction.back)
  -- an engine that comes up too fast
  c.e2, c.k2 = put("locomotive", -50), put("cargo-wagon", -30)
  -- Bob's car on Alice's line
  c.e3, c.k3 = put("locomotive", 0), surf.create_entity{name = "cargo-wagon", position = {20, y}, direction = east, force = b}
  -- an engine facing the other way, pushing a car before it
  c.e5, c.k5, c.k6 = put("locomotive", 40, west), put("gr-express-car", 47), put("gr-ore-car", 68)
  -- a train running on its schedule, with a car standing in its way
  local stop = surf.create_entity{name = "train-stop", position = {121, y + 6}, direction = east, force = a}
  stop.backer_name = "Couple Stop"
  c.e4, c.k4 = put("locomotive", 100, east, a, y + 4), put("cargo-wagon", 109, east, a, y + 4)
  c.e4.insert{name = "coal", count = 10}
  c.e4.train.schedule = {current = 1, records = {{station = "Couple Stop", wait_conditions = {{type = "time", ticks = 120}}}}}
  c.e4.train.manual_mode = false
  check("cars set down 20 tiles apart are separate trains", #c.e1.train.carriages == 1 and #c.k1.train.carriages == 1 and #c.e5.train.carriages == 2
    and #c.e4.train.carriages == 1 and #c.p1.train.carriages == 1, #c.e1.train.carriages .. ", " .. #c.e5.train.carriages .. ", " .. #c.e4.train.carriages)
  storage.couple = c
end

local function couple_test(tick)
  local c = storage.couple
  local dt = tick - c.t0
  local function gap(x, yy) return math.abs(x.position.x - yy.position.x) end
  if dt < 150 then
    if #c.e1.train.carriages == 1 then c.e1.train.speed = 0.1 end
    if gap(c.e2, c.k2) > 9 then c.e2.train.speed = 0.3 end
    if gap(c.e3, c.k3) > 6 then c.e3.train.speed = 0.1 end
    if #c.e5.train.carriages == 2 then c.e5.train.speed = -0.1 end
  elseif dt == 150 then
    for _, e in pairs({c.e1, c.e2, c.e3, c.e5}) do e.train.speed = 0 end
    check("an engine driven slowly up to a car couples on, without striking it", #c.e1.train.carriages == 2 and c.k1.train.id == c.e1.train.id
      and near(gap(c.e1, c.k1), 7, 0.05) and c.k1.get_health_ratio() == 1 and c.e1.train.manual_mode == true,
      #c.e1.train.carriages .. " cars, " .. f(gap(c.e1, c.k1)) .. " apart")
    check("a car pushed slowly up to another couples on too, whichever way the engine faces", #c.e5.train.carriages == 3 and c.k6.train.id == c.e5.train.id
      and near(gap(c.k5, c.k6), 7, 0.05), #c.e5.train.carriages .. " cars")
    check("an engine that comes up fast strikes the car and doesn't couple", #c.e2.train.carriages == 1 and #c.k2.train.carriages == 1 and c.k2.get_health_ratio() < 1
      and gap(c.e2, c.k2) < 5.5, #c.e2.train.carriages .. " cars, " .. f(gap(c.e2, c.k2)) .. " apart, health " .. f(c.k2.get_health_ratio()))
    check("an engine doesn't couple on to another company's car", #c.e3.train.carriages == 1 and #c.k3.train.carriages == 1 and gap(c.e3, c.k3) < 6.5,
      f(gap(c.e3, c.k3)) .. " apart")
    check("a train running on its schedule doesn't couple on to a car in its way", #c.e4.train.carriages == 1 and c.e4.train.manual_mode == false
      and c.e4.position.x > 100.5, "at x " .. f(c.e4.position.x))
    c.e4.destroy(); c.k4.destroy()
    -- the switches: part, see the car standing by, couple again
    local whole = call("consist", c.e1.train)
    local parted = call("uncouple", c.e1, c.k1)
    local rows = call("consist", c.e1.train)
    local by = #rows == 2 and (rows[1].car == c.k1 and rows[1].loose == true and rows[2].car == c.e1 and not rows[2].loose
      or rows[2].car == c.k1 and rows[2].loose == true and rows[1].car == c.e1 and not rows[1].loose)
    check("a train is parted at a coupling, and the car left standing is listed as one to couple on", #whole == 2 and not whole[1].loose and not whole[2].loose
      and parted == true and #c.e1.train.carriages == 1 and by, #whole .. " then " .. #rows .. " listed")
    local joined = call("couple", c.e1, c.k1)
    local again, why_again = call("couple", c.e1, c.k1)
    check("and coupled again where it stands", joined == true and #c.e1.train.carriages == 2 and again == false and why_again == "coupling-gone", tostring(joined) .. ", " .. tostring(why_again))
    local far, why_far = call("couple", c.e1, c.k2)
    local next_track, why_next = call("couple", c.k1, c.p1)
    check("cars too far apart, or on the next track, aren't coupled", far == false and why_far == "coupling-too-far" and next_track == false and why_next == "coupling-too-far"
      and #c.e1.train.carriages == 2 and #c.p1.train.carriages == 1 and #c.p2.train.carriages == 1, tostring(why_far) .. ", " .. tostring(why_next))
    c.e1.train.speed = 0.05
    local moving, why_moving = call("uncouple", c.e1, c.k1)
    c.e1.train.speed = 0
    check("a moving train can't be parted", moving == false and why_moving == "coupling-moving" and #c.e1.train.carriages == 2, tostring(why_moving))
    call("uncouple", c.e1, c.k1)
  elseif dt < 195 then
    c.e1.train.speed = -0.1
  elseif dt == 195 then
    c.e1.train.speed = 0
    check("an engine drawing away from a car it was parted from leaves it behind", #c.e1.train.carriages == 1 and gap(c.e1, c.k1) > 9, f(gap(c.e1, c.k1)) .. " apart")
  elseif dt < 300 then
    if #c.e1.train.carriages == 1 then c.e1.train.speed = 0.1 end
  elseif dt == 300 then
    check("and takes it up again when it comes back", #c.e1.train.carriages == 2 and near(gap(c.e1, c.k1), 7, 0.05), #c.e1.train.carriages .. " cars")
    for _, k in pairs({"e1", "k1", "p1", "p2", "e2", "k2", "e3", "k3", "e5", "k5", "k6"}) do
      if c[k].valid then c[k].destroy() end
    end
    c.done = true
  end
end

-- Running dry and being rescued; trains left in the way and towed ----------------------------------
local TOW_Y = FIELD.y + 30

local function rescue_setup()
  local surf = game.surfaces[1]
  local a, b, c = game.forces[storage.a], game.forces[storage.b], game.forces[storage.c]
  local east = defines.direction.east
  line(surf, TOW_Y, -59, 59, function() return a end)
  -- Bob's train, left on Alice's line with its tank empty
  local engine = surf.create_entity{name = "locomotive", position = {20, TOW_Y}, direction = east, force = b, raise_built = true}
  local car = surf.create_entity{name = "gr-express-car", position = {13, TOW_Y}, direction = east, force = b, raise_built = true}
  engine.insert{name = "coal", count = 20}
  car.insert{name = "iron-plate", count = 30}
  call("set_water", engine, 0)
  -- Carol's engine, also dry, for the barrels
  local dry = surf.create_entity{name = "gr-switcher", position = {-30, TOW_Y}, direction = east, force = c, raise_built = true}
  dry.insert{name = "coal", count = 5}
  call("set_water", dry, 0)
  -- and one of Alice's own with a full tank
  local full = surf.create_entity{name = "locomotive", position = {-50, TOW_Y}, direction = east, force = a, raise_built = true}
  storage.rescue = {engine = engine, car = car, dry = dry, full = full}
end

local function rescue_checks()
  local surf = game.surfaces[1]
  local r = storage.rescue
  local a, b, c = storage.a, storage.b, storage.c
  local a0, b0, c0 = call("get_balance", a), call("get_balance", b), call("get_balance", c)

  -- barrels
  local water, is_dry = call("get_water", r.dry)
  local out = water == 0 and is_dry == true and r.dry.burner.inventory.is_empty()
  local put, engine = call("water_barrel", surf, {x = r.dry.position.x + 1, y = TOW_Y + 1.5})
  water, is_dry = call("get_water", r.dry)
  check("a barrel of water poured into a dry engine relights it", out and put == 100 and engine == r.dry and water == 100 and is_dry == false
    and r.dry.burner.inventory.get_item_count("coal") + (r.dry.burner.currently_burning and 1 or 0) == 5, "out " .. tostring(out) .. ", poured " .. f(put) .. ", holds " .. f(water))
  call("water_barrel", surf, r.dry.position); call("water_barrel", surf, r.dry.position)
  local third, why = call("water_barrel", surf, r.dry.position)
  check("a tank takes no more than it holds", call("get_water", r.dry) == 300 and third == 0 and why == "tank-full", f(call("get_water", r.dry)) .. ", then " .. tostring(why))
  -- Carol's engine stands on Alice's line: Alice may water it, Bob may not; Carol always may
  call("set_water", r.dry, 0)
  local bob, bob_why = call("water_barrel", surf, r.dry.position, b)
  local alice = call("water_barrel", surf, r.dry.position, a)
  local carol = call("water_barrel", surf, r.dry.position, c)
  check("another company's engine can be watered only where it is in your way", bob == 0 and bob_why == "not-yours" and alice == 100 and carol == 100,
    f(bob) .. " " .. tostring(bob_why) .. ", " .. f(alice) .. ", " .. f(carol))
  put, why = call("water_barrel", surf, {x = 0, y = TOW_Y + 40})
  local put2, why2 = call("water_barrel", surf, r.full.position)
  check("a barrel poured where there is no engine, or into a full one, is not used up", put == 0 and why == "no-engine" and put2 == 0 and why2 == "tank-full")
  local sac = call("get_town", "sacramento").goods["gr-water-barrel"]
  local vc = call("get_town", "virginia-city").goods["gr-water-barrel"]
  check("every town sells water by the barrel", sac ~= nil and sac.stock > 0 and vc ~= nil and vc.stock > 0 and call("buy", a, "sacramento", "gr-water-barrel", 2) == 2)
  reset_balance(a, a0)
  r.dry.destroy(); r.full.destroy()

  -- towing off a company's line
  call("demurrage")
  local id = r.engine.train.id
  local st = call("standing", id)
  -- (other tests' trains may be standing at a town somewhere: pick this one out of the list)
  local function entry(force_index, train_id)
    for _, s in ipairs(call("standing_for", force_index)) do
      if s.id == train_id then return s end
    end
  end
  local mine, theirs = entry(a, id), entry(b, id)
  local listed = mine ~= nil and mine.payer == b and mine.wait > 0 and mine.mine == false
  local ok, err = call("tow", id, a)
  check("a train left on your line is listed, but can't be towed at once", st ~= nil and st.owner == a and listed and theirs ~= nil and theirs.mine == true and theirs.wait == nil
    and entry(c, id) == nil and ok == false and err == "tow-too-soon", tostring(listed) .. ", " .. tostring(err))
  -- uncoupling and coupling again makes a new train, but the clock goes with it
  call("backdate_standing", id, 4 * 3600)
  local since = call("standing", id).since
  r.engine.disconnect_rolling_stock(defines.rail_direction.back)
  local apart = r.engine.train.id ~= r.car.train.id
  r.engine.connect_rolling_stock(defines.rail_direction.back)
  local id2 = r.engine.train.id
  local carried = call("standing", id2)
  check("coupling and uncoupling does not start the clock again", apart and id2 ~= id and #r.engine.train.carriages == 2 and carried ~= nil
    and carried.since == since and carried.owner == a, tostring(apart) .. ", " .. tostring(carried and carried.since) .. " against " .. tostring(since))
  id = id2
  -- nor does rolling a few yards
  r.engine.train.speed = 0.02
  call("demurrage")
  local rolling = call("standing", id)
  r.engine.train.speed = 0
  call("demurrage")
  check("nor does rolling a few yards and stopping again", rolling ~= nil and rolling.since == since and call("standing", id) ~= nil and call("standing", id).since == since)
  call("backdate_standing", id, 6 * 3600)
  mine = entry(a, id)
  local ok2, err2 = call("tow", id, c)
  local ok3, err3 = call("tow", id, b)
  check("after ten minutes it can, but only by the company whose line it is on", mine ~= nil and mine.wait == 0 and ok2 == false and err2 == "tow-not-yours" and ok3 == false and err3 == "tow-not-yours")
  local nearest = call("nearest_town", r.engine.position)
  local worth_before = call("net_worth", b).property
  local ok4, res = call("tow", id, a)
  check("what waits in a yard still counts as its company's property", near(call("net_worth", b).property, worth_before),
    f(worth_before) .. " then " .. f(call("net_worth", b).property))
  local yard = call("yard", b, nearest)
  local held = {}
  for _, it in ipairs(yard or {}) do held[it.name] = it.count end
  check("a towed train is taken off the line", ok4 == true and res.payer == b and res.town == nearest and res.cars == 2 and not r.engine.valid and not r.car.valid
    and call("standing", id) == nil, tostring(ok4))
  check("and waits, cargo, coal and all, in the yard of the nearest town", held["locomotive"] == 1 and held["gr-express-car"] == 1 and held["iron-plate"] == 30 and held["coal"] == 20
    and call("yard", a, nearest) == nil, nearest .. ": " .. serpent.line(held))
  local small = game.create_inventory(2)
  local moved = call("collect_yard", b, nearest, small)
  local rest = game.create_inventory(20)
  local moved2 = call("collect_yard", b, nearest, rest)
  local function both(name) return small.get_item_count(name) + rest.get_item_count(name) end
  check("its owner collects it there, as much at a time as they can carry", moved > 0 and moved < 52 and moved + moved2 == 52 and call("yard", b, nearest) == nil
    and both("locomotive") == 1 and both("gr-express-car") == 1 and both("iron-plate") == 30 and both("coal") == 20
    and call("collect_yard", b, nearest, rest) == 0, moved .. " then " .. moved2)
  small.destroy(); rest.destroy()
  local back = surf.create_entity{name = "locomotive", position = {20, TOW_Y}, direction = defines.direction.east, force = game.forces[b], raise_built = true}
  check("a towed engine comes back as dry as it went", call("get_water", back) == 0)
  back.destroy()
  reset_balance(a, a0); reset_balance(b, b0)

  -- a train left on a town's track
  local town = call("get_town", "santa-fe")
  local rail
  for _, e in pairs(surf.find_entities_filtered{type = "straight-rail", force = "neutral", position = town.position, radius = 30}) do
    if e.direction == defines.direction.east or e.direction == defines.direction.west then rail = e break end
  end
  local left = surf.create_entity{name = "gr-switcher", position = rail.position, direction = defines.direction.east, force = game.forces[c], raise_built = true}
  left.insert{name = "coal", count = 3}
  call("demurrage")
  id = left.train.id
  st = call("standing", id)
  local seen_by_all = entry(a, id) ~= nil and entry(b, id) ~= nil and entry(c, id) ~= nil and entry(c, id).mine == true and entry(c, id).wait > 0
  call("backdate_standing", id, 5 * 3600)
  local _, notices = call("demurrage")
  local charged, warned = false, false
  for _, n in ipairs(notices) do
    if n.payer == c and n.kind == "town" then warned = n.town == "santa-fe" and n.minutes == 5 else charged = charged or n.payer == c end
  end
  check("its company is warned with five minutes to go", warned)
  call("backdate_standing", id, 5 * 3600)
  _, notices = call("demurrage")
  for _, n in ipairs(notices) do charged = charged or n.payer == c end
  check("a train left on a town's track is timed, and pays no demurrage", st ~= nil and st.town == "santa-fe" and st.owner == nil and seen_by_all and not charged
    and call("get_balance", c) == c0, tostring(st and st.town) .. ", listed " .. tostring(seen_by_all) .. ", charged " .. tostring(charged) .. ", " .. f(call("get_balance", c) - c0))
  local ok5, res5 = call("tow", id, b)
  yard = call("yard", c, "santa-fe")
  check("after ten minutes anyone can have it towed to that town's yard", ok5 == true and res5.town == "santa-fe" and not left.valid and yard ~= nil and #yard == 2)
  local bin = game.create_inventory(5)
  call("collect_yard", c, "santa-fe", bin)
  bin.destroy()
  call("demurrage")
  reset_balance(c, c0)
end

script.on_event(defines.events.on_train_created, function() storage.trains_made = (storage.trains_made or 0) + 1 end)

local function is_train(e, key) local t = storage.t and storage.t[key]; return t and t.la.valid and t.la.train.id == e.train.id end

script.on_event(defines.events.on_train_changed_state, function(e)
  if not storage.t then return end
  local arrived = e.train.state == defines.train_state.wait_station
  local left = e.old_state == defines.train_state.wait_station
  if is_train(e, "toll") and arrived then
    storage.toll_arrivals = (storage.toll_arrivals or 0) + 1
    local a, b = call("get_account", storage.d), call("get_account", storage.b)
    if storage.toll_arrivals == 2 then
      -- two full passes over 84 tiles of Bob's track at $0.05 a tile
      check("toll charged per tile of foreign track", near(a.tolls_paid, 8.4, 0.3), "paid " .. f(a.tolls_paid) .. " for two passes (expected about 8.40)")
      check("toll reaches the track owner", near(b.tolls_earned, a.tolls_paid) and near(b.balance, a.tolls_paid) and near(a.balance, 100 - a.tolls_paid))
      call("set_toll_rate", storage.b, 0.2)
      check("a toll raise waits out its notice", call("get_account", storage.b).toll_rate == 0.05 and call("get_account", storage.b).toll_pending ~= nil)
      call("set_toll_rate", storage.b, 5)
      check("a toll can't exceed the cap", call("get_account", storage.b).toll_pending.rate == 0.25)
      call("set_toll_rate", storage.b, 0.02)
      check("a toll cut is immediate", call("get_account", storage.b).toll_rate == 0.02 and call("get_account", storage.b).toll_pending == nil)
      call("set_toll_rate", storage.b, 0.05)
      reset_balance(storage.d, 0)
      storage.toll_paid_mark = a.tolls_paid
      storage.toll_mark_tick = game.tick
    elseif storage.toll_arrivals == 4 then
      local owed = a.tolls_paid - storage.toll_paid_mark
      check("unpaid tolls become a debt, and the train keeps running", a.balance == 0 and a.total_debt > 1 and near(a.total_debt, owed, 0.02), "owes " .. f(a.total_debt))
      local bb = b.balance
      call("add_balance", storage.d, 100)
      check("the debt is settled from the next income", call("get_account", storage.d).total_debt == 0 and near(call("get_balance", storage.b), bb + a.total_debt) and near(call("get_balance", storage.d), 100 - a.total_debt))
    end
  end
  if is_train(e, "tender") and arrived then storage.tender_arrivals = (storage.tender_arrivals or 0) + 1 end
  if is_train(e, "store") and arrived and e.train.station.backer_name == "Store East" then storage.store.visits = storage.store.visits + 1 end
  if is_train(e, "rival") and arrived and storage_stop_is_town(e.train.station) then
    storage.dock.rival_visits = storage.dock.rival_visits + 1
  end
  if is_train(e, "dock") then
    local d, tr, fi = storage.dock, e.train, storage.a
    if arrived and storage_stop_is_town(e.train.station) then
      d.visits = d.visits + 1
      d.arrived = e.tick
      if d.visits == 1 then
        check("a train sent to the town's name stops at the platform", e.train.station == d.stop and e.train.station.force.name == "neutral", "stop at " .. f(e.train.station.position.x - d.centre.x) .. "," .. f(e.train.station.position.y - d.centre.y) .. " from the centre")
      end
    elseif left and d.visits == 1 and not d.first then
      d.first = true
      check("train sold all its gold", tr.get_item_count("gr-gold-bar") == 0)
      check("whiskey sold only while the price held at $30", tr.get_item_count("gr-whiskey") > 0 and tr.get_item_count("gr-whiskey") < 30, tostring(30 - tr.get_item_count("gr-whiskey")) .. " sold")
      check("train bought rails up to the limit", tr.get_item_count("rail") == 150)
      check("landfill bought only while the price held at $4", tr.get_item_count("landfill") > 0 and tr.get_item_count("landfill") < 500, tostring(tr.get_item_count("landfill")))
      check("balance never went negative", call("get_balance", fi) >= 0, f(call("get_balance", fi)))
      check("a train is sent on once its business is done", e.tick - d.arrived >= 300 and e.tick - d.arrived < 1200, "left after " .. tostring(e.tick - d.arrived) .. " ticks; its own wait was 3600")
    end
  end
end)

local function water_test(tick)
  local w, t = storage.water, storage.t.water
  local tr = t.la.train
  local water, dry = call("get_water", t.la)
  if w.phase == "running" and dry then
    w.phase = "dry"; w.t0 = tick; w.x0 = t.la.position.x
    L("water: engine ran dry at tick", tostring(tick), "x", f(t.la.position.x), "speed", f(tr.speed))
  elseif w.phase == "dry" and tr.speed == 0 then
    w.phase = "stopped"; w.t1 = tick
    local _, dry_b = call("get_water", t.lb)
    check("a train out of water brakes to a stop", dry_b == true and math.abs(t.la.position.x - w.x0) < 40 and math.abs(t.la.position.x) < 60, "stopped " .. f(math.abs(t.la.position.x - w.x0)) .. " tiles on, at x " .. f(t.la.position.x))
    check("its fire is out", t.la.burner.inventory.get_item_count() == 0 and t.la.burner.currently_burning == nil)
  elseif w.phase == "stopped" and tick == w.t1 + 400 then
    check("it stays put while dry", tr.speed == 0 and math.abs(t.la.position.x - storage.t.water.la.position.x) < 0.01)
    local mx = (t.la.position.x + t.lb.position.x) / 2
    local tower = game.surfaces[1].create_entity{name = "gr-water-tower", position = {math.floor(mx) + 0.5, t.la.position.y + 4.5}, force = t.la.force, raise_built = true}
    tower.insert_fluid{name = "water", amount = 3000}
    w.tower = tower; w.phase = "tower"; w.t2 = tick
  elseif w.phase == "tower" then
    local wa, dry_a = call("get_water", t.la)
    if tick == w.t2 + 70 then
      check("a dry engine waits until its tank is half full", dry_a == true and wa == 200 and tr.speed == 0, "water " .. f(wa))
    elseif not dry_a then
      check("an engine beside a water tower takes on water", wa >= 300, "water " .. f(wa) .. " after " .. tostring(tick - w.t2) .. " ticks")
      check("the tower loses what the engines take", near(w.tower.get_fluid_count("water"), 3000 - 2 * wa, 1), f(w.tower.get_fluid_count("water")) .. " left")
      check("the fire is relit with its coal", t.la.burner.inventory.get_item_count() + t.lb.burner.inventory.get_item_count() > 40)
      w.phase = "refilled"
    end
  elseif w.phase == "refilled" and math.abs(tr.speed) > 0.3 then
    check("the watered train sets off again on its schedule", tr.state == defines.train_state.on_the_path or tr.state == defines.train_state.arrive_station)
    w.phase = "done"
  end
end

-- Growth ------------------------------------------------------------------------------------

-- Keep Los Angeles supplied (as players' trains would) and watch it grow.
local function supply_los_angeles()
  local fi = storage.e
  local t = call("get_town", "los-angeles")
  for item, g in pairs(t.goods) do
    if g.rate < 0 and g.stock < g.target * 0.5 then
      call("add_treasury", "los-angeles", 5000)
      call("sell", fi, "los-angeles", item, math.ceil(g.target * 0.6 - g.stock))
    end
  end
end

-- Window test (graphical run only) --------------------------------------------------------------

script.on_event(defines.events.on_player_created, function(e)
  storage.gui_player = e.player_index
  storage.gui_t0 = game.tick
end)

local function gui_test(tick)
  local player = game.get_player(storage.gui_player)
  local dt = tick - storage.gui_t0
  local t = call("get_town", "sacramento")
  if dt == 30 then
    L("GUI player force:", player.force.name, "position", f(player.position.x), f(player.position.y), "inventory:", serpent.line(player.get_main_inventory().get_contents()))
    check("GUI readout present", player.gui.top.gr_hud ~= nil)
    player.teleport({t.position.x + 3, t.position.y + 5})
    player.insert{name = "gr-gold-bar", count = 100}
  elseif dt == 60 then
    player.opened = game.surfaces[1].find_entities_filtered{name = "gr-trading-post", position = t.position, radius = 3}[1]
  elseif dt == 90 then
    check("GUI trading post window opened", player.gui.screen.gr_post ~= nil and player.opened == player.gui.screen.gr_post)
    call("player_trade", player.index, "sacramento", "gr-gold-bar", 0, "sell")
    call("player_trade", player.index, "sacramento", "rail", 100, "buy")
    L("GUI after hand trades: balance", f(call("get_balance", player.force.index)))
  elseif dt == 200 then
    game.take_screenshot{player = player, show_gui = true, show_entity_info = true, path = "gr-post.png", resolution = {1600, 1000}, zoom = 0.75}
  elseif dt == 260 then
    player.opened = nil
  elseif dt == 280 then
    check("GUI window closed", player.gui.screen.gr_post == nil)
    game.take_screenshot{player = player, show_gui = true, path = "gr-town.png", resolution = {1600, 1000}, zoom = 0.5}
    call("open_ledger", player.index)
  elseif dt == 320 then
    check("GUI ledger opened", player.gui.screen.gr_ledger ~= nil)
    game.take_screenshot{player = player, show_gui = true, path = "gr-ledger.png", resolution = {1600, 1000}, zoom = 0.5}
    player.opened = nil
    local claim = call("get_claims")[#call("get_claims")]
    player.teleport({claim.centre.x, claim.centre.y})
  elseif dt == 360 then
    game.take_screenshot{player = player, show_gui = false, path = "gr-claim.png", resolution = {1600, 1000}, zoom = 0.6}
    L("GUI DONE")
  end
end

-- Scenery and wildlife ------------------------------------------------------------------------
-- Things to look at. What is checked is that they are where they should be, and that none of
-- them gets in the way of the game.

local PROPS = {"gr-saguaro", "gr-prickly-pear", "gr-snag", "gr-hoodoo", "gr-skull", "gr-wagon-wreck"}
local DECOR = {"gr-sagebrush", "gr-grass-tuft", "gr-stones", "gr-lupines", "gr-poppies", "gr-sunflowers", "gr-wildflowers"}
local POLES = {"gr-telegraph-pole-1", "gr-telegraph-pole-2", "gr-telegraph-pole-3", "gr-telegraph-pole-4"}

local function wires(pole) return pole.get_wire_connector(defines.wire_connector_id.pole_copper, true).connection_count end

local function scenery_setup()
  local surf = game.surfaces[1]
  local alice = game.forces[storage.a]
  local sc = {}
  storage.sc = sc

  -- the map of the country
  local gf = call("latlon", 0, 0)
  check("a tile's latitude and longitude come back the way they went", near(gf.lat, 38.73, 0.02) and near(gf.lon, -120.40, 0.02), f(gf.lat) .. ", " .. f(gf.lon))
  local parts, wrong = {{38.73, -120.40, "california"}, {39.0, -98.0, "plains"}, {32.2, -110.9, "sonora"}, {38.5, -109.5, "canyon"},
    {40.8, -115.8, "basin"}, {30.3, -97.7, "texas"}, {40.7, -74.0, "east"}, {47.6, -122.3, "northwest"}, {41.1, -104.8, "plains"}}, {}
  for _, p in ipairs(parts) do
    local t = call("tile", p[1], p[2])
    local r = call("region", t.x, t.y)
    if r ~= p[3] then wrong[#wrong + 1] = p[3] .. " came out as " .. tostring(r) end
  end
  check("each part of the country is where it is on the map", #wrong == 0, table.concat(wrong, "; "))

  -- what grows: desert and plains, and nothing on land that is spoken for
  -- (the map generator's ground is different in every game: here nine chunks are laid bare
  -- with one kind of ground and dressed again, so that what grows depends on the place alone)
  local function grown(lat, lon, ground)
    local t = call("tile", lat, lon)
    surf.request_to_generate_chunks(t, 3); surf.force_generate_chunk_requests()
    local cx, cy = math.floor(t.x / 32), math.floor(t.y / 32)
    local area = {{(cx - 1) * 32, (cy - 1) * 32}, {(cx + 2) * 32, (cy + 2) * 32}}
    for _, e in pairs(surf.find_entities(area)) do
      if e.valid and e.type ~= "character" then e.destroy() end
    end
    surf.destroy_decoratives{area = area}
    local tiles = {}
    for x = area[1][1], area[2][1] - 1 do
      for y = area[1][2], area[2][2] - 1 do tiles[#tiles + 1] = {name = ground, position = {x, y}} end
    end
    surf.set_tiles(tiles)
    for x = cx - 1, cx + 1 do
      for y = cy - 1, cy + 1 do call("dress_chunk", x, y) end
    end
    local props, decor = {}, {}
    for _, e in pairs(surf.find_entities_filtered{area = area, name = PROPS}) do props[e.name] = (props[e.name] or 0) + 1 end
    for _, d in pairs(surf.find_decoratives_filtered{area = area, name = DECOR}) do decor[d.decorative.name] = (decor[d.decorative.name] or 0) + 1 end
    return props, decor, t
  end
  local props, decor = grown(32.6, -112.4, "sand-1")
  check("the Sonoran desert has saguaro, prickly pear and sagebrush", (props["gr-saguaro"] or 0) >= 6 and (props["gr-prickly-pear"] or 0) >= 5 and (decor["gr-sagebrush"] or 0) >= 25
    and not decor["gr-sunflowers"], tostring(props["gr-saguaro"]) .. " saguaro, " .. tostring(props["gr-prickly-pear"]) .. " prickly pear, " .. tostring(decor["gr-sagebrush"]) .. " sagebrush")
  local kp, kd, kansas = grown(38.6, -99.4, "grass-1")
  check("the plains have grass and sunflowers and no cactus", (kd["gr-grass-tuft"] or 0) >= 80 and (kd["gr-sunflowers"] or 0) >= 15 and not kp["gr-saguaro"] and not kp["gr-hoodoo"],
    tostring(kd["gr-grass-tuft"]) .. " tufts, " .. tostring(kd["gr-sunflowers"]) .. " sunflowers")
  sc.kansas = kansas
  local cp, cd = grown(38.4, -110.6, "red-desert-1")
  check("the canyon lands have rock pillars and sagebrush", (cp["gr-hoodoo"] or 0) >= 2 and (cd["gr-sagebrush"] or 0) >= 30, tostring(cp["gr-hoodoo"]) .. " pillars, " .. tostring(cd["gr-sagebrush"]) .. " sagebrush")
  local _, paved = grown(38.4, -110.6, "stone-path")
  check("nothing grows on paving", next(paved) == nil)
  local on_land, loose, blocks = 0, 0, 0
  for _, e in pairs(surf.find_entities_filtered{name = PROPS}) do
    if call("zone", e.position) ~= "range" then on_land = on_land + 1 end
    if e.destructible or e.minable_flag or e.force.name ~= "neutral" then loose = loose + 1 end
    if not surf.can_place_entity{name = "wooden-chest", position = e.position, force = alice, build_check_type = defines.build_check_type.manual} then
      -- is it the cactus in the way, or a tree or a rock beside it?
      local p = e.position
      local others = 0
      for _, o in pairs(surf.find_entities_filtered{area = {{p.x - 1.5, p.y - 1.5}, {p.x + 1.5, p.y + 1.5}}}) do
        if o.name:sub(1, 3) ~= "gr-" then others = others + 1 end
      end
      if others == 0 then blocks = blocks + 1 end
    end
  end
  local spoken = 0
  for _, id in ipairs(call("list_towns")) do
    local c = call("get_town", id).position
    spoken = spoken + #surf.find_decoratives_filtered{area = {{c.x - 29, c.y - 29}, {c.x + 29, c.y + 29}}, name = DECOR}
  end
  for _, c in ipairs(call("get_claims")) do
    spoken = spoken + #surf.find_decoratives_filtered{area = {{c.centre.x - c.half, c.centre.y - c.half}, {c.centre.x + c.half, c.centre.y + c.half}}, name = DECOR}
  end
  for _, pc in ipairs(call("get_parcels")) do
    spoken = spoken + #surf.find_decoratives_filtered{area = {{pc.centre.x - pc.half, pc.centre.y - pc.half}, {pc.centre.x + pc.half, pc.centre.y + pc.half}}, name = DECOR}
  end
  check("nothing is scattered over a town, a claim or a parcel", on_land == 0 and spoken == 0, tostring(on_land) .. " standing, " .. tostring(spoken) .. " on the ground")
  check("scenery belongs to nobody, can't be broken or picked up, and blocks no building", loose == 0 and blocks == 0, tostring(loose) .. ", " .. tostring(blocks))

  -- building over it clears it
  local spot = {x = kansas.x + 40.5, y = kansas.y + 40.5}
  local cactus = surf.create_entity{name = "gr-saguaro", position = spot, force = "neutral"}
  surf.create_decoratives{check_collision = false, decoratives = {{name = "gr-sagebrush", position = {spot.x + 0.2, spot.y + 0.2}, amount = 1}}}
  local chest = surf.create_entity{name = "wooden-chest", position = spot, force = alice, raise_built = true}
  check("what stands where a company builds is cleared away", chest ~= nil and not cactus.valid
    and #surf.find_decoratives_filtered{area = {{spot.x - 0.4, spot.y - 0.4}, {spot.x + 0.4, spot.y + 0.4}}, name = DECOR} == 0,
    tostring(chest ~= nil) .. " " .. tostring(cactus.valid) .. " " .. tostring(#surf.find_decoratives_filtered{area = {{spot.x - 0.4, spot.y - 0.4}, {spot.x + 0.4, spot.y + 0.4}}, name = DECOR}))
  chest.destroy()

  -- the telegraph follows a company's straight track
  local bx, by = odd(kansas.x - 60), odd(kansas.y - 60)
  for _, e in pairs(surf.find_entities_filtered{area = {{bx - 12, by - 12}, {bx + 140, by + 110}}, type = {"tree", "simple-entity", "cliff"}}) do e.destroy() end
  local line = {}
  for k = 0, 47 do line[#line + 1] = surf.create_entity{name = "straight-rail", position = {bx, by + 2 * k}, direction = defines.direction.north, force = alice, raise_built = true} end
  local poles = surf.find_entities_filtered{name = POLES, area = {{bx - 4, by - 2}, {bx + 4, by + 98}}}
  local strung, kind = 0, true
  for _, pole in ipairs(poles) do
    if wires(pole) >= 1 then strung = strung + 1 end
    if pole.name ~= "gr-telegraph-pole-1" or pole.destructible or pole.force.name ~= "neutral" then kind = false end
  end
  check("a pole stands every 16 tiles beside straight track, strung to the next", #poles == 6 and strung == 6 and kind, tostring(#poles) .. " poles, " .. tostring(strung) .. " wired")
  local ends, middles = 0, 0
  for _, pole in ipairs(poles) do
    if wires(pole) == 1 then ends = ends + 1 elseif wires(pole) == 2 then middles = middles + 1 end
  end
  check("the wire runs from one end of the line to the other", ends == 2 and middles == 4, tostring(ends) .. " ends, " .. tostring(middles) .. " between")
  for k = 0, 47 do surf.create_entity{name = "straight-rail", position = {bx + 4, by + 2 * k}, direction = defines.direction.north, force = alice, raise_built = true} end
  check("a second track alongside shares the line", surf.count_entities_filtered{name = POLES, area = {{bx - 4, by - 2}, {bx + 10, by + 98}}} == 6)
  check("a pole is in the way of nothing", surf.can_place_entity{name = "wooden-chest", position = poles[1].position, force = alice, build_check_type = defines.build_check_type.manual})
  local with_pole
  for _, rail in ipairs(line) do
    if call("rail_pole", rail) then with_pole = rail break end
  end
  local its = call("rail_pole", with_pole)
  with_pole.destroy{raise_destroy = true}
  check("taking up the rail takes its pole", not its.valid and surf.count_entities_filtered{name = POLES, area = {{bx - 4, by - 2}, {bx + 10, by + 98}}} == 5)
  for k = 0, 39 do surf.create_entity{name = "straight-rail", position = {bx + 30 + 2 * k, by}, direction = defines.direction.east, force = alice, raise_built = true} end
  local across = surf.find_entities_filtered{name = POLES, area = {{bx + 28, by - 4}, {bx + 112, by + 4}}}
  check("track running east and west has its poles to the north, arms the other way", #across == 5 and across[1].name == "gr-telegraph-pole-2" and across[1].position.y < by,
    tostring(#across))
  for k = 0, 23 do surf.create_entity{name = "straight-rail", position = {bx + 40 + 2 * k, by + 90 - 2 * k}, direction = defines.direction.northeast, force = alice, raise_built = true} end
  local slant = surf.find_entities_filtered{name = "gr-telegraph-pole-3", area = {{bx + 36, by + 36}, {bx + 96, by + 96}}}
  check("so has track on the diagonal", #slant >= 2, tostring(#slant))
  local in_town = 0
  for _, id in ipairs(call("list_towns")) do
    local c = call("get_town", id).position
    in_town = in_town + surf.count_entities_filtered{name = POLES, area = {{c.x - 60, c.y - 60}, {c.x + 60, c.y + 60}}}
  end
  check("a town's own track has none", in_town == 0, tostring(in_town))
  -- (the other tests lay their track without telling the mod, so only this test's track has poles yet)
  local here = {{bx - 12, by - 12}, {bx + 140, by + 110}}
  local before = surf.count_entities_filtered{name = POLES, area = here}
  call("set_setting", "gr-telegraph-poles", false)
  local off = surf.count_entities_filtered{name = POLES}
  call("set_setting", "gr-telegraph-poles", true)
  local back = surf.count_entities_filtered{name = POLES, area = here}
  local all = surf.count_entities_filtered{name = POLES}
  local unwired = 0
  for _, pole in pairs(surf.find_entities_filtered{name = POLES, area = here}) do
    if wires(pole) == 0 then unwired = unwired + 1 end
  end
  -- (one more than before: the track alongside now carries the pole of the rail that was taken up)
  check("the map setting takes the telegraph down and puts it up again", off == 0 and before > 10 and back == before + 1 and unwired == 0,
    tostring(before) .. ", " .. tostring(off) .. ", " .. tostring(back) .. "; " .. tostring(unwired) .. " unwired")
  -- the telegraph is the map's own: none beside track on another surface (a planet of the expansion)
  local elsewhere = game.create_surface("gr-test-elsewhere")
  elsewhere.request_to_generate_chunks({bx, by}, 2)
  elsewhere.force_generate_chunk_requests()
  local ground = {}
  for x = bx - 4, bx + 4 do
    for y = by - 4, by + 40 do ground[#ground + 1] = {name = "grass-1", position = {x, y}} end
  end
  elsewhere.set_tiles(ground)
  for _, e in pairs(elsewhere.find_entities_filtered{area = {{bx - 4, by - 4}, {bx + 4, by + 40}}}) do e.destroy() end
  local laid_there = 0
  for k = 0, 17 do
    local r = elsewhere.create_entity{name = "straight-rail", position = {bx, by + 2 * k}, direction = defines.direction.north, force = alice, raise_built = true}
    if r and r.valid then laid_there = laid_there + 1 end
  end
  check("the telegraph follows track on the map's own surface only", laid_there == 18 and elsewhere.count_entities_filtered{name = POLES} == 0,
    tostring(laid_there) .. " rails, " .. tostring(elsewhere.count_entities_filtered{name = POLES}) .. " poles")
  game.delete_surface(elsewhere)

  -- the towns after dark
  local dim, crowded = {}, 0
  for _, id in ipairs(call("list_towns")) do
    local c = call("get_town", id).position
    local lamps = surf.find_entities_filtered{name = "gr-street-lamp", area = {{c.x - 21, c.y - 21}, {c.x + 21, c.y + 21}}}
    if #lamps < 4 then dim[#dim + 1] = id .. " " .. tostring(#lamps) end
    for _, lamp in ipairs(lamps) do
      local p = lamp.position
      crowded = crowded + surf.count_entities_filtered{area = {{p.x - 0.4, p.y - 0.4}, {p.x + 0.4, p.y + 0.4}}} - 1
    end
  end
  check("every town has its street lamps, each standing clear", #dim == 0 and crowded == 0, table.concat(dim, ", ") .. " " .. tostring(crowded) .. " crowded")
  local lit = 0
  for _, name in ipairs({"gr-saloon", "gr-hotel", "gr-church", "gr-bank", "gr-trading-post"}) do
    if prototypes.entity[name] then lit = lit + 1 end
  end
  local sounds = true
  for _, path in ipairs({"gr-whistle", "gr-bell", "gr-crickets", "gr-coyote", "gr-hawk"}) do sounds = sounds and helpers.is_valid_sound_path(path) end
  check("the sounds the scripts play are there", sounds and lit == 5)

  -- an older save catches up
  local lamps_before = surf.count_entities_filtered{name = "gr-street-lamp"}
  local up = call("scenery_upgrade", true)
  local left = call("scenery_work")
  check("a game begun before this version is dressed a few chunks at a time, strung and lit", up.chunks > 100 and left == up.chunks - 6 and up.poles == all
    and up.lamps == lamps_before and surf.count_entities_filtered{name = "gr-street-lamp"} == lamps_before,
    tostring(up.chunks) .. " chunks, " .. tostring(up.poles) .. " poles, " .. tostring(up.lamps) .. " lamps")
  local again = call("scenery_upgrade", false)
  check("and only once", again.chunks == 0 and again.poles == 0 and again.lamps == 0)

  -- what was redrawn works as it did
  local drill, furnace, crate, rail = prototypes.entity["burner-mining-drill"], prototypes.entity["stone-furnace"], prototypes.entity["wooden-chest"], prototypes.entity["straight-rail"]
  check("the redrawn drill, furnace, chest and track are what they were", near(drill.mining_speed, 0.1) and drill.tile_width == 2 and near(furnace.get_crafting_speed(), 1)
    and furnace.tile_width == 2 and crate.get_inventory_size(defines.inventory.chest) == 16 and rail.collision_mask.layers["rail"] == true,
    f(drill.mining_speed) .. " " .. f(furnace.get_crafting_speed()) .. " " .. tostring(crate.get_inventory_size(defines.inventory.chest)))
  local semaphore, chain, halt = prototypes.entity["rail-signal"], prototypes.entity["rail-chain-signal"], prototypes.entity["train-stop"]
  check("the redrawn signals and train stop are what they were", semaphore.type == "rail-signal" and chain.type == "rail-chain-signal"
    and near(semaphore.collision_box.right_bottom.x, 0.2) and near(chain.collision_box.right_bottom.x, 0.2)
    and halt.tile_width == 2 and halt.tile_height == 2 and near(halt.selection_box.right_bottom.x, 0.9))

  -- wildlife
  local beast = prototypes.entity["gr-buffalo"]
  local layers = 0
  for _ in pairs(beast.collision_mask.layers) do layers = layers + 1 end
  check("an animal runs into nothing but water", layers == 1 and beast.collision_mask.layers["gr_wildlife"] == true
    and prototypes.tile["water"].collision_mask.layers["gr_wildlife"] == true and prototypes.tile["grass-1"].collision_mask.layers["gr_wildlife"] == nil
    and prototypes.entity["locomotive"].collision_mask.layers["gr_wildlife"] == nil and prototypes.entity["character"].collision_mask.layers["gr_wildlife"] == nil)
  local hx, hy = kansas.x + 70.5, kansas.y - 50.5
  for _, e in pairs(surf.find_entities_filtered{area = {{hx - 60, hy - 60}, {hx + 60, hy + 60}}, type = {"tree", "simple-entity", "cliff"}}) do e.destroy() end
  local id = call("wild_spawn", "buffalo", hx, hy)
  local herd = id and call("wild_herd", id)
  sc.herd, sc.hx, sc.hy = id, hx, hy
  local sound, blocking = true, 0
  for _, e in ipairs(herd and herd.members or {}) do
    if e.destructible or e.force.name ~= "neutral" or e.name:find("running") then sound = false end
    if not surf.can_place_entity{name = "wooden-chest", position = e.position, force = alice, build_check_type = defines.build_check_type.manual} then blocking = blocking + 1 end
    if not surf.can_place_entity{name = "straight-rail", position = {odd(e.position.x), odd(e.position.y)}, direction = defines.direction.north, force = alice, build_check_type = defines.build_check_type.manual} then blocking = blocking + 1 end
  end
  check("a herd of buffalo on the plains", herd ~= nil and #herd.members >= 5 and #herd.members <= 13 and herd.state == "graze" and sound, herd and tostring(#herd.members))
  check("an animal is in the way of no building and no track", blocking == 0, tostring(blocking))
  local sacramento = call("get_town", "sacramento").position
  local sea = call("tile", 37.77, -122.42)
  check("no herd is put down in a town, on a claim, or in the sea", call("wild_spawn", "horse", sacramento.x + 5.5, sacramento.y + 5.5) == nil
    and call("wild_spawn", "horse", 3.5, 3.5) == nil and call("wild_spawn", "horse", sea.x - 200.5, sea.y) == nil)
  call("wild_keep", id)          -- nobody is playing: without this the herd would be taken away at once
  sc.ran = call("wild_scare", id, hx - 4, hy)
  local hawk = call("add_hawk", hx, hy + 30)
  local weed = call("add_weed", hx, hy + 20, 0.1, 0.01)
  sc.hawk, sc.weed = hawk, weed
  sc.hawk_at, sc.weed_at = hawk.body.target.position, weed.body.target.position
end

local function scenery_checks()
  local surf = game.surfaces[1]
  local sc = storage.sc
  local herd = call("wild_herd", sc.herd)
  local running, far, hurt = 0, 1e9, 0
  for _, e in ipairs(herd.members) do
    if e.valid and e.name:find("%-running$") then running = running + 1 end
    if e.valid then
      far = math.min(far, math.sqrt((e.position.x - sc.hx) ^ 2 + (e.position.y - sc.hy) ^ 2))
      e.damage(5000, game.forces.player)
      if not e.valid or e.health < e.max_health then hurt = hurt + 1 end
    end
  end
  check("a frightened herd runs, and runs away from what frightened it", sc.ran == true and herd.state == "flee" and running == #herd.members and far > 15 and herd.x > sc.hx,
    tostring(running) .. " running, the nearest " .. f(far) .. " tiles off")
  check("an animal can't be hurt", hurt == 0, tostring(hurt))
  local h, w = sc.hawk, sc.weed
  local moved = h.body.valid and (h.body.target.position.x ~= sc.hawk_at.x or h.body.target.position.y ~= sc.hawk_at.y)
  check("a hawk circles, its shadow under it", moved and h.shadow.valid and h.shadow.target.position.y > h.body.target.position.y)
  check("a tumbleweed rolls with the wind", w.body.valid and w.body.target.position.x > sc.weed_at.x + 10, w.body.valid and f(w.body.target.position.x - sc.weed_at.x) or "gone")
  call("wild_calm", sc.herd)
  call("wild_tick")
  herd = call("wild_herd", sc.herd)
  local grazing = 0
  for _, e in ipairs(herd.members) do
    if e.valid and not e.name:find("running") and not e.destructible then grazing = grazing + 1 end
  end
  check("and settles to graze again", herd.state == "graze" and grazing == #herd.members and grazing >= 5, tostring(grazing))
  call("wild_keep", sc.herd, false)
  call("wild_tick")
  check("a herd is taken away when nobody is near", call("wild_herd", sc.herd) == nil and call("wild_herds") == 0 and surf.count_entities_filtered{type = "unit"} == 0)
  -- the herds are looked after in turns, by their numbers, not all on one tick
  local h1, h2 = call("wild_spawn", "buffalo", sc.hx, sc.hy), call("wild_spawn", "horse", sc.hx, sc.hy - 30)
  local turns_ok = false
  if h1 and h2 then
    call("wild_keep", h1); call("wild_keep", h2)
    call("wild_scare", h1, sc.hx - 4, sc.hy); call("wild_scare", h2, sc.hx - 4, sc.hy - 30)
    call("wild_calm", h1); call("wild_calm", h2)
    call("wild_tend_turn", h1 % 12, 12)
    local first = call("wild_herd", h1).state == "graze" and call("wild_herd", h2).state == "flee"
    call("wild_tend_turn", h2 % 12, 12)
    turns_ok = first and call("wild_herd", h2).state == "graze" and h1 % 12 ~= h2 % 12
    call("wild_keep", h1, false); call("wild_keep", h2, false)
    call("wild_tick")
  end
  check("the herds are looked after in turns", turns_ok and call("wild_herds") == 0, tostring(h1) .. " " .. tostring(h2))
  local id = call("wild_spawn", "horse", sc.hx, sc.hy)
  call("wild_keep", id)
  call("add_hawk", sc.hx, sc.hy)
  call("set_setting", "gr-wildlife", false)
  local hawks, weeds = call("flyers")
  check("the map setting takes the wildlife away", id ~= nil and surf.count_entities_filtered{type = "unit"} == 0 and hawks == 0 and weeds == 0)
  call("set_setting", "gr-wildlife", true)
end

-- Driver --------------------------------------------------------------------------------------

-- A water tower's fee: Bob owns a tower between Dave's track and his own. Run in one tick, with
-- every balance put back, so the toll tests' sums are untouched.
local function fee_test()
  local surf = game.surfaces[1]
  local b, d = game.forces[storage.b], game.forces[storage.d]
  -- a corner of the train tests' cleared ground that nothing else uses
  local y, x = FIELD.y - 10, 117
  line(surf, y, x - 10, x + 10, function() return d end)
  line(surf, y - 8, x - 10, x + 10, function() return b end)
  local theirs = surf.create_entity{name = "locomotive", position = {x, y}, direction = defines.direction.east, force = d}
  local own = surf.create_entity{name = "locomotive", position = {x, y - 8}, direction = defines.direction.east, force = b}
  local tower = surf.create_entity{name = "gr-water-tower", position = {x + 0.5, y - 4.5}, force = b}
  call("register_locomotive", theirs); call("register_locomotive", own)
  tower.insert_fluid{name = "water", amount = 5000}
  local b0, d0 = call("get_balance", storage.b), call("get_balance", storage.d)
  local ab0, ad0 = call("get_account", storage.b), call("get_account", storage.d)

  local fee = call("tower_fee", tower)
  check("a water tower charges the usual fee until its owner sets another", near(fee, 0.02, 0.0001), f(fee))
  local ok, why = call("set_tower_fee", tower, storage.d, 0)
  check("only a tower's owner sets its fee", ok == false and why == "not-your-tower" and near(call("tower_fee", tower), 0.02, 0.0001), tostring(why))

  -- a cut is in force at once, and a rival's engine pays it for what it takes
  call("set_tower_fee", tower, storage.b, 0.01)
  reset_balance(storage.d, 100)
  call("set_water", theirs, 0)
  local paid = call("top_up_water", theirs)
  local water = call("get_water", theirs)
  local ad1, ab1 = call("get_account", storage.d), call("get_account", storage.b)
  check("a rival's engine pays the tower's own fee for its water", near(water, 200, 0.01) and #paid == 1 and near(paid[1].cost, 2)
    and near(call("get_balance", storage.d), 98) and near(ad1.water_paid - ad0.water_paid, 2) and near(ab1.water_earned - ab0.water_earned, 2),
    f(water) .. " water for " .. f(paid[1] and paid[1].cost or 0) .. "; Dave has " .. f(call("get_balance", storage.d)))

  -- the owner's own engines drink free
  call("set_water", own, 0)
  local before = call("get_balance", storage.b)
  paid = call("top_up_water", own)
  check("the owner's own engines pay nothing at its tower", near(call("get_water", own), 200, 0.01) and #paid == 0 and near(call("get_balance", storage.b), before))

  -- a raise waits out its notice; the map setting caps it
  call("set_tower_fee", tower, storage.b, 0.05)
  local now, pending, from = call("tower_fee", tower)
  check("a raise in a tower's fee waits out its notice", near(now, 0.01, 0.0001) and near(pending or 0, 0.05, 0.0001) and from == game.tick + 5 * 3600,
    f(now) .. " now, " .. f(pending) .. " from tick " .. tostring(from))
  call("set_tower_fee", tower, storage.b, 5)
  now, pending = call("tower_fee", tower)
  call("set_setting", "gr-water-fee-cap", 0.005)
  local capped = call("tower_fee", tower)
  call("set_setting", "gr-water-fee-cap", 0.1)
  check("no tower charges more than the map setting allows", near(pending or 0, 0.1, 0.0001) and near(capped, 0.005, 0.0001), f(pending) .. ", then " .. f(capped))
  call("set_tower_fee", tower, storage.b, 0.03)
  now, pending = call("tower_fee", tower)
  check("a raise set again replaces the one waiting", near(now, 0.01, 0.0001) and near(pending or 0, 0.03, 0.0001), f(now) .. " now, " .. f(pending))

  -- leave nothing standing at the tower to drink from it later
  theirs.destroy(); own.destroy()
  tower.clear_fluid_inside()
  storage.fee_tower = tower
  reset_balance(storage.b, b0); reset_balance(storage.d, d0)
end

-- The ending: each goal is won once, by the right company, and the game goes on. Run in one
-- tick, long after the start, with the goal set back to none afterwards.
local function goal_test()
  local function set(name, value) call("set_setting", name, value) end
  call("goal_reset")
  set("gr-goal", "none")
  check("with no goal, nobody wins", call("goal_check") == nil)

  local rank = call("ranking")
  set("gr-goal-fortune", 1000000000)
  set("gr-goal", "fortune")
  local early = call("goal_check")
  set("gr-goal-fortune", 1000)
  local won = call("goal_check")
  local again = call("goal_check")
  check("a fortune is won by the first company to make it, once", early == nil and won ~= nil and won.name == rank[1].name and won.goal.kind == "fortune"
    and #won.standings == #rank and again == nil and call("goal_won") ~= nil, won and won.name or "nobody")
  set("gr-goal-fortune", 2000)
  local fresh = call("goal_won") == nil
  won = call("goal_check")
  check("a goal set afresh is a new race", fresh and won ~= nil and won.goal.target == 2000)

  set("gr-goal-hours", 1000)
  set("gr-goal", "books-close")
  local open = call("goal_check")
  set("gr-goal-hours", 0.25)
  won = call("goal_check")
  check("when the books close, the richest company wins", open == nil and won ~= nil and won.name == rank[1].name and won.goal.kind == "books-close",
    won and won.name or "nobody")

  call("goal_reset")
  set("gr-goal", "last-spike")
  local tr, other = storage.t.toll.la.train, storage.t.thirst.la.train
  if not (tr and tr.valid and other and other.valid) then
    check("the last spike: the first train to run from one ocean to the other", false, "the test trains are gone")
    tr = nil
  end
  if tr then
    call("goal_arrived", tr, "los-angeles")
    call("goal_arrived", tr, "seattle")
    call("goal_arrived", other, "new-york")
    local same_coast = call("goal_check")
    call("goal_arrived", tr, "new-york")
    won = call("goal_check")
    check("the last spike: the first train to run from one ocean to the other", same_coast == nil and won ~= nil and won.force_index == storage.d
      and won.from == "seattle" and won.to == "new-york", won and (won.name .. " from " .. tostring(won.from) .. " to " .. tostring(won.to)) or "nobody")
  end

  set("gr-goal", "none")
  set("gr-goal-fortune", 100000)
  set("gr-goal-hours", 6)
  call("goal_reset")
end

-- The main menu's scenes can only be seen in a window, but what they are made of can be checked
-- here: each scene's own script is run on a spare surface, and its track, stops and train looked
-- at before anything moves. The surface is thrown away again in the same tick.
local MENU_SCENES = require("__GoldRush__.prototypes.menu_scenes")
local function menu_checks()
  local scenes = MENU_SCENES
  local cars = {gr_virginia_city = 6, gr_prairie = 6, gr_water_stop = 4}
  local stops = {gr_virginia_city = 2, gr_prairie = 1, gr_water_stop = 2}
  local surf = game.create_surface("gr-menu-test")
  local names = {}
  for name in pairs(scenes) do names[#names + 1] = name end
  table.sort(names)
  check("the main menu has its three scenes", #names == 3, table.concat(names, ", "))
  local RD, RC = defines.rail_direction, defines.rail_connection_direction
  for _, name in ipairs(names) do
    local src, swapped = scenes[name]:gsub("game%.surfaces%[1%]", 'game.surfaces["gr-menu-test"]')
    local run, err = load(src, "=" .. name)
    local ok, why = false, err
    if run then ok, why = pcall(run) end
    check("menu scene " .. name .. " builds without an error", swapped == 1 and ok, tostring(why))
    local rails = surf.find_entities_filtered{type = "straight-rail"}
    local level, open_ends, row = 0, 0, {}
    for _, r in pairs(rails) do
      if r.direction == defines.direction.east then level = level + 1 end
      row[r.position.y] = true
      for _, d in ipairs({RD.front, RD.back}) do
        if not r.get_connected_rail{rail_direction = d, rail_connection_direction = RC.straight} then open_ends = open_ends + 1 end
      end
    end
    check("menu scene " .. name .. ": the rails make one line from end to end", #rails > 100 and level == #rails and open_ends == 2 and table_size(row) == 1,
      #rails .. " rails, " .. level .. " lying east to west, " .. open_ends .. " open ends, " .. table_size(row) .. " rows")
    local on_track = 0
    local found = surf.find_entities_filtered{type = "train-stop"}
    for _, st in pairs(found) do
      if st.connected_rail then on_track = on_track + 1 end
    end
    check("menu scene " .. name .. ": its stops stand beside the track", #found == stops[name] and on_track == #found, #found .. " stops, " .. on_track .. " beside track")
    local trains = game.train_manager.get_trains{surface = surf}
    local t = trains[1]
    local first = t and t.schedule and t.schedule.records[1] and t.schedule.records[1].station
    local bound = t and t.path_end_stop and t.path_end_stop.backer_name
    check("menu scene " .. name .. ": one whole train, under way to its first stop",
      #trains == 1 and #t.carriages == cars[name] and not t.manual_mode and t.has_path and t.state == defines.train_state.on_the_path and bound == first,
      #trains .. " trains" .. (t and (", " .. #t.carriages .. " cars, state " .. t.state .. ", path " .. tostring(t.has_path) .. ", bound for " .. tostring(bound) .. ", first stop " .. tostring(first)) or ""))
    for _, e in pairs(surf.find_entities_filtered{}) do
      if e.valid then e.destroy() end
    end
  end
  game.delete_surface(surf)
end

script.on_event(defines.events.on_tick, function(e)
  local tick = e.tick
  if storage.gui_player then gui_test(tick) end
  if not storage.started then
    storage.started = true
    world_checks()
    company_checks()
    economy_checks()
    land_checks()
    prospect_checks()
    auction_checks()
    loan_checks()
    store_checks()
    industry_setup()
    train_setup()
    menu_checks()
    return
  end
  if storage.water.phase ~= "done" then water_test(tick) end
  do
    local d = storage.dock
    local function inside(tr)
      local function at(p) return math.abs(p.x - d.centre.x) <= 23.5 and math.abs(p.y - d.centre.y) <= 23.5 end
      return at(tr.front_stock.position) or at(tr.back_stock.position)
    end
    local ia, ic = inside(storage.t.dock.la.train), inside(storage.t.rival.la.train)
    if ia and ic then d.both = d.both + 1 end
    if ia then d.ticks_a = (d.ticks_a or 0) + 1 end
    if ic then d.ticks_c = (d.ticks_c or 0) + 1 end
  end
  if tick % 3600 == 0 then supply_los_angeles() end
  if storage.mixed and storage.mixed.drill and not storage.mixed.t0 then storage.mixed.t0 = tick end
  -- (a drill digs ten from one tile and then turns to the next: the eleventh is the first of another ore)
  if storage.mixed and storage.mixed.t0 and tick == storage.mixed.t0 + 6700 then
    storage.mixed.ticks = 6700
    mixed_checks()
  end
  if tick == 500 then train_rule_setup() end
  if tick == 520 then train_rule_checks() end
  if tick == 540 then rescue_setup() end
  if tick == 560 then rescue_checks() end
  if tick == 590 then fee_test() end
  if tick == 600 then car_setup() end
  if tick == 1200 then car_checks() end
  if tick == 1300 then couple_setup(tick) end
  if tick == 1400 then scenery_setup() end
  if tick == 1700 then scenery_checks() end
  if tick == 1750 then conveyor_setup() end
  if tick == 2800 then conveyor_checks() end
  if storage.couple and not storage.couple.done then couple_test(tick) end
  if storage.works and tick == storage.works.tick + 3720 then industry_checks() end
  if tick == 400 then
    local t = storage.t.thirst
    local wa, wb = call("get_water", t.la), call("get_water", t.lb)
    check("a thirstier engine uses more water over the same ground", (600 - wa) > 40 and near((800 - wb) / (600 - wa), 1.5, 0.01),
      "American used " .. f(600 - wa) .. ", Consolidation " .. f(800 - wb))
  end
  if tick == 3000 then
    local jams = call("find_jams")
    check("track that joins a way out to a way in unsignalled is noticed", jams.denver ~= nil and jams.denver[storage.a] == true and jams.denver[storage.c] == true and jams.sacramento == nil)
    -- Alice puts a signal on her loop; Carol doesn't
    local re = rail_end(storage.leg_a, defines.direction.north)
    local loc = re.out_signal_location
    local sig = game.surfaces[1].create_entity{name = "rail-signal", position = loc.position, direction = loc.direction, force = game.forces[storage.a]}
    jams = call("find_jams")
    check("a signal between them puts it right", sig ~= nil and jams.denver ~= nil and jams.denver[storage.a] == nil and jams.denver[storage.c] == true)
    -- the game looks at one town's station a tick, and at every town once in thirty seconds
    local seen, twice, clash = {}, 0, 0
    for t = 0, 1799 do
      local id = call("jam_town_at", t)
      if id then
        if seen[id] then twice = twice + 1 end
        seen[id] = true
        if t % 5 == 0 or t % 2 == 1 then clash = clash + 1 end   -- on a meter's tick, or on a tick of the jobs of the second
      end
    end
    local one = call("find_jams_at", "denver")
    check("each town's station is looked over once in thirty seconds, one town to a tick", table_size(seen) == #call("list_towns") and twice == 0 and clash == 0
      and one ~= nil and one[storage.a] == nil and one[storage.c] == true and call("find_jams_at", "sacramento") == nil,
      tostring(table_size(seen)) .. " towns, " .. tostring(twice) .. " twice, " .. tostring(clash) .. " on a busy tick")
  end
  if tick == 6600 then station_turn_checks() end
  if tick == 6500 then
    -- the windows, driven by a stand-in player inside GoldRush itself
    local out = remote.call("GoldRushWindows", "run")
    for _, r in ipairs(out.results) do check(r.name, r.ok, r.detail) end
    L("LOCALE " .. table.concat(out.locale, " "))
  end
  if tick == 6000 then
    local t = storage.t.tender
    check("the tender keeps the fireboxes stoked", (storage.tender_arrivals or 0) >= 5 and t.mid.get_item_count("coal") < 100 and t.la.burner.inventory.get_item_count() + t.lb.burner.inventory.get_item_count() > 0, tostring(storage.tender_arrivals) .. " arrivals, " .. tostring(t.mid.get_item_count("coal")) .. " coal left in the tender")
    check("toll test ran", (storage.toll_arrivals or 0) >= 4)
    local d = storage.dock
    check("station test ran", d.first == true and d.visits >= 3 and d.rival_visits >= 3, tostring(d.visits) .. " and " .. tostring(d.rival_visits) .. " visits")
    check("only one train is ever inside the town", d.both == 0 and (d.ticks_a or 0) > 500 and (d.ticks_c or 0) > 500, tostring(d.ticks_a) .. " and " .. tostring(d.ticks_c) .. " ticks inside, " .. tostring(d.both) .. " together")
    local paid_a, paid_c = call("get_account", storage.a).dues_paid, call("get_account", storage.c).dues_paid
    check("dues are charged for every second inside the loop", near(paid_a, (d.ticks_a or 0) / 60 * 0.2, 0.5) and near(paid_c, (d.ticks_c or 0) / 60 * 0.2, 0.5), "Alice " .. f(paid_a) .. " for " .. f((d.ticks_a or 0) / 60) .. " s, Carol " .. f(paid_c) .. " for " .. f((d.ticks_c or 0) / 60) .. " s")
    local cc = call("get_account", storage.c)
    check("dues a company can't pay go on its loan", cc.balance == 0 and near(cc.loan, paid_c - 2, 0.02), "Carol owes " .. f(cc.loan))
    check("water test finished", storage.water.phase == "done", storage.water.phase)
    check("coupling test finished", storage.couple ~= nil and storage.couple.done == true)
    local s = storage.store
    local dd = call("get_depot", s.depot)
    local tr = storage.t.store.la.train
    check("an order without a price limit doesn't run at a store", tr.get_item_count("iron-plate") == 0 and s.depot.get_item_count("iron-plate") == 20)
    check("a train trades at another company's depot on its standing orders", s.visits >= 2 and tr.get_item_count("coal") == 40 and tr.get_item_count("gr-lumber") == 10
      and s.depot.get_item_count("coal") == 60 and s.depot.get_item_count("gr-lumber") == 50,
      tostring(s.visits) .. " visits; train has " .. tostring(tr.get_item_count("coal")) .. " coal and " .. tostring(tr.get_item_count("gr-lumber")) .. " lumber")
    check("the depot's owner is paid and pays", dd.sold == 80 and dd.bought == 250, f(dd.sold) .. " sold, " .. f(dd.bought) .. " bought")
    local ae = call("get_account", storage.a)
    check("the visiting train pays the owner's toll as well", ae.tolls_paid > 10, f(ae.tolls_paid))
  elseif tick == 40000 then
    local rank = call("ranking")
    for i, r in ipairs(rank) do L("   rank", tostring(i), r.name, "net worth", f(r.worth.total), "cash", f(r.worth.cash), "land", f(r.worth.land), "property", f(r.worth.property)) end
    -- the first five claims; the sixth belongs to the window tests' company
    local far, cl = 0, call("get_claims")
    for i = 1, 5 do
      local c = cl[i]
      far = math.max(far, math.sqrt(c.centre.x ^ 2 + c.centre.y ^ 2))
      for j = i + 1, #cl do
        if math.abs(c.centre.x - cl[j].centre.x) < 48 and math.abs(c.centre.y - cl[j].centre.y) < 48 then far = 1e9 end
      end
    end
    -- (0.9.0 put starter parcels and hubs round the gold field, which claims keep clear of: the
    -- fifth claim of a game that still hands them out now lies a little farther off)
    check("five claims sit close together without overlapping", #cl == 6 and far < 160, "farthest " .. f(far) .. " km from the first")
  check("leaderboard counts land and railroad property", rank[1].name == "Alice" and rank[1].worth.land == 250 and rank[1].worth.property > 1000)
  elseif tick == 60000 then
    goal_test()
    local fee, pending = call("tower_fee", storage.fee_tower)
    check("a raise comes into force once its notice is up", near(fee, 0.03, 0.0001) and pending == nil, f(fee))
  elseif tick == 78000 then
    local t = call("get_town", "los-angeles")
    check("a supplied town grows", t.level == 2, "Los Angeles is level " .. tostring(t.level) .. " after " .. f(tick / 3600) .. " minutes")
    check("a bigger town makes more", near(t.goods["gr-whiskey"].rate, 10), f(t.goods["gr-whiskey"].rate) .. " whiskey a minute")
    check("an unsupplied town does not grow", call("get_town", "pittsburgh").level == 1)
    local erin = call("get_account", storage.e)
    check("the town's purse goes to the company that supplied it", erin.bonus_earned == 400 and erin.supplied > 1000, "purse " .. f(erin.bonus_earned) .. ", supplied " .. f(erin.supplied))
    check("a new count of suppliers starts with each level", next(t.suppliers) ~= nil and call("get_account", storage.a).bonus_earned == 0)
    check("a town says what it is short of", #call("get_town", "pittsburgh").shortages > 0 and #t.shortages == 0, table.concat(call("get_town", "pittsburgh").shortages, ","))
    L("DONE")
  end
end)
