-- Window tests. GoldRush loads this file into its own Lua state when this test mod is enabled
-- (see the end of GoldRush's control.lua), so the real window code runs against the real game
-- state, with a stand-in player from guimock.lua in place of a real one.
--
-- A headless game has no players, so this is the only way to run the window code at all. It
-- proves the code runs without errors and does what the buttons say. It can't show how a window
-- looks; that still needs a person in the real game.
local Mock = require("__gr-test__/guimock")

return function(m)
  local C, E, F, G, Land, Depot, M, T, S, W = m.C, m.E, m.F, m.G, m.Land, m.Depot, m.M, m.T, m.S, m.W
  local A, P = m.A, m.P
  local results
  local function check(name, ok, detail) results[#results + 1] = {name = name, ok = ok and true or false, detail = detail} end
  -- Run one test; an error inside it is a failure with the error as its detail.
  local function test(name, fn)
    local ok, a, b = pcall(fn)
    if not ok then check(name, false, tostring(a)) elseif a ~= nil then check(name, a, b) end
  end
  local function f(x) return string.format("%.2f", x) end

  local function run()
    results = {}
    local surf = game.surfaces[1]
    local force = F.create("Window Tester", true)
    local fi = force.index
    E.add_balance(fi, 5000 - E.balance(fi))
    local sac = storage.towns["sacramento"]
    local player = Mock.new_player(9001, force, {x = sac.position.x + 3, y = sac.position.y + 5})
    G.stand_ins[player.index] = player
    local function stand_at(town_id)
      local p = storage.towns[town_id].position
      player.position = {x = p.x + 3, y = p.y + 5}
      player.character.position = player.position
    end
    local function post() return player.gui.screen.gr_post end
    local function ledger() return player.gui.screen.gr_ledger end

    test("windows: the readout shows the balance and follows it", function()
      G.create_hud(player)
      local label = player.gui.top.gr_hud.gr_balance
      local before = label.caption[2]
      E.add_balance(fi, 1234.5)
      G.update_balance(force)
      return before == "5,000.00" and label.caption[2] == "6,234.50" and player.gui.relative.gr_train_water ~= nil,
        tostring(before) .. " then " .. tostring(label.caption[2])
    end)

    test("windows: the water gauge beside an open train", function()
      local loco = surf.find_entities_filtered{type = "locomotive", limit = 1}[1]
      player.opened, player.opened_gui_type = loco, defines.gui_type.entity
      G.refresh_player(player)
      local inner = player.gui.relative.gr_train_water.inner
      local share = inner.bar.value
      player.opened, player.opened_gui_type = nil, nil
      return share >= 0 and share <= 1 and inner.amount.caption[1] == "gold-rush.water-amount" and inner.range.caption[1] == "gold-rush.water-range",
        "bar at " .. f(share)
    end)

    test("windows: the water gauge while riding", function()
      local loco = surf.find_entities_filtered{type = "locomotive", limit = 1}[1]
      player.vehicle = loco
      G.refresh_player(player)
      local shown = player.gui.left.gr_ride_water ~= nil
      G.refresh_player(player)   -- a second pass updates the gauge rather than building it
      player.vehicle = nil
      G.refresh_player(player)
      return shown and player.gui.left.gr_ride_water == nil
    end)

    test("windows: every town's trading post opens on every tab", function()
      local n = 0
      for _, def in ipairs(C.TOWNS) do
        stand_at(def.id)
        for tab = 1, def.bank and 4 or 2 do
          G.open_post(player, def.id, tab)
          G.refresh_player(player)
          local st = storage.gui[player.index]
          if not (post() and post().valid and #st.tabs.tabs == (def.bank and 4 or 2) and player.opened == post()) then
            return false, def.name .. " tab " .. tab
          end
          n = n + 1
        end
        G.close_post(player)
        if post() then return false, def.name .. " did not close" end
      end
      return true, n .. " pages"
    end)

    test("windows: clicking a trading post opens its window, Esc closes it", function()
      stand_at("sacramento")
      local entity = surf.find_entities_filtered{name = "gr-trading-post", position = sac.position, radius = 4}[1]
      G.on_gui_opened({gui_type = defines.gui_type.entity, entity = entity, player_index = player.index})
      local opened = post() ~= nil and storage.gui[player.index].market == "sacramento"
      G.on_gui_closed({element = post(), player_index = player.index})
      return opened and post() == nil and storage.gui[player.index] == nil
    end)

    test("windows: buying and selling by hand", function()
      stand_at("sacramento")
      player.inventory.insert{name = "gr-gold-bar", count = 10}
      G.open_post(player, "sacramento")
      local before = E.balance(fi)
      G.on_gui_click({element = Mock.find(post(), {gr = "sell", item = "gr-gold-bar", n = 0}), player_index = player.index})
      local sold = player.inventory.get_item_count("gr-gold-bar") == 0 and E.balance(fi) > before
      local mid = E.balance(fi)
      G.on_gui_click({element = Mock.find(post(), {gr = "buy", item = "coal", n = 10}), player_index = player.index})
      local bought = player.inventory.get_item_count("coal") == 10 and E.balance(fi) < mid
      local shown = player.gui.top.gr_hud.gr_balance.caption[2] == G.money(E.balance(fi))
      return sold and bought and shown, "sold " .. tostring(sold) .. ", bought " .. tostring(bought) .. ", readout " .. tostring(shown)
    end)

    test("windows: standing orders are set from the window", function()
      local root = post()
      local box = Mock.find(root, {gr = "order", item = "coal", field = "buy"})
      local qty = Mock.find(root, {gr = "order", item = "coal", field = "buy_qty"})
      local max = Mock.find(root, {gr = "order", item = "coal", field = "buy_max"})
      box.state = true
      G.on_gui_checked_state_changed({element = box, player_index = player.index})
      local o = E.order(fi, "sacramento", "coal")
      -- a number isn't acted on while it is being typed: "1", "12", "120"
      for _, text in ipairs({"1", "12", "120"}) do
        qty.text = text
        G.on_gui_text_changed({element = qty, player_index = player.index})
      end
      G.apply_edits(false)
      local waited = (o.buy_qty or 0) == 0
      G.on_gui_confirmed({element = qty, player_index = player.index})
      max.text = "3.5"
      G.on_gui_text_changed({element = max, player_index = player.index})
      G.on_gui_confirmed({element = max, player_index = player.index})
      -- a window rebuilt under the player forgets a half-typed number
      qty.text = "9"
      G.on_gui_text_changed({element = qty, player_index = player.index})
      G.open_post(player, "sacramento", 2)
      G.apply_edits(true)
      local dropped = o.buy_qty == 120
      -- a click on anything else settles it
      qty = Mock.find(post(), {gr = "order", item = "coal", field = "buy_qty"})
      qty.text = "130"
      G.on_gui_text_changed({element = qty, player_index = player.index})
      box = Mock.find(post(), {gr = "order", item = "coal", field = "buy"})
      G.on_gui_checked_state_changed({element = box, player_index = player.index})
      local clicked = o.buy_qty == 130
      qty.text = "120"
      G.on_gui_text_changed({element = qty, player_index = player.index})
      G.on_gui_confirmed({element = qty, player_index = player.index})
      return o.buy == true and waited and dropped and clicked and o.buy_qty == 120 and o.buy_max == 3.5 and storage.gui_edits[player.index] == nil,
        "waited " .. tostring(waited) .. ", dropped " .. tostring(dropped) .. ", clicked " .. tostring(clicked) .. ", quantity " .. tostring(o.buy_qty)
    end)

    test("windows: an absurd number typed into a field is ignored", function()
      local st = storage.gui[player.index]
      local owed = E.account(fi).loan
      local n = #Mock.used.flying
      st.bank.field.text = string.rep("9", 400)
      G.on_gui_click({element = Mock.find(post(), {gr = "borrow"}), player_index = player.index})
      -- in an order, an absurd number leaves the limit as it was; only an empty field clears it
      local o = E.order(fi, "sacramento", "coal")
      local max = Mock.find(post(), {gr = "order", item = "coal", field = "buy_max"})
      local function type_in(text)
        max.text = text
        G.on_gui_text_changed({element = max, player_index = player.index})
        G.on_gui_confirmed({element = max, player_index = player.index})
      end
      type_in("3000000000")
      local kept = o.buy_max == 3.5 and max.text == "3.5"
      type_in("")
      local cleared = o.buy_max == nil
      type_in("3.5")
      return E.account(fi).loan == owed and Mock.used.flying[n + 1] == "gold-rush.bad-amount" and G.money(1 / 0) == "?" and G.money(0 / 0) == "?"
        and kept and cleared and o.buy_max == 3.5, "kept " .. tostring(kept) .. ", cleared " .. tostring(cleared)
    end)

    test("windows: the bank tab lends and takes repayment", function()
      local st = storage.gui[player.index]
      st.bank.field.text = "400"
      G.on_gui_click({element = Mock.find(post(), {gr = "borrow"}), player_index = player.index})
      local owed = E.account(fi).loan
      st = storage.gui[player.index]
      st.bank.field.text = "150"
      G.on_gui_click({element = Mock.find(post(), {gr = "repay"}), player_index = player.index})
      local after = E.account(fi).loan
      G.on_gui_click({element = Mock.find(post(), {gr = "repay-all"}), player_index = player.index})
      return owed == 400 and after == 250 and E.account(fi).loan == 0 and st.bank.owed.caption[1] == "gold-rush.loan-owed",
        f(owed) .. ", " .. f(after) .. ", " .. f(E.account(fi).loan)
    end)

    local deed
    test("windows: the land office has a parcel prospected for a fee and shows what was found", function()
      for _, def in ipairs(C.PARCELS) do
        local p = storage.parcels[def.id]
        if p and not p.open and not p.owner and not p.laid and P.mineral(def.id) and def.price < 1000 then deed = def break end
      end
      local before, town = E.balance(fi), storage.towns["sacramento"].treasury
      local button = Mock.find(post(), {gr = "parcel-survey", parcel = deed.id})
      local offered = button ~= nil and button.tags.fee == P.fee(deed.id)
      G.on_gui_click({element = button, player_index = player.index})
      local known = P.known(fi, deed.id) and P.assay(fi, deed.id) ~= nil
      local paid = E.balance(fi) == before - P.fee(deed.id) and storage.towns["sacramento"].treasury == town + P.fee(deed.id)
      -- the window is drawn again: the assay stands where the button was
      local gone = Mock.find(post(), {gr = "parcel-survey", parcel = deed.id}) == nil
      return offered and known and paid and gone and not storage.parcels[deed.id].laid,
        deed.name .. ": offered " .. tostring(offered) .. ", known " .. tostring(known) .. ", paid " .. tostring(paid) .. ", button gone " .. tostring(gone)
    end)

    test("windows: the land office sells a deed, lists it and takes it back", function()
      E.add_balance(fi, deed.price)
      G.on_gui_click({element = Mock.find(post(), {gr = "parcel-bid", parcel = deed.id}), player_index = player.index})
      local bought = storage.parcels[deed.id].owner == fi
      -- the company had prospected it: the ore is found as the deed is handed over
      local found = storage.parcels[deed.id].laid == true
      storage.gui[player.index].ask_fields[deed.id].text = "777"
      G.on_gui_click({element = Mock.find(post(), {gr = "parcel-list", parcel = deed.id}), player_index = player.index})
      local listed = storage.parcels[deed.id].asking == 777
      G.on_gui_click({element = Mock.find(post(), {gr = "parcel-sell", parcel = deed.id}), player_index = player.index})
      local back = storage.parcels[deed.id].owner == nil
      return bought and found and listed and back,
        deed.name .. ": bought " .. tostring(bought) .. ", ore found " .. tostring(found) .. ", listed " .. tostring(listed) .. ", handed back " .. tostring(back)
    end)

    test("windows: with a rival in the game a parcel is bid for, at the least or at a figure typed in", function()
      local rival
      for index in pairs(storage.companies) do
        if index ~= fi and (not rival or index < rival) then rival = index end
      end
      local mine0, theirs0 = E.balance(fi), E.balance(rival)
      storage.active_companies = 2
      E.add_balance(fi, 5000); E.add_balance(rival, 5000)
      local tab = storage.gui[player.index].tabs.selected_tab_index
      G.open_post(player, "sacramento", tab)
      local lot = storage.gui[player.index].lots[deed.id]
      local shown = lot.field.visible == true and lot.button.caption[1] == "gold-rush.bid-at"
      -- a figure typed in the box opens the bidding above the parcel's price
      lot.field.text = tostring(deed.price + 100)
      G.on_gui_click({element = lot.button, player_index = player.index})
      local au = A.get(deed.id)
      local opened = au ~= nil and au.bid == deed.price + 100 and au.bidder == fi and lot.field.text == ""
      local mine = lot.button.enabled == false and lot.button.caption[1] == "gold-rush.bid-yours-short" and lot.status.caption[1] == "gold-rush.auction-status"
      -- the rival raises; the window, put right, offers the least that will beat them
      A.bid(rival, deed.id)
      G.refresh_post(player)
      local least = A.next_bid(deed.id)
      local offered = lot.button.enabled == true and lot.price == least
      -- too little typed in: refused, and nothing is bid
      lot.field.text = tostring(least - 1)
      local n = #Mock.used.flying
      G.on_gui_click({element = lot.button, player_index = player.index})
      local refused = A.get(deed.id).bidder == rival and Mock.used.flying[n + 1] == "gold-rush.bid-low"
      -- the box empty: the least that will do
      lot.field.text = ""
      G.on_gui_click({element = lot.button, player_index = player.index})
      local raised = A.get(deed.id).bidder == fi and A.get(deed.id).bid == least
      -- time: the deed goes to the last bidder, and the window shows it sold
      A.settle(A.get(deed.id).ends)
      G.refresh_post(player)
      local won = storage.parcels[deed.id].owner == fi and storage.parcels[deed.id].paid == least and lot.button.enabled == false
      storage.active_companies = nil
      Land.sell_parcel(fi, deed.id)
      G.open_post(player, "sacramento", tab)
      E.add_balance(fi, mine0 - E.balance(fi)); E.add_balance(rival, theirs0 - E.balance(rival))
      return shown and opened and mine and offered and refused and raised and won,
        "shown " .. tostring(shown) .. ", opened " .. tostring(opened) .. ", mine " .. tostring(mine) .. ", offered " .. tostring(offered)
          .. ", refused " .. tostring(refused) .. ", raised " .. tostring(raised) .. ", won " .. tostring(won)
    end)

    test("windows: a deed is never sold at a price or by a seller the window didn't show", function()
      local rival
      for index in pairs(storage.companies) do
        if index ~= fi and (not rival or index < rival) then rival = index end
      end
      local mine0, theirs0 = E.balance(fi), E.balance(rival)
      local tab = storage.gui[player.index].tabs.selected_tab_index
      -- the window shows the land office selling at its fixed price; a rival buys it and asks a hundred times as much
      local stale = Mock.find(post(), {gr = "parcel-bid", parcel = deed.id})
      E.add_balance(rival, deed.price)
      Land.buy_parcel(rival, deed.id)
      Land.list_parcel(rival, deed.id, deed.price * 100)
      E.add_balance(fi, deed.price * 100)
      local before, n = E.balance(fi), #Mock.used.flying
      G.on_gui_click({element = stale, player_index = player.index})
      local dearer = E.balance(fi) == before and storage.parcels[deed.id].owner == rival and Mock.used.flying[n + 1] == "gold-rush.sold"
      -- the window, rebuilt, shows the rival selling at the land office's price; the rival hands the deed back
      Land.list_parcel(rival, deed.id, deed.price)
      G.open_post(player, "sacramento", tab)
      stale = Mock.find(post(), {gr = "parcel", parcel = deed.id})
      Land.sell_parcel(rival, deed.id)
      G.on_gui_click({element = stale, player_index = player.index})
      local seller = E.balance(fi) == before and storage.parcels[deed.id].owner == nil and Mock.used.flying[n + 2] == "gold-rush.price-changed"
      -- an absurd asking price leaves a listing alone
      E.add_balance(fi, mine0 - E.balance(fi)); E.add_balance(rival, theirs0 - E.balance(rival))
      return dearer and seller, "dearer " .. tostring(dearer) .. ", other seller " .. tostring(seller)
    end)

    test("windows: nothing can be done from out of reach", function()
      player.position = {x = sac.position.x + 200, y = sac.position.y}
      player.character.position = player.position
      local before, n = E.balance(fi), #Mock.used.flying
      G.on_gui_click({element = Mock.find(post(), {gr = "buy", item = "coal", n = 10}), player_index = player.index})
      G.on_gui_click({element = Mock.find(post(), {gr = "borrow"}), player_index = player.index})
      G.on_gui_click({element = Mock.find(post(), {gr = "parcel-bid", parcel = deed.id}), player_index = player.index})
      stand_at("sacramento")
      return E.balance(fi) == before and #Mock.used.flying == n + 3 and Mock.used.flying[n + 1] == "gold-rush.too-far"
    end)

    test("windows: every control in a bank town's window can be used", function()
      E.add_balance(fi, 3000 - E.balance(fi))
      player.inventory.insert{name = "gr-gold-bar", count = 5}
      local n = Mock.use_everything(G, post, player.index)
      return n > 100 and post() == nil, n .. " controls"
    end)

    test("windows: every control in a small town's window can be used", function()
      local id
      for _, def in ipairs(C.TOWNS) do
        if not def.bank then id = def.id break end
      end
      stand_at(id)
      G.open_post(player, id)
      local n = Mock.use_everything(G, post, player.index)
      return n > 20 and post() == nil, n .. " controls at " .. C.TOWN_BY_ID[id].name
    end)

    -- Freight depots. The tester owns one; Alice (the first company) owns another.
    local claim = storage.claims[storage.companies[fi].claim + 1]
    local mine = surf.create_entity{name = "gr-depot", position = {claim.centre.x - 10.5, claim.centre.y + 10.5}, force = force, raise_built = true}
    local other_force
    for index in pairs(storage.companies) do
      if index ~= fi and (not other_force or index < other_force.index) then other_force = game.forces[index] end
    end
    local oc = storage.claims[storage.companies[other_force.index].claim + 1]
    local ox, oy = oc.centre.x - 11, oc.centre.y + 15
    ox, oy = (ox % 2 == 0) and ox + 1 or ox, (oy % 2 == 0) and oy + 1 or oy
    local theirs = surf.create_entity{name = "gr-depot", position = {ox + 0.5, oy + 5.5}, force = other_force, raise_built = true}
    surf.create_entity{name = "straight-rail", position = {ox, oy}, direction = defines.direction.east, force = other_force}
    local their_stop = surf.create_entity{name = "train-stop", position = {ox, oy + 2}, direction = defines.direction.east, force = other_force}
    their_stop.backer_name = "Rival Store"
    local td = Depot.register(theirs)
    theirs.insert{name = "coal", count = 50}
    Depot.set_price(td, "coal", "sell", 2)
    Depot.set_price(td, "gr-lumber", "buy", 5)
    local their_key = M.depot_key(td)

    test("windows: the price list beside your own depot", function()
      player.opened, player.opened_gui_type = mine, defines.gui_type.entity
      G.on_gui_opened({gui_type = defines.gui_type.entity, entity = mine, player_index = player.index})
      local panel = player.gui.relative.gr_depot
      if not panel then return false, "no panel" end
      mine.insert{name = "coal", count = 30}
      G.refresh_player(player)
      local st = storage.gui_depot[player.index]
      local shown = st.stock["coal"].caption == "30" and st.station.caption[1] == "gold-rush.depot-no-station"
      local function type_in(el, text)
        el.text = text
        G.on_gui_text_changed({element = el, player_index = player.index})
        G.on_gui_confirmed({element = el, player_index = player.index})
      end
      local d = Depot.get(mine.unit_number)
      local field = Mock.find(panel, {gr = "price", item = "coal", field = "sell"})
      -- a price isn't in force while it is being typed
      field.text = "2"
      G.on_gui_text_changed({element = field, player_index = player.index})
      G.apply_edits(false)
      local waited = d.prices["coal"] == nil
      type_in(field, "2.5")
      local want = Mock.find(panel, {gr = "price", item = "gr-lumber", field = "want"})
      type_in(want, "75")
      local set = waited and d.prices["coal"].sell == 2.5 and d.prices["gr-lumber"].want == 75
      -- nothing is sold or bought for nothing
      type_in(field, "0")
      set = set and d.prices["coal"] == nil
      type_in(field, "2.5")
      -- a sliding price: the panel shows where it stands now
      local buy = Mock.find(panel, {gr = "price", item = "gr-lumber", field = "buy"})
      type_in(buy, "4")
      local slide = Mock.find(panel, {gr = "price", item = "gr-lumber", field = "slide"})
      local quiet = st.now["gr-lumber"].caption == ""
      slide.state = true
      G.on_gui_checked_state_changed({element = slide, player_index = player.index})
      local sliding = quiet and d.prices["gr-lumber"].slide == true and st.now["gr-lumber"].caption == "– / $12.00"
      local now_caption = st.now["gr-lumber"].caption
      slide.state = false
      G.on_gui_checked_state_changed({element = slide, player_index = player.index})
      sliding = sliding and d.prices["gr-lumber"].slide == nil and st.now["gr-lumber"].caption == ""
      type_in(field, "")
      local cleared = d.prices["coal"] == nil
      local n = Mock.use_everything(G, function() return player.gui.relative.gr_depot end, player.index)
      player.opened, player.opened_gui_type = nil, nil
      G.on_gui_closed({entity = mine, player_index = player.index})
      return shown and set and sliding and cleared and n == 4 * #C.STORE_ITEMS and player.gui.relative.gr_depot == nil,
        "shown " .. tostring(shown) .. ", set " .. tostring(set) .. ", sliding " .. tostring(sliding) .. " (" .. tostring(now_caption) .. "), cleared "
        .. tostring(cleared) .. ", " .. n .. " fields"
    end)

    test("windows: nobody else can change a depot's prices", function()
      local before = td.prices["coal"].sell
      player.opened, player.opened_gui_type = theirs, defines.gui_type.entity
      G.open_depot_panel(player, td)   -- as if the window had somehow been opened
      local field = Mock.find(player.gui.relative.gr_depot, {gr = "price", item = "coal", field = "sell"})
      field.text = "0.01"
      G.on_gui_text_changed({element = field, player_index = player.index})
      G.on_gui_confirmed({element = field, player_index = player.index})
      player.opened, player.opened_gui_type = nil, nil
      G.refresh_player(player)   -- the panel goes when its depot is no longer open
      return td.prices["coal"].sell == before and player.gui.relative.gr_depot == nil
    end)

    test("windows: another company's depot opens as a market", function()
      player.selected = theirs
      G.on_open_key({player_index = player.index})
      player.selected = nil
      if not post() then return false, "did not open" end
      local st = storage.gui[player.index]
      G.refresh_player(player)
      local ok = st.market == their_key and #st.tabs.tabs == 2 and st.note.caption[1] == "gold-rush.depot-note"
        and st.rows["coal"].ask.caption == "$2.00" and st.rows["coal"].bid.caption == "—" and st.rows["coal"].stock.caption == "50"
      -- too far away to trade by hand
      local n = #Mock.used.flying
      G.on_gui_click({element = Mock.find(post(), {gr = "buy", item = "coal", n = 10}), player_index = player.index})
      local far = Mock.used.flying[n + 1] == "gold-rush.too-far-depot"
      -- beside it
      player.position = {x = theirs.position.x + 3, y = theirs.position.y}
      player.character.position = player.position
      E.add_balance(fi, 100 - E.balance(fi))
      local function buy(n) G.on_gui_click({element = Mock.find(post(), {gr = "buy", item = "coal", n = n}), player_index = player.index}) end
      local function seen() return storage.gui_seen[player.index].items["coal"] end
      -- the owner raises the price as the visitor reaches for the button: no sale at a price the window hasn't shown
      local m = #Mock.used.flying
      Depot.set_price(td, "coal", "sell", 9)
      buy(10)
      local unseen = Mock.used.flying[m + 1] == "gold-rush.price-changed" and E.balance(fi) == 100 and st.rows["coal"].ask.caption == "$9.00"
      -- nor the moment after it appears
      buy(10)
      local fresh = Mock.used.flying[m + 2] == "gold-rush.price-changed" and E.balance(fi) == 100
      -- once it has been on show a while, it can be traded on
      seen().ask_tick = game.tick - C.DEPOT.settle
      buy(1)
      local waited = E.balance(fi) == 91 and theirs.get_item_count("coal") == 49
      -- a price that gets better needs no wait
      Depot.set_price(td, "coal", "sell", 2)
      buy(10)
      local better = E.balance(fi) == 71 and theirs.get_item_count("coal") == 39 and player.inventory.get_item_count("coal") >= 11
      -- a sliding price moved by taking stock out is caught the same way
      Depot.set_price(td, "coal", "want", 39); Depot.set_price(td, "coal", "slide", true)
      G.refresh_player(player)
      local level = st.rows["coal"].ask.caption == "$2.00"
      theirs.remove_item{name = "coal", count = 30}
      m = #Mock.used.flying
      buy(1)
      local slid = Mock.used.flying[m + 1] == "gold-rush.price-changed" and E.balance(fi) == 71 and theirs.get_item_count("coal") == 9
      -- and the player's own buying, which moves a sliding price, doesn't hold up their next click
      theirs.insert{name = "coal", count = 30}
      seen().ask_tick = nil
      G.refresh_player(player)
      buy(1); buy(1)
      local own = theirs.get_item_count("coal") == 37 and E.balance(fi) < 71
      Depot.set_price(td, "coal", "want", nil); Depot.set_price(td, "coal", "slide", nil)
      G.refresh_player(player)
      seen().ask_tick = nil
      -- the owner sets the price sliding, which leaves the price of one as it was but not what
      -- ten cost: no batch until that has been on show a while, though one can be bought
      local b0, c0 = E.balance(fi), theirs.get_item_count("coal")
      Depot.set_price(td, "coal", "want", c0); Depot.set_price(td, "coal", "slide", true)
      m = #Mock.used.flying
      buy(10)
      local batch_unseen = Mock.used.flying[m + 1] == "gold-rush.price-changed" and E.balance(fi) == b0
      G.refresh_player(player)
      buy(10)
      local batch_fresh = Mock.used.flying[m + 2] == "gold-rush.price-changed" and E.balance(fi) == b0 and st.rows["coal"].ask.caption == "$2.00"
      buy(1)
      local one = theirs.get_item_count("coal") == c0 - 1 and math.abs(b0 - E.balance(fi) - 2) < 0.006
      seen().slide_tick = game.tick - C.DEPOT.settle
      local b1 = E.balance(fi)
      buy(10)
      local batch = theirs.get_item_count("coal") == c0 - 11 and b1 - E.balance(fi) > 20
      Depot.set_price(td, "coal", "want", nil); Depot.set_price(td, "coal", "slide", nil)
      G.refresh_player(player)
      seen().ask_tick = nil; seen().slide_tick = nil
      return ok and far and unseen and fresh and waited and better and level and slid and own and batch_unseen and batch_fresh and one and batch,
        "shown " .. tostring(ok) .. ", out of reach " .. tostring(far) .. ", unseen " .. tostring(unseen) .. ", fresh " .. tostring(fresh)
        .. ", waited " .. tostring(waited) .. ", better " .. tostring(better) .. ", level " .. tostring(level) .. ", slid " .. tostring(slid) .. ", own " .. tostring(own)
        .. ", batch unseen " .. tostring(batch_unseen) .. ", batch fresh " .. tostring(batch_fresh) .. ", one " .. tostring(one) .. ", batch " .. tostring(batch)
    end)

    test("windows: the store window follows the owner's price list", function()
      Depot.set_price(td, "iron-plate", "sell", 9)
      G.refresh_player(player)
      local st = storage.gui[player.index]
      local grew = st.rows["iron-plate"] ~= nil
      Depot.set_price(td, "iron-plate", "sell", nil)
      G.refresh_player(player)
      return grew and storage.gui[player.index].rows["iron-plate"] == nil
    end)

    test("windows: every control in a store window can be used", function()
      local n = Mock.use_everything(G, post, player.index)
      local o = E.order(fi, their_key, "coal")
      return n > 20 and post() == nil and o.buy == true and o.buy_qty == 7, n .. " controls"
    end)

    test("windows: a store closes if its depot is taken down", function()
      local gone = surf.create_entity{name = "gr-depot", position = {oc.centre.x + 15.5, oc.centre.y + 15.5}, force = other_force, raise_built = true}
      local gd = Depot.register(gone)
      Depot.set_price(gd, "coal", "sell", 1)
      G.open_post(player, M.depot_key(gd))
      local opened = post() ~= nil
      gone.destroy{raise_destroy = true}
      G.refresh_player(player)
      return opened and post() == nil
    end)

    test("windows: the train panel lists places to send a train and adds one to the schedule", function()
      local loco
      for _, e in pairs(surf.find_entities_filtered{type = "locomotive", force = other_force}) do loco = loco or e end
      local own = surf.create_entity{name = "straight-rail", position = {ox + 20, oy}, direction = defines.direction.east, force = force}
      -- somebody else's train: the list shows, but it can't be changed
      player.opened, player.opened_gui_type = loco, defines.gui_type.entity
      G.on_gui_opened({gui_type = defines.gui_type.entity, entity = loco, player_index = player.index})
      local list = player.gui.relative.gr_train_water.stops.list
      local names = storage.gui_train[player.index]
      local listed = #list.items > #C.TOWNS and #names == #list.items and list.selected_index == 1
      local has_store = false
      for i, name in ipairs(names) do
        if name == "Rival Store" and list.items[i][1] == "gold-rush.stop-depot" then has_store = true end
      end
      local before = #loco.train.get_schedule().get_records()
      local n = #Mock.used.flying
      G.on_gui_click({element = player.gui.relative.gr_train_water.stops.add_stop, player_index = player.index})
      local refused = #loco.train.get_schedule().get_records() == before and Mock.used.flying[n + 1] == "gold-rush.not-your-train"
      -- the tester's own engine
      for x = ox + 22, ox + 30, 2 do surf.create_entity{name = "straight-rail", position = {x, oy}, direction = defines.direction.east, force = force} end
      local mine_loco = surf.create_entity{name = "locomotive", position = {ox + 25, oy}, direction = defines.direction.east, force = force, raise_built = true}
      player.opened = mine_loco
      G.on_gui_opened({gui_type = defines.gui_type.entity, entity = mine_loco, player_index = player.index})
      list = player.gui.relative.gr_train_water.stops.list
      list.selected_index = 3
      local want = storage.gui_train[player.index][3]
      G.on_gui_click({element = player.gui.relative.gr_train_water.stops.add_stop, player_index = player.index})
      local records = mine_loco.train.get_schedule().get_records()
      local added = #records == 1 and records[1].station == want and records[1].wait_conditions[1].type == "inactivity"
      player.opened, player.opened_gui_type = nil, nil
      mine_loco.destroy()
      return listed and has_store and refused and added, #list.items .. " places; store listed " .. tostring(has_store) .. ", refused " .. tostring(refused) .. ", added " .. tostring(added)
    end)

    test("windows: a train put in a group in its window is on record when the window shuts", function()
      local east = defines.direction.east
      for x = ox + 22, ox + 30, 2 do surf.create_entity{name = "straight-rail", position = {x, oy}, direction = east, force = force} end
      local engine = surf.create_entity{name = "locomotive", position = {ox + 25, oy}, direction = east, force = force, raise_built = true}
      if not engine then return false, "no room for the engine" end
      local train = engine.train
      player.opened, player.opened_gui_type = engine, defines.gui_type.entity
      G.on_gui_opened({gui_type = defines.gui_type.entity, entity = engine, player_index = player.index})
      -- the game says nothing when a train joins a group, so the record is behind until then
      train.group = "GR Test Window Line"
      local was = storage.train_was[train.id]
      local before = was and was.group or "no record"
      player.opened, player.opened_gui_type = nil, nil
      G.on_gui_closed({entity = engine, player_index = player.index})
      was = storage.train_was[train.id]
      local after = was and was.group or "no record"
      train.group = ""
      engine.destroy()
      return before ~= "GR Test Window Line" and after == "GR Test Window Line", "before '" .. tostring(before) .. "', after '" .. tostring(after) .. "'"
    end)

    test("windows: a switch at every coupling parts the train and couples it again", function()
      local east = defines.direction.east
      for x = ox + 10, ox + 38, 2 do surf.create_entity{name = "straight-rail", position = {x, oy}, direction = east, force = force} end
      local engine = surf.create_entity{name = "locomotive", position = {ox + 31, oy}, direction = east, force = force, raise_built = true}
      local car = surf.create_entity{name = "cargo-wagon", position = {ox + 24, oy}, direction = east, force = force, raise_built = true}
      local tender = surf.create_entity{name = "gr-tender", position = {ox + 17, oy}, direction = east, force = force, raise_built = true}
      if not (engine and car and tender) then return false, "no room for the train" end
      local function open(entity)
        player.opened, player.opened_gui_type = entity, defines.gui_type.entity
        G.on_gui_opened({gui_type = defines.gui_type.entity, entity = entity, player_index = player.index})
      end
      local function switches(list)
        local out = {}
        for _, c in ipairs(list.children) do
          if c.type == "switch" then out[#out + 1] = c end
        end
        return out
      end
      local function flip(sw)
        Mock.fire(G, sw, player.index)
      end
      open(engine)
      local list = player.gui.relative.gr_train_water.couplings.list
      local sw = switches(list)
      local listed = #engine.train.carriages == 3 and #list.children == 5 and #sw == 2 and sw[1].switch_state == "right" and sw[2].switch_state == "right" and sw[1].enabled
      -- between the engine and the car: the engine is on its own, and the car is listed as standing by
      flip(sw[1])
      sw = switches(list)
      local parted = #engine.train.carriages == 1 and #car.train.carriages == 2 and #list.children == 3 and #sw == 1 and sw[1].switch_state == "left"
      flip(sw[1])
      sw = switches(list)
      local joined = #engine.train.carriages == 3 and #sw == 2 and sw[1].switch_state == "right"
      -- a moving train: refused, and the switch is set back
      local n = #Mock.used.flying
      engine.train.speed = 0.05
      flip(sw[2])
      engine.train.speed = 0
      sw = switches(list)
      local held = #engine.train.carriages == 3 and Mock.used.flying[n + 1] == "gold-rush.coupling-moving" and #sw == 2 and sw[2].switch_state == "right"
      -- a car's window has the list too, in a panel of its own
      open(car)
      local own = player.gui.relative.gr_car_couplings
      local in_car = own ~= nil and #own.couplings.list.children == 5
      flip(switches(own.couplings.list)[2])
      local dropped = #car.train.carriages == 2 and #tender.train.carriages == 1 and #switches(own.couplings.list) == 2
        and switches(own.couplings.list)[2].switch_state == "left"
      -- somebody else's train can be looked at, not parted
      local theirs
      for _, e in pairs(surf.find_entities_filtered{type = "locomotive", force = other_force}) do
        if #e.train.carriages > 1 and e.train.speed == 0 then theirs = theirs or e end
      end
      local kept = true
      if theirs then
        open(theirs)
        local before = #theirs.train.carriages
        local their_sw = switches(player.gui.relative.gr_train_water.couplings.list)
        n = #Mock.used.flying
        their_sw[1].switch_state = "left"
        G.on_gui_switch_state_changed({element = their_sw[1], player_index = player.index})
        their_sw = switches(player.gui.relative.gr_train_water.couplings.list)
        kept = #theirs.train.carriages == before and their_sw[1].enabled == false and their_sw[1].switch_state == "right"
          and Mock.used.flying[n + 1] == "gold-rush.not-your-train"
      end
      player.opened, player.opened_gui_type = nil, nil
      engine.destroy(); car.destroy(); tender.destroy()
      return listed and parted and joined and held and in_car and dropped and kept and theirs ~= nil,
        "listed " .. tostring(listed) .. ", parted " .. tostring(parted) .. ", joined " .. tostring(joined) .. ", held " .. tostring(held)
        .. ", in a car " .. tostring(in_car) .. ", dropped " .. tostring(dropped) .. ", a rival's kept " .. tostring(kept) .. (theirs and "" or " (no rival train standing)")
    end)

    test("windows: every tab of the ledger", function()
      stand_at("sacramento")
      local seen = {}
      for tab = 1, 7 do
        G.open_ledger(player, tab)
        local st = storage.gui_ledger[player.index]
        if not (ledger() and st.tabs.selected_tab_index == tab) then return false, "tab " .. tab end
        G.refresh_player(player)
        G.refresh_player(player)
        seen[tab] = st
      end
      local st = storage.gui_ledger[player.index]
      -- markets: coal is chosen to begin with; pick whiskey
      G.open_ledger(player, 3)
      st = storage.gui_ledger[player.index]
      local coal_rows = #st.market_table.children / 6 - 1
      G.on_gui_click({element = st.chooser["gr-whiskey"], player_index = player.index})
      local whiskey_rows = #st.market_table.children / 6 - 1
      local picked = st.good == "gr-whiskey" and st.chooser["gr-whiskey"].toggled == true and st.chooser["coal"].toggled == false
      -- towns
      st.tabs.selected_tab_index = 4
      G.on_gui_selected_tab_changed({element = st.tabs, player_index = player.index})
      local towns = #st.towns_table.children / 9 - 1
      -- stores
      st.tabs.selected_tab_index = 5
      G.on_gui_selected_tab_changed({element = st.tabs, player_index = player.index})
      local stores = #st.stores_table.children / 6 - 1
      local kept = st.stores_table.children[7]
      G.refresh_player(player)
      local stable = st.stores_table.children[7] == kept   -- not rebuilt when nothing has changed
      Depot.set_price(td, "coal", "sell", 3)
      G.refresh_player(player)
      local rebuilt = st.stores_table.children[7] ~= kept
      G.on_gui_click({element = Mock.find(ledger(), {gr = "store", depot = theirs.unit_number}), player_index = player.index})
      local opened = post() ~= nil and storage.gui[player.index].market == their_key
      G.close_post(player)
      G.close_ledger(player)
      return coal_rows > 15 and whiskey_rows > 10 and picked and towns == #C.TOWNS and stores >= 2 and stable and rebuilt and opened,
        coal_rows .. " coal markets, " .. whiskey_rows .. " whiskey markets, " .. towns .. " towns, " .. stores .. " stores; stable " ..
        tostring(stable) .. ", rebuilt " .. tostring(rebuilt) .. ", opened " .. tostring(opened)
    end)

    test("windows: the ledger sets orders for everywhere, and for one place without going there", function()
      stand_at("sacramento")
      G.open_ledger(player, 6)
      local st = storage.gui_ledger[player.index]
      local function tick(el, state)
        el.state = state
        G.on_gui_checked_state_changed({element = el, player_index = player.index})
      end
      -- the nearest place is listed first; pick the next town
      local index
      for i = 2, #st.places do
        if C.TOWN_BY_ID[st.places[i].key] and not index then index = i end
      end
      local nearest = st.places[1].key == "sacramento" and st.place_list.selected_index == 1 and #st.places >= #C.TOWNS
      st.place_list.selected_index = index
      G.on_gui_selection_state_changed({element = st.place_list, player_index = player.index})
      local place = st.places[index]
      local goods = M.goods(place.key)
      local item = goods[#goods]
      local rows = #st.place_box.children[1].children / 8 - 1
      -- everywhere: sell that good at $9 or more
      tick(Mock.find(ledger(), {gr = "order", market = E.EVERYWHERE, item = item, field = "sell"}), true)
      local min = Mock.find(ledger(), {gr = "order", market = E.EVERYWHERE, item = item, field = "sell_min"})
      min.text = "9"
      G.on_gui_text_changed({element = min, player_index = player.index})
      G.on_gui_confirmed({element = min, player_index = player.index})
      G.refresh_player(player)
      local o, all = E.order_at(fi, place.key, item)
      local note = st.order_notes[item].caption
      local followed = o ~= nil and o.sell == true and o.sell_min == 9 and all == true
        and type(note) == "table" and note[2][1] == "gold-rush.order-sells" and note[3][1] == "gold-rush.order-at-least" and note[3][2] == "9.00"
      -- not here
      local skip = Mock.find(st.place_box, {gr = "order", market = place.key, item = item, field = "skip"})
      tick(skip, true)
      local skipped = E.order_at(fi, place.key, item) == nil
      tick(skip, false)
      -- an order of the place's own comes first, and the list says the place has one
      tick(Mock.find(st.place_box, {gr = "order", market = place.key, item = item, field = "buy"}), true)
      local own, all2 = E.order_at(fi, place.key, item)
      G.refresh_player(player)
      local line = st.place_list.items[index]
      local first = own ~= nil and own.buy == true and all2 == false and line[1] == "gold-rush.place-orders" and line[3] == "1"
      E.account(fi).orders[E.EVERYWHERE] = nil
      E.account(fi).orders[place.key] = nil
      G.close_ledger(player)
      return nearest and rows == #goods and followed and skipped and first,
        "nearest first " .. tostring(nearest) .. ", " .. rows .. " goods at " .. place.key .. ", followed " .. tostring(followed) .. ", skipped " .. tostring(skipped) .. ", own first " .. tostring(first)
    end)

    test("windows: what was towed to a town is collected at its trading post", function()
      stand_at("sacramento")
      G.open_post(player, "sacramento")
      local st = storage.gui[player.index]
      local hidden = st.yard.visible == false
      T.yard_put(fi, "sacramento", {name = "coal", count = 30})
      T.yard_put(fi, "sacramento", {name = "cargo-wagon", count = 1})
      G.refresh_player(player)
      local shown = st.yard.visible == true and st.yard_label.caption[1] == "gold-rush.yard" and st.yard_label.caption[2]:find("%[item=coal%] 30") ~= nil
      -- not from the far side of the country
      player.position = {x = sac.position.x + 200, y = sac.position.y}
      player.character.position = player.position
      local n = #Mock.used.flying
      G.on_gui_click({element = Mock.find(post(), {gr = "collect"}), player_index = player.index})
      local far = T.yard(fi, "sacramento") ~= nil and Mock.used.flying[n + 1] == "gold-rush.too-far"
      stand_at("sacramento")
      local coal, wagons = player.inventory.get_item_count("coal"), player.inventory.get_item_count("cargo-wagon")
      G.on_gui_click({element = Mock.find(post(), {gr = "collect"}), player_index = player.index})
      local got = player.inventory.get_item_count("coal") == coal + 30 and player.inventory.get_item_count("cargo-wagon") == wagons + 1
        and T.yard(fi, "sacramento") == nil and st.yard.visible == false
      player.inventory.remove{name = "coal", count = 30}; player.inventory.remove{name = "cargo-wagon", count = 1}
      G.close_post(player)
      return hidden and shown and far and got, "hidden " .. tostring(hidden) .. ", shown " .. tostring(shown) .. ", far " .. tostring(far) .. ", collected " .. tostring(got)
    end)

    test("windows: the ledger lists a train left in a town's way, and tows it", function()
      -- Alice leaves an engine on the track at Monterrey
      local rival
      for index in pairs(storage.companies) do
        if index ~= fi and (not rival or index < rival) then rival = index end
      end
      local town = storage.towns["monterrey"]
      local rail
      for _, e in pairs(surf.find_entities_filtered{type = "straight-rail", force = "neutral", position = town.position, radius = 30}) do
        if e.direction == defines.direction.east or e.direction == defines.direction.west then rail = e break end
      end
      local engine = surf.create_entity{name = "gr-switcher", position = rail.position, direction = defines.direction.east, force = game.forces[rival], raise_built = true}
      local id = engine.train.id
      T.demurrage()
      G.open_ledger(player, 2)
      local st = storage.gui_ledger[player.index]
      local waiting = st.standing_none.visible == false and Mock.find(ledger(), {gr = "tow", train = id}) == nil and #st.standing.children >= 8
      storage.standing[id].since = storage.standing[id].since - C.DEMURRAGE.tow
      G.refresh_player(player)
      local button = Mock.find(ledger(), {gr = "tow", train = id})
      if not button then return false, "no button; waiting " .. tostring(waiting) end
      G.on_gui_click({element = button, player_index = player.index})
      local yard = T.yard(rival, "monterrey")
      local towed = not engine.valid and yard ~= nil and yard[1].name == "gr-switcher" and Mock.find(ledger(), {gr = "tow", train = id}) == nil
      -- pressed again a moment later (two players at once): nothing happens
      local n = #Mock.used.flying
      G.tow_action(player, {train = id})
      local once = Mock.used.flying[n + 1] == "gold-rush.tow-gone"
      local bin = game.create_inventory(4)
      T.collect(rival, "monterrey", bin)
      bin.destroy()
      G.close_ledger(player)
      return waiting and towed and once, "waiting " .. tostring(waiting) .. ", towed " .. tostring(towed) .. ", once " .. tostring(once)
    end)

    test("windows: a window left open in a save from an older version is shut, not read", function()
      G.open_post(player, "sacramento")
      G.open_ledger(player, 2)
      -- as an older version would have left them: without what this version added
      local st = storage.gui_ledger[player.index]
      st.standing_none, st.standing = nil, nil
      storage.gui[player.index].yard, storage.gui[player.index].yard_label = nil, nil
      G.reset_windows()
      G.refresh_player(player)
      local shut = post() == nil and ledger() == nil and storage.gui_ledger[player.index] == nil
      G.open_ledger(player, 2)
      G.refresh_player(player)
      local again = ledger() ~= nil and storage.gui_ledger[player.index].standing ~= nil
      G.close_ledger(player)
      return shut and again, "shut " .. tostring(shut) .. ", opens again " .. tostring(again)
    end)

    test("windows: the ledger opens again on the tab last looked at", function()
      G.open_ledger(player, 5)
      G.close_ledger(player)
      G.on_gui_click({element = player.gui.top.gr_hud.gr_ledger_button, player_index = player.index})
      local st = storage.gui_ledger[player.index]
      local kept = st and st.tabs.selected_tab_index == 5
      G.close_ledger(player)
      G.open_ledger(player, 1)   -- a tab asked for is the one shown
      local asked = storage.gui_ledger[player.index].tabs.selected_tab_index == 1
      G.close_ledger(player)
      return kept and asked, "kept " .. tostring(kept) .. ", asked " .. tostring(asked)
    end)

    test("windows: the leaderboard opens on your company's figures", function()
      F.update_net_worth()
      G.open_ledger(player, 1)
      G.refresh_player(player)
      local st = storage.gui_ledger[player.index]
      local c = st.company
      local town = storage.towns["sacramento"]
      local had = town.suppliers[fi]
      town.suppliers[fi] = 1e9   -- the tester supplies Sacramento more than anyone
      G.refresh_player(player)
      local led = c.led.caption[1] == "gold-rush.company-leads" and c.led.caption[3]:find("Sacramento") ~= nil
      town.suppliers[fi] = had
      local ok = c.title.caption[1] == "gold-rush.company-title" and c.title.caption[2] == "Window Tester"
        and c.cash.caption == "$" .. G.money(E.balance(fi)) and c.loan.caption == "$" .. G.money(E.account(fi).loan)
        and c.holds.caption[1] == "gold-rush.company-holds" and led
      local rows = #st.board.children / 8 - 1
      G.close_ledger(player)
      return ok and rows == table_size(storage.companies), "card " .. tostring(ok) .. ", leads " .. tostring(led) .. ", " .. rows .. " companies"
    end)

    test("windows: a town's window shows its level, people, shortages and suppliers", function()
      stand_at("sacramento")
      local def, town = C.TOWN_BY_ID["sacramento"], storage.towns["sacramento"]
      local used
      for item, dg in pairs(def.goods) do
        if dg.rate < 0 and not used then used = item end
      end
      local was_stock, was_suppliers = town.goods[used].stock, town.suppliers
      town.goods[used].stock = 0
      town.suppliers = {[fi] = 30, [fi + 1000] = 70}
      G.open_post(player, "sacramento")
      G.refresh_player(player)
      local st = storage.gui[player.index]
      local level = st.level.caption[1] == "gold-rush.town-badge-level" and st.level.caption[2] == tostring(town.level)
      local people = st.population.caption[1] == "gold-rush.town-population"
        and st.population.caption[2] == G.money(E.population("sacramento")):gsub("%.%d+$", "")
      local short = st.short.caption[1] == "gold-rush.town-short" and st.short.caption[2]:find("[item=" .. used .. "]", 1, true) ~= nil
        and st.rows[used].stock.style.font_color.g < 0.5
      local share = st.share.caption[2] == "30" and st.chief.caption[1] == "gold-rush.town-chief" and st.chief.caption[3] == "70"
      local bar = st.growth.value >= 0 and st.growth.value <= 1
      -- Stocked to what the town wants, the good is no longer short. (What the town held before
      -- is not put back until afterwards: it may have been short of it to begin with.)
      town.goods[used].stock, town.suppliers = def.goods[used].target * E.scale("sacramento"), was_suppliers
      G.refresh_player(player)
      local back = st.rows[used].stock.style.font_color.g == 1
      town.goods[used].stock = was_stock
      G.close_post(player)
      return level and people and short and share and bar and back,
        "level " .. tostring(level) .. ", people " .. tostring(people) .. ", short " .. tostring(short) .. ", share " .. tostring(share)
        .. ", bar " .. tostring(bar) .. ", back " .. tostring(back)
    end)

    test("towns: the badge and map tag follow a town's level", function()
      local town = storage.towns["sacramento"]
      local level = town.level
      -- people, for show: a town twice the size has twice as many, and more as it grows
      local chicago = storage.towns["chicago"]
      local chicago_level = chicago.level
      chicago.level = 1
      local pop1 = E.population("chicago") == 2 * C.POPULATION.base
      chicago.level = 3
      pop1 = pop1 and E.population("chicago") == 2 * C.POPULATION.base * C.POPULATION.levels[3]
      chicago.level = chicago_level
      local badge = town.badge and town.badge[3] and town.badge[3].valid and town.badge[3].text == tostring(level)
      town.level = level + 1
      W.town_grew("sacramento")
      local grown = town.badge[3].valid and town.badge[3].text == tostring(level + 1)
        and town.badge[4].text[2] == W.thousands(E.population("sacramento"))
      local want = "signal-" .. (level + 1)
      local tagged = false
      local p = town.position
      for index in pairs(storage.charted_forces) do
        local f = game.forces[index]
        for _, tag in pairs(f and f.find_chart_tags(town.surface_index, {{p.x - 1, p.y - 1}, {p.x + 1, p.y + 1}}) or {}) do
          if tag.icon and tag.icon.name == want and tag.text:find("Sacramento", 1, true) then tagged = true end
        end
      end
      for _, t in ipairs(storage.pending_tags) do
        if t.town == "sacramento" and t.icon == want then tagged = true end
      end
      town.level = level
      W.town_grew("sacramento")
      return pop1 and badge and grown and tagged, "population " .. tostring(pop1) .. ", badge " .. tostring(badge) .. ", grown "
        .. tostring(grown) .. ", tagged " .. tostring(tagged)
    end)

    test("windows: the ledger opens, refreshes and sets a toll", function()
      storage.gui_ledger_tab[player.index] = nil   -- opens on the leaderboard
      G.on_gui_click({element = player.gui.top.gr_hud.gr_ledger_button, player_index = player.index})
      if not ledger() then return false, "did not open" end
      G.refresh_player(player)
      local st = storage.gui_ledger[player.index]
      local rows = #st.board.children / 8 - 1
      st.field.text = "0.07"
      G.on_gui_click({element = Mock.find(ledger(), {gr = "set-toll"}), player_index = player.index})
      local pending = E.account(fi).toll_pending
      local n = Mock.use_everything(G, ledger, player.index)
      return rows == table_size(storage.companies) and pending ~= nil and pending.rate == 0.07 and ledger() == nil,
        rows .. " companies listed, " .. n .. " controls"
    end)

    -- Water towers: the tester's own, beside its claim, and Alice's beside hers.
    local tower = surf.create_entity{name = "gr-water-tower", position = {claim.centre.x + 10.5, claim.centre.y - 10.5}, force = force, raise_built = true}
    local their_tower = surf.create_entity{name = "gr-water-tower", position = {ox + 6.5, oy - 4.5}, force = other_force, raise_built = true}

    test("windows: the fee panel beside your own water tower", function()
      if not (tower and their_tower) then return false, "a tower could not be put down" end
      player.opened, player.opened_gui_type = their_tower, defines.gui_type.entity
      G.on_gui_opened({gui_type = defines.gui_type.entity, entity = their_tower, player_index = player.index})
      local not_theirs = player.gui.relative.gr_tower == nil
      player.opened = tower
      G.on_gui_opened({gui_type = defines.gui_type.entity, entity = tower, player_index = player.index})
      local panel = player.gui.relative.gr_tower
      if not panel then return false, "no panel" end
      -- beside the window a storage tank opens: the pipe's, since Factorio 2.1
      local at = panel.anchor
      local anchor = at ~= nil and at.gui ~= nil and at.gui == defines.relative_gui_type.pipe_gui and at.name == "gr-water-tower"
        and tower.type == "storage-tank"
      local st = storage.gui_tower[player.index]
      local shown = st.fee.caption[1] == "gold-rush.tower-fee" and st.pending.caption == ""
      local function set_to(text)
        st.field.text = text
        G.on_gui_click({element = Mock.find(panel, {gr = "set-tower-fee"}), player_index = player.index})
      end
      -- a cut is in force at once; a raise waits out its notice, and the panel says so
      set_to("0.01")
      local cut = S.tower_fee(tower) == 0.01
      set_to("0.05")
      local fee, pending = S.tower_fee(tower)
      local raised = fee == 0.01 and pending == 0.05 and st.pending.caption[1] == "gold-rush.tower-pending"
      local n = Mock.use_everything(G, function() return player.gui.relative.gr_tower end, player.index)
      player.opened, player.opened_gui_type = nil, nil
      G.on_gui_closed({entity = tower, player_index = player.index})
      return anchor and not_theirs and shown and cut and raised and player.gui.relative.gr_tower == nil,
        "anchor " .. tostring(anchor) .. ", not on a rival's " .. tostring(not_theirs) .. ", shown " .. tostring(shown) .. ", cut " .. tostring(cut)
        .. ", raised " .. tostring(raised) .. ", " .. n .. " controls"
    end)

    test("windows: the final standings, in a window and in the chat", function()
      local list = {}
      for i, r in ipairs(F.ranking()) do
        list[i] = {rank = i, force_index = r.force_index, name = r.name, total = r.worth.total, cash = r.worth.cash, land = r.worth.land,
          property = r.worth.property}
      end
      local ok = true
      for _, won in ipairs({
        {goal = {kind = "fortune", target = 1000}, force_index = list[1].force_index, name = list[1].name, tick = game.tick, standings = list},
        {goal = {kind = "books-close", target = 6}, force_index = list[1].force_index, name = list[1].name, tick = game.tick, standings = list},
        {goal = {kind = "last-spike"}, force_index = list[1].force_index, name = list[1].name, tick = game.tick, from = "seattle", to = "new-york",
          standings = list},
      }) do
        G.announce_winner(won)
        local frame = player.gui.screen.gr_goal
        ok = ok and frame ~= nil
      end
      local n = Mock.use_everything(G, function() return player.gui.screen.gr_goal end, player.index)
      local closed = player.gui.screen.gr_goal == nil
      G.show_standings(player, {goal = {kind = "fortune", target = 1000}, force_index = fi, name = "Window Tester", tick = 0, standings = list})
      G.on_gui_closed({element = player.gui.screen.gr_goal, player_index = player.index})
      return ok and closed and n >= 1 and player.gui.screen.gr_goal == nil and #list >= 1,
        #list .. " companies, " .. n .. " controls, closed " .. tostring(closed)
    end)

    -- Leave nothing behind that the rest of the tests would trip over.
    mine.destroy{raise_destroy = true}
    theirs.destroy{raise_destroy = true}
    their_stop.destroy()
    if tower then tower.destroy{raise_destroy = true} end
    if their_tower then their_tower.destroy{raise_destroy = true} end
    storage.gui_tower[player.index] = nil
    G.stand_ins[player.index] = nil
    storage.gui[player.index], storage.gui_ledger[player.index] = nil, nil
    storage.gui_depot[player.index], storage.gui_train[player.index] = nil, nil
    player.inventory.destroy()
    for _, def in ipairs(C.PARCELS) do
      local p = storage.parcels[def.id]
      if p and p.owner == fi then Land.sell_parcel(fi, def.id) end
    end
    local a = E.account(fi)
    a.loan, a.arrears = 0, nil
    E.add_balance(fi, -E.balance(fi))

    local report = Mock.report()
    local bad = {}
    for _, name in ipairs(report.styles) do
      if not prototypes.style[name] then bad[#bad + 1] = name end
    end
    check("windows: every style used exists in the game", #bad == 0, #bad == 0 and (#report.styles .. " styles") or table.concat(bad, ", "))
    return {results = results, locale = report.locale}
  end

  remote.add_interface("GoldRushWindows", {run = run})
end
