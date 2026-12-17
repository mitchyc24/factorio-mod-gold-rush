local C = require("scripts.config")
local E = require("scripts.economy")
local W = require("scripts.world")
local F = require("scripts.companies")
local Land = require("scripts.land")
local S = require("scripts.steam")
local D = require("scripts.docks")
local G = require("scripts.gui")
local Geo = require("scripts.geo")
local Depot = require("scripts.depots")
local M = require("scripts.market")
local T = require("scripts.trains")
local I = require("scripts.industry")
local Sc = require("scripts.scenery")
local Wl = require("scripts.wildlife")
local St = require("scripts.station")
local Goal = require("scripts.goal")
local A = require("scripts.auction")
local P = require("scripts.prospect")
local Dep = require("scripts.deposit")

script.on_init(function()
  Sc.init(true)
  Wl.init()
  E.init()
  F.init()
  D.init()
  Depot.init()
  G.init()
  W.init()
  S.init()
  T.init()
  I.init()
  Goal.init()
  A.init()
  P.init()
  -- Added to a game that already has players: they never get on_player_created.
  for _, player in pairs(game.players) do
    if F.join(player) then G.create_hud(player) end
  end
end)

-- A game from before land was prospected (0.9.0): the parcels still for sale are mixed ground
-- now, to be prospected; land already bought keeps the ore it was sold with.
local function resurvey()
  local afresh = W.resurvey_parcels()
  if afresh and afresh > 0 then game.print({"gold-rush.parcels-resurveyed", tostring(afresh)}) end
  return afresh ~= nil
end

-- A game from 0.9.0 or 0.9.1: deposits are three ores now. Ore already found stays as it
-- lies; what a company had learnt of ground not yet found is no longer so, and it is told.
local function regrade()
  local before = storage.deposit_rules
  local unfound = W.regrade_parcels()
  if unfound and unfound > 0 and before == nil and storage.surveys and next(storage.surveys) then
    game.print({"gold-rush.parcels-regraded", tostring(unfound)})
  end
end

script.on_configuration_changed(function()
  E.init()
  F.init()
  D.init()
  Depot.init()
  G.init()
  S.init()
  T.init()
  I.init()
  Goal.init()
  A.init()
  P.init()
  Sc.init()
  Wl.init()
  -- What a newcomer is given has changed (0.9.0): the freeplay scenario hands it out, and
  -- remembers what it was told when the game began.
  if remote.interfaces.freeplay then remote.call("freeplay", "set_created_items", C.START_ITEMS) end
  G.reset_windows()
  -- Towns laid out to an older version's plan.
  if W.refit_towns() > 0 then game.print({"gold-rush.towns-rebuilt"}) end
  -- Stations from before every face of a town had its two ports.
  local laid, left = W.refit_stations()
  if laid > 0 then
    game.print({"gold-rush.ports-laid", {"gold-rush.hand-" .. storage.station_hand}})
    if storage.station_hand == "left" then game.print({"gold-rush.ports-turn"}) end
  end
  if left > 0 then game.print({"gold-rush.ports-left", tostring(left)}) end
  -- Towns that this version of the mod adds to the map (after the stations, so that a new
  -- town's trains run the way the game's other towns' do).
  local towns, waiting = W.add_missing_towns()
  local function names(ids)
    local out = {}
    for _, id in ipairs(ids) do out[#out + 1] = C.TOWN_BY_ID[id].name end
    return table.concat(out, ", ")
  end
  if #towns > 0 then game.print({"gold-rush.towns-added", tostring(#towns), names(towns)}) end
  -- Every town's badge and map tag (a game from before 0.8.3 has neither).
  W.relabel_towns()
  if #waiting > 0 then game.print({"gold-rush.towns-waiting", names(waiting)}) end
  local old_ground = resurvey()
  if old_ground then storage.deposit_rules = C.DEPOSIT.rules else regrade() end
  -- Land that this version of the mod adds to the map.
  local added = W.add_missing_parcels()
  if #added > 0 then game.print({"gold-rush.parcels-added", tostring(#added)}) end
  -- Map tags of parcels sold or opened up before tags followed them.
  W.retag_parcels()
  -- The scenery this version adds, for the country a game has already opened up.
  Sc.upgrade()
  for _, player in pairs(game.players) do
    if F.is_company(player.force.index) then G.create_hud(player) end
  end
end)

-- Players ------------------------------------------------------------------------------------

script.on_event(defines.events.on_player_created, function(e)
  local player = game.get_player(e.player_index)
  if not player then return end
  if not remote.interfaces.freeplay then
    for name, count in pairs(C.START_ITEMS) do player.insert{name = name, count = count} end
  end
  if F.join(player) then G.create_hud(player) end
end)

script.on_event(defines.events.on_player_changed_force, function(e)
  local player = game.get_player(e.player_index)
  if not player then return end
  W.reveal_map(player.force)
  if F.is_company(player.force.index) then G.create_hud(player) end
end)

-- Building -----------------------------------------------------------------------------------

-- Trains are sent to stations by name. A company's station can't take the name of a town, or
-- of another company's station: a namesake nearer by would draw the trains away.
script.on_event(defines.events.on_entity_renamed, function(e)
  if e.by_script or not (e.entity and e.entity.valid) then return end
  local wrong = W.fix_stop_name(e.entity, e.old_name)
  local player = wrong and e.player_index and game.get_player(e.player_index)
  if player then player.print({wrong == "board" and "gold-rush.name-board" or "gold-rush.name-taken"}) end
end)

-- Track or a signal laid or taken up: what was worked out about the trains standing near it
-- (whose way each is in, scripts/trains.lua) has to be worked out again.
local TRACK = {["rail-signal"] = true, ["rail-chain-signal"] = true}
for _, type in ipairs(C.RAIL_TYPES) do TRACK[type] = true end
local function track_changed(entity)
  if entity and entity.valid and TRACK[entity.type] then storage.rail_epoch = storage.rail_epoch + 1 end
end

local function built(e)
  track_changed(e.entity)
  Depot.changed(e.entity)
  -- Track laid past a signal or station another company left standing there takes it down.
  for _, gone in ipairs(Land.on_built(e)) do
    local force = game.forces[gone.owner]
    if force then
      local town = gone.town and C.TOWN_BY_ID[gone.town]
      force.print({"gold-rush.fitting-removed", prototypes.entity[gone.name].localised_name,
        string.format("[gps=%d,%d]", gone.position.x, gone.position.y), town and town.name or "?"})
    end
  end
  if e.entity and e.entity.valid then
    S.register(e.entity)
    Depot.register(e.entity)
    I.register(e.entity)
    W.fix_stop_name(e.entity)
    Sc.on_built(e.entity)
    Sc.rail_built(e.entity)
  end
end
script.on_event(defines.events.on_built_entity, built)
script.on_event(defines.events.on_robot_built_entity, built)
script.on_event(defines.events.script_raised_built, function(e)
  track_changed(e.entity)
  Depot.changed(e.entity)
  S.register(e.entity)
  Depot.register(e.entity)
  I.register(e.entity)
  Sc.on_built(e.entity)
  Sc.rail_built(e.entity)
end)
local function removed(e)
  track_changed(e.entity)
  Depot.changed(e.entity)
  Depot.remove(e.entity)
  S.removed(e.entity)
  I.removed(e.entity)
  Sc.rail_removed(e.entity)
end
local function mined(e)
  track_changed(e.entity)
  Depot.changed(e.entity)
  Depot.remove(e.entity)
  I.removed(e.entity)
  S.on_mined(e.entity, e.buffer)
  S.removed(e.entity)
  Sc.rail_removed(e.entity)
end

-- Trees on a claim or a parcel are its holder's. A tree felled there by anyone else is put
-- back, and they get no wood for it. Returns true if the felling was undone.
local function guard_timber(force_index, tree, buffer)
  if not (tree and tree.valid and tree.type == "tree") then return false end
  if not Land.timber_kept_from(force_index, tree.position) then return false end
  if buffer then buffer.clear() end
  tree.surface.create_entity{name = tree.name, position = tree.position}
  return true
end
script.on_event(defines.events.on_player_mined_entity, function(e)
  local player = game.get_player(e.player_index)
  if player and guard_timber(player.force.index, e.entity, e.buffer) then
    player.create_local_flying_text{text = {"gold-rush.not-your-timber"}, position = e.entity.position}
    return
  end
  mined(e)
end)
-- Goods picked up off another company's land or conveyor are put back: out of the pockets of
-- whoever took them and on to the ground where they stand, or the conveyor beside them. `taker`
-- is a player or a character. Returns how many were put back.
local function guard_goods(taker, stack)
  if not (taker and taker.valid and stack and stack.name) then return 0 end
  if not Land.goods_kept_from(taker.force.index, taker.surface, taker.position) then return 0 end
  local taken = taker.remove_item(stack)
  if taken > 0 then
    taker.surface.spill_item_stack{position = taker.position, stack = {name = stack.name, count = taken, quality = stack.quality}}
  end
  return taken
end
script.on_event(defines.events.on_picked_up_item, function(e)
  local player = game.get_player(e.player_index)
  if player and guard_goods(player, e.item_stack) > 0 then
    -- told once every two seconds: someone holding the key down picks up many times a second
    local told = storage.goods_told or {}
    storage.goods_told = told
    if (told[e.player_index] or -120) + 120 <= e.tick then
      told[e.player_index] = e.tick
      player.create_local_flying_text{text = {"gold-rush.not-your-goods"}, position = player.position}
    end
  end
end)
script.on_event(defines.events.on_robot_mined_entity, mined)
script.on_event(defines.events.on_entity_died, removed)
script.on_event(defines.events.script_raised_destroy, removed)
script.on_event(defines.events.on_chunk_generated, W.on_chunk_generated)

-- Trains -------------------------------------------------------------------------------------

script.on_event(defines.events.on_train_changed_state, function(e)
  D.on_train_changed_state(e)
  T.on_train_changed_state(e)
  Wl.on_train_changed_state(e)
  Goal.on_train_changed_state(e)
end)
script.on_event(defines.events.on_train_created, T.on_train_created)
script.on_event(defines.events.on_train_schedule_changed, T.on_train_schedule_changed)

-- A water barrel emptied somewhere (the item is used like dynamite: aimed at a spot).
script.on_event(defines.events.on_script_trigger_effect, function(e)
  if e.effect_id ~= "gr-water-barrel" then return end
  local surf = game.surfaces[e.surface_index]
  local position = e.target_position or (e.target_entity and e.target_entity.valid and e.target_entity.position)
  if not (surf and position) then return end
  local who = e.source_entity
  local player = who and who.valid and who.type == "character" and who.player or nil
  local put, engine = S.barrel(surf, position, player and player.force.index or nil)
  if put > 0 then
    if player then
      player.create_local_flying_text{text = {"gold-rush.barrel-poured", tostring(math.floor(put))}, position = position}
      if engine.force ~= player.force then
        engine.force.print({"gold-rush.barrel-thanks", F.name(player.force.index), string.format("[gps=%d,%d]", position.x, position.y)})
      end
    end
    return
  end
  -- Nothing to pour it into: the barrel is handed back.
  local stack = {name = "gr-water-barrel", count = 1}
  if player then
    player.create_local_flying_text{text = {"gold-rush.barrel-" .. engine}, position = position}
    if player.insert(stack) == 0 then surf.spill_item_stack{position = player.position, stack = stack, force = player.force} end
  elseif who and who.valid then
    surf.spill_item_stack{position = who.position, stack = stack}
  end
end)

-- Engines that have just run dry: their company is told where.
local function announce_dry(dry)
  for _, loco in ipairs(dry) do
    local force = loco.force
    force.print({"gold-rush.ran-dry", string.format("[gps=%d,%d]", loco.position.x, loco.position.y)})
    for _, player in pairs(force.players) do
      player.add_custom_alert(loco, {type = "item", name = "gr-water-tower"}, {"gold-rush.ran-dry-alert"}, true)
    end
  end
end

script.on_nth_tick(C.SAMPLE, function()
  local dry, stuck, slow = S.sample()
  for _, train in ipairs(slow) do
    local a, b = T.bump(train)
    if a then G.announce_coupling(a, b, true) end
  end
  announce_dry(dry)
  for _, s in ipairs(stuck) do
    game.print({"gold-rush.station-stuck", F.name(s.force_index), C.TOWN_BY_ID[s.town_id].name})
  end
end)

script.on_nth_tick(C.DOCK_INTERVAL, function()
  G.apply_edits(false)
  local changed = D.process()
  for fi in pairs(changed) do
    local force = game.forces[fi]
    if force then G.update_balance(force) end
  end
end)

-- Hawks and tumbleweed are pictures the script moves (scripts/wildlife.lua).
script.on_nth_tick(2, Wl.fly)

script.on_event(defines.events.on_runtime_mod_setting_changed, function(e)
  if e.setting == "gr-wildlife" then Wl.setting_changed() end
  if e.setting == "gr-telegraph-poles" then Sc.string_all() end
  if e.setting == "gr-water-fee-cap" then S.redraw_signs() end
  -- A new goal is news to everyone.
  if e.setting == "gr-goal" or e.setting == "gr-goal-fortune" or e.setting == "gr-goal-hours" then
    game.print({"gold-rush.goal-now", G.goal_text()})
  end
end)

-- Once a second, and once every ten -----------------------------------------------------------
-- These jobs used all to be done on the same tick: every sixtieth tick did a second's worth of
-- work at once, and every six-hundredth did the ten-second jobs on top of it. A long tick is a
-- dropped frame however short the ticks around it are, so each job now has a tick of the second
-- to itself. They are odd ticks that are no multiple of five, which keeps them clear of the
-- water and toll meter (every 5 ticks), the platforms (every 20) and the hawks (every 2).

-- Stoke and water the engines. What was paid for water at another company's tower is shown
-- above the engine.
local function second_engines()
  local dry, paid = S.service()
  announce_dry(dry)
  if #paid > 0 then G.announce_water(paid) end
end

local function second_industry() I.update() end

-- Things to look at and listen to: none of it changes the game.
local function second_scenery()
  Sc.work()
  Sc.bells()
end

-- (The herds themselves are looked after one or two to a tick: see the end of this part.)
local function second_wildlife(tick, phase)
  Wl.ambience()
  if (tick - phase) % C.WILDLIFE.check == 0 then Wl.bring_on() end
end

local function second_tags() W.place_pending_tags() end

-- Land being bid for: the auctions whose time is up are closed. Nothing is looked at while
-- nothing is being bid for.
local function second_auctions(tick)
  if not storage.auctions then A.init() end   -- (a game saved by a build from before auctions)
  if not next(storage.auctions) then return end
  for _, au in ipairs(A.settle(tick)) do
    game.print({"gold-rush.auction-won", F.name(au.bidder), C.PARCEL_BY_ID[au.parcel].name, G.money(au.bid)})
    local force = game.forces[au.bidder]
    if force then
      G.update_balance(force)
      G.deed_notice(force, au.parcel)
    end
  end
end

-- Prospecting: a company with somebody on land it has yet to prospect is a second further on.
local function second_prospecting()
  -- A game saved by an unfinished build of 0.9.0, from before land was prospected, is not told
  -- that the mod has changed (its version is the same): its land is put right here, once.
  if not storage.deposit_seed then
    P.init()
    resurvey()
    storage.deposit_rules = C.DEPOSIT.rules
    G.reset_windows()
  elseif storage.deposit_rules ~= C.DEPOSIT.rules then
    -- (The same for a game saved by 0.9.1 while 0.9.2 was being made.)
    regrade()
    G.reset_windows()
  end
  for _, r in ipairs(P.tick()) do
    local force = game.forces[r.force_index]
    if force then G.prospect_notice(force, r.parcel_id, r.result, r.found) end
  end
end

-- Trains standing on, or across, another company's track.
local function second_demurrage()
  local changed, notices = T.demurrage()
  for _, n in ipairs(notices) do
    local payer, owner = game.forces[n.payer], n.owner and game.forces[n.owner] or nil
    local where = n.entity.valid and string.format("[gps=%d,%d]", n.entity.position.x, n.entity.position.y) or ""
    if n.kind == "warn" then
      if payer then
        payer.print({"gold-rush.demurrage-warn", F.name(n.owner), tostring(n.minutes), where})
        if n.entity.valid then
          for _, player in pairs(payer.players) do
            player.add_custom_alert(n.entity, {type = "item", name = "rail"}, {"gold-rush.demurrage-alert", F.name(n.owner)}, true)
          end
        end
      end
    elseif n.kind == "start" then
      if payer then
        payer.print({"gold-rush.demurrage-start", F.name(n.owner), G.money(n.rate), where})
        if n.entity.valid then
          for _, player in pairs(payer.players) do
            player.add_custom_alert(n.entity, {type = "item", name = "rail"}, {"gold-rush.demurrage-alert", F.name(n.owner)}, true)
          end
        end
      end
      if owner then owner.print({"gold-rush.demurrage-earn", F.name(n.payer), G.money(n.rate), where}) end
    elseif n.kind == "town" then
      if payer then
        payer.print({"gold-rush.standing-warn", C.TOWN_BY_ID[n.town].name, tostring(n.minutes), where})
        if n.entity.valid then
          for _, player in pairs(payer.players) do
            player.add_custom_alert(n.entity, {type = "item", name = "rail"}, {"gold-rush.standing-alert", C.TOWN_BY_ID[n.town].name}, true)
          end
        end
      end
    else
      game.print({"gold-rush.demurrage-long", F.name(n.payer), F.name(n.owner), tostring(n.minutes), where})
    end
  end
  for fi in pairs(changed) do
    local force = game.forces[fi]
    if force then G.update_balance(force) end
  end
end

-- Every ten seconds: the towns' trade, growth, land tax, loan interest and net worth.
local function ten_seconds()
  for _, g in ipairs(E.update()) do
    local name = C.TOWN_BY_ID[g.id].name
    game.print({"gold-rush.town-grew", name, tostring(g.level)})
    W.town_grew(g.id)   -- its badge and map tag show the new level and population
    -- The town's purse, shared among the companies that kept it supplied.
    for _, s in ipairs(g.shares) do
      local force = game.forces[s.force_index]
      if force then force.print({"gold-rush.town-purse", name, G.money(s.amount), tostring(math.floor(100 * s.share + 0.5))}) end
    end
  end
  storage.next_tax = storage.next_tax or (game.tick - game.tick % C.DEED.tax_period + C.DEED.tax_period)
  if game.tick >= storage.next_tax then
    storage.next_tax = storage.next_tax + C.DEED.tax_period
    for fi, t in pairs(Land.collect_tax()) do
      local force = game.forces[fi]
      if force then
        force.print({t.short > 0 and "gold-rush.tax-short" or "gold-rush.tax-paid", G.money(t.tax), G.money(t.short)})
      end
    end
  end
  storage.next_interest = storage.next_interest or (game.tick - game.tick % C.LOAN.period + C.LOAN.period)
  if game.tick >= storage.next_interest then
    storage.next_interest = storage.next_interest + C.LOAN.period
    for _, r in ipairs(E.collect_interest()) do
      local force = game.forces[r.force_index]
      if force then
        force.print({r.short > 0 and "gold-rush.interest-short" or "gold-rush.interest-paid", G.money(r.due), G.money(r.short)})
      end
    end
  end
  S.settle_fees()
  F.update_net_worth()
  -- The goal, if the game has one, is looked at once net worth has been counted.
  local won = Goal.check()
  if won then G.announce_winner(won) end
  for fi in pairs(storage.companies) do
    local force = game.forces[fi]
    if force then G.update_balance(force) end
  end
end

-- Which tick of the second each job has.
local EACH_SECOND = {[1] = second_engines, [7] = second_industry, [13] = second_scenery, [19] = second_wildlife,
  [23] = second_tags, [31] = second_demurrage, [21] = second_auctions,
  [33] = second_prospecting}
local TEN_SECONDS_AT = 29
-- The players' windows are put right once a second each, and the players take turns: a table
-- in the ledger is the dearest thing there is to redraw, and six players with the ledger open
-- would otherwise have theirs redrawn on the same tick.
local WINDOW_TICKS = {37, 41, 43, 47, 49, 53, 59, 3, 9, 11, 17, 27}
local WINDOW_TURN = {}
for turn, phase in ipairs(WINDOW_TICKS) do WINDOW_TURN[phase] = turn - 1 end

-- Track that would jam a town's station. Every town is looked at once in C.STATION.check ticks,
-- one town to a tick: on these two ticks of each second, in the order of C.TOWNS, which leaves
-- room for 60 towns in thirty seconds. Looking at all 28 on one tick was the dearest thing the
-- ten-second job did. They are even ticks, clear of every job above; only the hawks (every
-- other tick) share them.
local JAM_TICKS = {6, 36}
local JAM_TURN = {}
for turn, phase in ipairs(JAM_TICKS) do JAM_TURN[phase] = turn - 1 end
-- The town whose turn it is on this tick, if any.
local function jam_town(tick)
  local turn = JAM_TURN[tick % 60]
  if not turn then return nil end
  return C.TOWNS[math.floor((tick % C.STATION.check) / 60) * #JAM_TICKS + turn + 1]
end
local function station_jams(def)
  for fi in pairs(W.find_jams_at(def.id) or {}) do
    local force = game.forces[fi]
    if force then force.print({"gold-rush.station-jam", def.name}) end
  end
end

-- The herds are looked after in turns, each once in C.WILDLIFE.check ticks, by its number: on
-- the ticks that end in 2 (2, 12, 22 ...), which are clear of the meters and of every job above.
local HERD_TURNS = C.WILDLIFE.check / 10

script.on_event(defines.events.on_tick, function(e)
  if next(storage.braking) then S.brake() end
  local tick = e.tick
  local phase = tick % 60
  local job = EACH_SECOND[phase]
  if job then
    job(tick, phase)
  else
    local turn = WINDOW_TURN[phase]
    if turn then G.refresh_turn(turn, #WINDOW_TICKS) end
  end
  if tick % C.ECONOMY_INTERVAL == TEN_SECONDS_AT then ten_seconds() end
  local jam = JAM_TURN[phase] and jam_town(tick)
  if jam then station_jams(jam) end
  if tick % 10 == 2 then Wl.tend_turn(math.floor((tick % C.WILDLIFE.check) / 10), HERD_TURNS) end
end)

-- GUI ----------------------------------------------------------------------------------------

script.on_event(defines.events.on_gui_opened, G.on_gui_opened)
script.on_event(defines.events.on_gui_closed, G.on_gui_closed)
script.on_event(defines.events.on_gui_click, G.on_gui_click)
script.on_event(defines.events.on_gui_checked_state_changed, G.on_gui_checked_state_changed)
script.on_event(defines.events.on_gui_switch_state_changed, G.on_gui_switch_state_changed)
script.on_event(defines.events.on_gui_selection_state_changed, G.on_gui_selection_state_changed)
script.on_event(defines.events.on_gui_text_changed, G.on_gui_text_changed)
script.on_event(defines.events.on_gui_confirmed, G.on_gui_confirmed)
script.on_event(defines.events.on_gui_selected_tab_changed, G.on_gui_selected_tab_changed)
script.on_event("gr-open", G.on_open_key)

-- Commands -----------------------------------------------------------------------------------

-- /gr-money <amount> [player]: put money in a company's account (or take it out), for testing.
commands.add_command("gr-money", {"gold-rush.cmd-money-help"}, function(cmd)
  local caller = cmd.player_index and game.get_player(cmd.player_index) or nil
  local function say(msg) if caller then caller.print(msg) else game.print(msg) end end
  if caller and not caller.admin then say({"gold-rush.cmd-admin-only"}) return end
  local amount, who = (cmd.parameter or ""):match("^%s*(%-?[%d%.]+)%s*(.-)%s*$")
  amount = tonumber(amount)
  if not amount then say({"gold-rush.cmd-money-help"}) return end
  local target = caller
  if who and who ~= "" then target = game.get_player(who) end
  if not target then say({"gold-rush.cmd-no-player"}) return end
  local force = target.force
  if not storage.companies[force.index] then say({"gold-rush.cmd-no-player"}) return end
  E.add_balance(force.index, amount)
  G.update_balance(force)
  say({"gold-rush.cmd-money-done", G.money(amount), F.name(force.index), G.money(E.balance(force.index))})
end)

-- /gr-ports: lay the ports that could not be laid at the towns of an older game, now that the
-- ground has been cleared for them. /gr-ports right (or left) turns every station round, for
-- trains that keep to that side.
commands.add_command("gr-ports", {"gold-rush.cmd-ports-help"}, function(cmd)
  local caller = cmd.player_index and game.get_player(cmd.player_index) or nil
  local function say(msg) if caller then caller.print(msg) else game.print(msg) end end
  if caller and not caller.admin then say({"gold-rush.cmd-admin-only"}) return end
  local hand = cmd.parameter and cmd.parameter:match("^%s*(%a+)%s*$")
  if hand == "left" or hand == "right" then
    if W.turn_stations(hand) then
      G.reset_windows()
      game.print({"gold-rush.stations-turned", {"gold-rush.hand-" .. hand}, {"gold-rush.round-" .. hand}})
    else
      say({"gold-rush.cmd-ports-same", {"gold-rush.hand-" .. hand}})
    end
    return
  elseif cmd.parameter and cmd.parameter:match("%S") then
    say({"gold-rush.cmd-ports-help"})
    return
  end
  local laid, left = W.refit_stations(true)
  if laid > 0 then game.print({"gold-rush.ports-laid", {"gold-rush.hand-" .. storage.station_hand}}) end
  say({"gold-rush.cmd-ports-done", tostring(laid), tostring(left)})
end)

-- For other mods and for the test harness ------------------------------------------------------

remote.add_interface("GoldRush", {
  get_balance = function(force_index) return E.balance(force_index) end,
  add_balance = function(force_index, amount)
    local b = E.add_balance(force_index, amount)
    local force = game.forces[force_index]
    if force then G.update_balance(force) end
    return b
  end,
  get_account = function(force_index)
    local a = E.account(force_index)
    return {balance = a.balance, debts = a.debts, total_debt = E.total_debt(force_index), toll_rate = E.toll_rate(force_index),
      toll_pending = a.toll_pending, tolls_paid = a.tolls_paid, tolls_earned = a.tolls_earned, deeds = a.deeds,
      loan = a.loan, arrears = a.arrears == true, loan_limit = E.loan_limit(force_index), can_borrow = E.can_borrow(force_index),
      interest_paid = a.interest_paid, tax_paid = a.tax_paid, dues_paid = a.dues_paid,
      supplied = a.supplied, bonus_earned = a.bonus_earned, water_paid = a.water_paid, water_earned = a.water_earned,
      held = a.held or 0}
  end,
  pay = function(from, to, amount) return E.pay(from, to, amount) end,
  refit_towns = function(again)
    if again then storage.town_plan = nil end
    return W.refit_towns()
  end,
  get_town = function(town_id)
    local town, def = storage.towns[town_id], C.TOWN_BY_ID[town_id]
    if not town then return nil end
    local goods, scale = {}, E.scale(town_id)
    for item, g in pairs(town.goods) do
      goods[item] = {stock = g.stock, ask = E.ask(town_id, item), bid = E.bid(town_id, item),
        target = def.goods[item].target * scale, rate = def.goods[item].rate * scale}
    end
    return {id = town_id, name = def.name, kind = def.kind, bank = def.bank == true, position = town.position,
      surface_index = town.surface_index, treasury = town.treasury, goods = goods, level = town.level,
      progress = town.progress, dues = def.dues, stop = town.stop, ports = town.ports, suppliers = town.suppliers,
      shortages = E.shortages(town_id)}
  end,
  -- For scenario scripts: give a town money (or take it away).
  add_treasury = function(town_id, amount)
    local town = storage.towns[town_id]
    town.treasury = E.round2(math.max(0, town.treasury + amount))
    return town.treasury
  end,
  list_towns = function()
    local ids = {}
    for _, def in ipairs(C.TOWNS) do ids[#ids + 1] = def.id end
    return ids
  end,
  buy = function(force_index, town_id, item, n, max_price) return E.buy(force_index, town_id, item, n, max_price) end,
  sell = function(force_index, town_id, item, n, min_price) return E.sell(force_index, town_id, item, n, min_price) end,
  -- town_id may be a depot's key, or "everywhere" for the company's orders for every market.
  set_order = function(force_index, town_id, item, order)
    local o = E.order(force_index, town_id, item)
    for k, v in pairs(order) do o[k] = v end
  end,
  order_at = function(force_index, key, item) return E.order_at(force_index, key, item) end,
  -- Trade by hand as a player, exactly as the window's buttons do. n = 0 sells everything carried.
  player_trade = function(player_index, town_id, item, n, action)
    local player = game.get_player(player_index)
    if player then G.hand_trade(player, {gr = action, market = town_id, item = item, n = n}) end
  end,
  open_ledger = function(player_index, tab)
    local player = game.get_player(player_index)
    if player then G.open_ledger(player, tab) end
  end,
  -- Companies and land
  -- claim: with a claim in the gold field and no cash, as companies began before 0.9.0.
  create_company = function(name, claim) return F.create(name, claim).index end,
  home = function() return F.home() end,
  -- Land auctions. set_active_companies: how many companies count as having a player in the
  -- game, for a game with no players in it (nil: count them).
  bid = function(force_index, parcel_id, amount, expected) return A.bid(force_index, parcel_id, amount, expected) end,
  next_bid = function(parcel_id) return A.next_bid(parcel_id) end,
  get_auction = function(parcel_id) return A.get(parcel_id) end,
  settle_auctions = function(now) return A.settle(now) end,
  set_active_companies = function(n) storage.active_companies = n end,
  -- For the tests, which can't wait five minutes: when a parcel's bidding closes.
  set_auction_ends = function(parcel_id, ends) storage.auctions[parcel_id].ends = ends end,
  bidding = function() return A.bidding() end,
  -- Prospecting. stand: one of the company's people spends `ticks` on a parcel.
  prospect_stand = function(force_index, parcel_id, ticks) return P.stand(force_index, parcel_id, ticks) end,
  prospect_buy = function(force_index, parcel_id, town_id, expected) return P.buy(force_index, parcel_id, town_id, expected) end,
  prospect_fee = function(parcel_id) return P.fee(parcel_id) end,
  prospect_progress = function(force_index, parcel_id) return P.progress(force_index, parcel_id) end,
  prospected = function(force_index, parcel_id) return P.known(force_index, parcel_id) end,
  -- What a company knows a parcel to hold (nil until it has prospected it), and what it does hold.
  get_assay = function(force_index, parcel_id) return P.assay(force_index, parcel_id) end,
  get_deposit = function(parcel_id) return Dep.assay(C.PARCEL_BY_ID[parcel_id]) end,
  resurvey_parcels = function(again)
    if again then storage.deposit_seed = nil end
    return W.resurvey_parcels()
  end,
  -- As a game saved before deposits were three ores: the kept assays forgotten, the rules unset.
  regrade_parcels = function()
    storage.deposit_rules = nil
    for _, p in pairs(storage.parcels) do p.assay = nil end
    return W.regrade_parcels()
  end,
  list_companies = function() return storage.companies end,
  get_claims = function() return storage.claims end,
  get_parcels = function()
    local out = {}
    for _, def in ipairs(C.PARCELS) do
      local p = storage.parcels[def.id]
      if p then
        out[#out + 1] = {id = def.id, name = def.name, kind = def.kind, size = def.size, price = def.price, centre = p.centre,
          half = p.half, owner = p.owner, asking = p.asking, open = p.open == true, paid = p.paid, laid = p.laid == true,
          tax = Land.tax(def), sell_back = Land.sell_back_price(def, p)}
      end
    end
    return out
  end,
  buy_parcel = function(force_index, parcel_id, expected, expected_owner) return Land.buy_parcel(force_index, parcel_id, expected, expected_owner) end,
  sell_parcel = function(force_index, parcel_id) return Land.sell_parcel(force_index, parcel_id) end,
  list_parcel = function(force_index, parcel_id, price) return Land.list_parcel(force_index, parcel_id, price) end,
  collect_tax = function() return Land.collect_tax() end,
  -- Freight depots: a company's own store
  get_depot = function(entity)
    local d = Depot.register(entity)
    if not d then return nil end
    local stop = Depot.station(d)
    return {key = M.depot_key(d), owner = Depot.owner(d), station = stop, station_name = stop and stop.backer_name,
      prices = d.prices, sold = d.sold, bought = d.bought, goods = Depot.goods(d)}
  end,
  set_price = function(entity, item, field, value) return Depot.set_price(Depot.register(entity), item, field, value) end,
  market_buy = function(force_index, key, item, n, max_price) return M.buy(force_index, key, item, n, max_price) end,
  market_sell = function(force_index, key, item, n, min_price) return M.sell(force_index, key, item, n, min_price) end,
  market_of_stop = function(stop) return M.of_stop(stop) end,
  market_prices = function(key, item) return M.ask(key, item), M.bid(key, item) end,
  -- The bank
  borrow = function(force_index, amount) return E.borrow(force_index, amount) end,
  repay = function(force_index, amount) return E.repay(force_index, amount) end,
  collect_interest = function() return E.collect_interest() end,
  find_jams = function() return W.find_jams() end,
  find_jams_at = function(town_id) return W.find_jams_at(town_id) end,
  -- The town whose station is looked over for jams on this tick of the game, if any.
  jam_town_at = function(tick) local def = jam_town(tick); return def and def.id end,
  -- The outermost rail of every way out of a town's station and of every way in.
  station_ends = function(town_id)
    local town = storage.towns[town_id]
    local outs, ins = St.ends(game.surfaces[town.surface_index], town.position, W.clockwise())
    return {outs = outs, ins = ins}
  end,
  -- "left" or "right": the side the trains keep to at the towns' stations.
  station_hand = function() return storage.station_hand end,
  turn_stations = function(hand) return W.turn_stations(hand) end,
  refit_stations = function(again)
    local laid, left = W.refit_stations(again)
    return {laid = laid, left = left}
  end,
  is_land = function(x, y) return Geo.is_land(x, y) end,
  is_mountain = function(x, y) return Geo.is_mountain(x, y) end,
  tile = function(lat, lon) return Geo.tile(lat, lon) end,
  zone = function(position) return Land.zone(position) end,
  can_build = function(force_index, position, name, type) return Land.allowed(force_index, position, name, type) end,
  check_built = function(entity) return Land.check_built(entity, nil) end,
  claim_free = function(position, built_over) return W.claim_site_free(position, built_over) end,
  backdate_standing = function(train_id, ticks)
    local st = storage.standing[train_id]
    if st then st.since = st.since - ticks end
  end,
  name_taken = function(stop) return W.name_taken(stop) end,
  fix_stop_name = function(stop, old_name) return W.fix_stop_name(stop, old_name) end,
  demurrage = function() return T.demurrage() end,
  age_ways = function(train_ids) T.age_ways(train_ids) end,
  standing = function(train_id) return storage.standing[train_id] end,
  on_built = function(entity) return Land.on_built({entity = entity}) end,
  -- visit is what the train has already sold and bought at this stop: it comes back filled in,
  -- to be handed to the next round.
  train_trade = function(train, force_index, key, visit)
    visit = visit or {}
    return D.trade(train, force_index, key, visit), visit
  end,
  engine_mined = function(entity) S.on_mined(entity, nil) end,
  net_worth = function(force_index) return F.net_worth(force_index) end,
  ranking = function() F.update_net_worth(); return F.ranking() end,
  -- Tolls and steam
  set_toll_rate = function(force_index, rate) E.set_toll_rate(force_index, rate) end,
  -- A water tower's fee: what it charges now, and a raise waiting out its notice.
  tower_fee = function(tower) return S.tower_fee(tower) end,
  set_tower_fee = function(tower, by, fee) return S.set_tower_fee(tower, by, fee) end,
  top_up_water = function(loco) return S.top_up(loco) end,
  -- The ending
  goal_check = function()
    local won = Goal.check()
    if won then G.announce_winner(won) end
    return won
  end,
  goal_arrived = function(train, town_id) Goal.arrived(train, town_id) end,
  goal_won = function() return Goal.won() end,
  goal_reset = function() Goal.reset() end,
  get_water = function(loco)
    local rec = storage.locos[loco.unit_number]
    return rec and rec.water, rec and rec.dry, S.capacity(loco)
  end,
  set_water = function(loco, amount)
    local rec = storage.locos[loco.unit_number]
    if rec then rec.water = amount end
  end,
  register_locomotive = function(loco) S.register(loco) end,
  pour_water = function(loco, amount) return S.pour(loco, amount) end,
  water_barrel = function(surface, position, by)
    local put, engine = S.barrel(surface, position, by)
    return put, engine
  end,
  -- Couplings
  bump = function(train) return T.bump(train) end,
  couple = function(a, b) return T.couple(a, b) end,
  uncouple = function(a, b) return T.uncouple(a, b) end,
  consist = function(train) return T.consist(train) end,
  -- Industry
  register_camp = function(entity) I.register(entity) end,
  update_camps = function() I.update() end,
  camp_timber = function(entity) return I.timber(entity) end,
  guard_timber = function(force_index, tree, buffer) return guard_timber(force_index, tree, buffer) end,
  guard_goods = function(taker, stack) return guard_goods(taker, stack) end,
  goods_kept_from = function(force_index, position) return Land.goods_kept_from(force_index, game.surfaces[1], position) end,
  holding_at = function(position) return Land.holding_at(position) end,
  add_missing_parcels = function() return W.add_missing_parcels() end,
  forget_parcel = function(parcel_id) storage.parcels[parcel_id] = nil end,   -- for testing a save from an older version
  add_missing_towns = function()
    local added, waiting = W.add_missing_towns()
    return {added = added, waiting = waiting}
  end,
  -- For testing a save from a version without this town: everything of it is taken off the
  -- map, its companies' name boards with it, and only its prices and treasury are kept.
  forget_town = function(town_id)
    local town = storage.towns[town_id]
    local surf, pos, r = game.surfaces[town.surface_index], town.position, St.reach()
    for _, e in pairs(surf.find_entities_filtered{area = {{pos.x - r, pos.y - r}, {pos.x + r, pos.y + r}}}) do
      if e.valid and e.type ~= "character" and e.type ~= "resource" and (e.force.name == "neutral" or e.name == "gr-name-board") then
        if e.unit_number then storage.stop_town[e.unit_number] = nil; storage.post_town[e.unit_number] = nil end
        e.destroy()
      end
    end
    town.position, town.stop, town.post, town.ports, town.ends = nil, nil, nil, nil, nil
  end,
  -- Towing
  standing_for = function(force_index)
    local out = {}
    for _, s in ipairs(T.standing_for(force_index)) do
      out[#out + 1] = {id = s.id, payer = s.payer, owner = s.owner, town = s.town, stood = s.stood, wait = s.wait, mine = s.mine}
    end
    return out
  end,
  tow = function(train_id, by) return T.tow(train_id, by) end,
  yard = function(force_index, town_id) return T.yard(force_index, town_id) end,
  collect_yard = function(force_index, town_id, inventory) return T.collect(force_index, town_id, inventory) end,
  camp_removed = function(entity) return I.removed(entity) end,
  reset_windows = function() return G.reset_windows() end,
  yard_put = function(force_index, town_id, stack) return T.yard_put(force_index, town_id, stack) end,
  nearest_town = function(position) return W.nearest_town(position) end,
  -- Scenery and wildlife
  latlon = function(x, y) local lat, lon = Geo.latlon(x, y); return {lat = lat, lon = lon} end,
  region = function(x, y) return (Geo.region(x, y)) end,
  dress_chunk = function(cx, cy, careful) return Sc.dress(game.surfaces[1], cx, cy, careful) end,
  scenery_upgrade = function(forget)
    if forget then storage.scenery.caught_up, storage.scenery.strung, storage.scenery.lit, storage.scenery.home_only = nil, nil, nil, nil end
    local chunks, poles, lamps = Sc.upgrade()
    return {chunks = chunks, poles = poles, lamps = lamps}
  end,
  scenery_work = function() Sc.work(); return #storage.scenery.queue end,
  rail_pole = function(rail) return storage.scenery.poles[rail.unit_number] end,
  string_all = function() return Sc.string_all() end,
  bells = function() return Sc.bells() end,
  wild_spawn = function(kind, x, y)
    local herd = Wl.spawn(game.surfaces[1], kind, x, y)
    return herd and herd.id
  end,
  wild_herd = function(id)
    local h = storage.wild.herds[id]
    return h and {id = h.id, kind = h.kind, x = h.x, y = h.y, state = h.state, members = h.members}
  end,
  wild_herds = function() local n = 0; for _ in pairs(storage.wild.herds) do n = n + 1 end; return n end,
  wild_scare = function(id, x, y) return Wl.scare(storage.wild.herds[id], x, y) end,
  wild_tick = function() Wl.tick() end,
  wild_tend_turn = function(turn, turns) Wl.tend_turn(turn, turns) end,
  wild_bring_on = function() Wl.bring_on() end,
  wild_clear = function() Wl.clear() end,
  wild_calm = function(id) storage.wild.herds[id].calm_at = game.tick end,
  wild_keep = function(id, keep) storage.wild.herds[id].kept = keep ~= false end,   -- for testing, where nobody is playing
  add_hawk = function(x, y) local h = Wl.add_hawk(game.surfaces[1], x, y); return {body = h.body, shadow = h.shadow} end,
  add_weed = function(x, y, vx, vy) local w = Wl.add_weed(game.surfaces[1], x, y, vx, vy); return {body = w.body, shadow = w.shadow} end,
  flyers = function() return #storage.wild.hawks, #storage.wild.weeds end,
  ambience = function() Wl.ambience() end,
  set_setting = function(name, value) settings.global[name] = {value = value} end,   -- only the mod that owns a setting may change it
})

-- The window tests run inside this mod, with a stand-in player (see tests/core/README.md).
-- Nothing is loaded unless the test mod is enabled.
if script.active_mods["gr-test"] then
  require("__gr-test__/guitest")({C = C, E = E, F = F, G = G, W = W, Land = Land, S = S, Depot = Depot, M = M, T = T, A = A, P = P})
end
