-- The readout at the top of the screen, the trading window (for towns and for other companies'
-- freight depots), the ledger, and the panels beside the train window and the depot window.
local C = require("scripts.config")
local E = require("scripts.economy")
local F = require("scripts.companies")
local Land = require("scripts.land")
local S = require("scripts.steam")
local Geo = require("scripts.geo")
local Depot = require("scripts.depots")
local M = require("scripts.market")
local T = require("scripts.trains")
local Goal = require("scripts.goal")
local A = require("scripts.auction")
local P = require("scripts.prospect")
local G = {}

-- Players are looked up through here so the tests can put a stand-in player in their place.
-- In a normal game the list is empty.
G.stand_ins = {}
local function get_player(index) return G.stand_ins[index] or game.get_player(index) end
local function players_of(force)
  local list = {}
  for _, p in pairs(force.players) do list[#list + 1] = p end
  for _, p in pairs(G.stand_ins) do
    if p.force == force then list[#list + 1] = p end
  end
  return list
end

function G.init()
  storage.gui = storage.gui or {}                -- player index -> the open trading window
  storage.gui_ledger = storage.gui_ledger or {}  -- player index -> the open ledger
  storage.gui_depot = storage.gui_depot or {}    -- player index -> the price list beside an open depot
  storage.gui_train = storage.gui_train or {}    -- player index -> station names in the train panel's list
  storage.gui_edits = storage.gui_edits or {}    -- player index -> what they have typed but not yet settled on
  storage.gui_seen = storage.gui_seen or {}      -- player index -> the prices a store's window has shown them
  storage.gui_tower = storage.gui_tower or {}    -- player index -> the fee panel beside an open water tower
  storage.gui_where = storage.gui_where or {}    -- player index -> where they last left each window, by name
  storage.gui_ledger_tab = storage.gui_ledger_tab or {}   -- player index -> the ledger tab they last looked at
end

-- What a store's window has shown a player. A store's prices are its owner's to move, by
-- rewriting them or by shifting stock under a sliding price, so a visitor only trades by hand at
-- a price that has been in front of them for a moment. Kept apart from the window, because the
-- window is rebuilt whenever the owner changes which goods the store deals in.
local function seen_prices(player, key)
  storage.gui_seen = storage.gui_seen or {}
  local seen = storage.gui_seen[player.index]
  if not seen or seen.market ~= key then
    seen = {market = key, items = {}}
    storage.gui_seen[player.index] = seen
  end
  return seen.items
end

-- How a store's prices for a good slide with its stock, as text: "" where they don't slide. The
-- window shows the price of one, but a batch of ten or a hundred is priced one at a time along
-- this curve, so an owner who sets a price sliding, or changes how far it slides, has changed
-- what a batch costs even where the price of the first one is the same.
local function slide_of(key, item)
  local d = M.depot(key)
  local p = d and d.prices[item]
  if p and p.slide and p.want and p.want > 0 then return tostring(p.want) end
  return ""
end

local function show_prices(player, key, item, ask, bid)
  local items = seen_prices(player, key)
  local s = items[item]
  local slide = slide_of(key, item)
  if not s then
    s = {}
    items[item] = s
  else
    -- Worse for the visitor than what was showing, or a price where there was none.
    if ask and (not s.ask or ask > s.ask + 0.005) then s.ask_tick = game.tick end
    if bid and (not s.bid or bid < s.bid - 0.005) then s.bid_tick = game.tick end
    if s.slide and s.slide ~= slide then s.slide_tick = game.tick end
  end
  s.ask, s.bid, s.slide = ask, bid, slide
end

-- A number typed into a field, or nil. Anything that isn't a sensible amount counts as nothing.
local function typed(text)
  local v = tonumber(text)
  if not v or v ~= v or v < 0 or v > 1e9 then return nil end
  return v
end

-- A window that is rebuilt or taken away under a player forgets what they were half-way through
-- typing into it: it is never acted on.
local function drop_edits(player, kind)
  local edits = storage.gui_edits and storage.gui_edits[player.index]
  if not edits then return end
  for key, edit in pairs(edits) do
    if edit.tags.gr == kind then edits[key] = nil end
  end
  if not next(edits) then storage.gui_edits[player.index] = nil end
end

local function money(x)
  if x ~= x or x == math.huge or x == -math.huge then return "?" end
  local s = string.format("%.2f", x)
  local whole, frac = s:match("^(%-?%d+)(%.%d+)$")
  whole = whole:reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", ""):gsub("^%-,", "-")
  return whole .. frac
end
G.money = money

-- A whole number with thousands marked: "2,400".
local function count(n) return (money(n):gsub("%.%d+$", "")) end

local WHITE = {r = 1, g = 1, b = 1}
local SHORT = {r = 1, g = 0.45, b = 0.35}
local GOLD = {r = 1, g = 0.8, b = 0.3}

local function complain(player, key)
  player.create_local_flying_text{text = {"gold-rush." .. key}, create_at_cursor = true}
end

local function titlebar(frame, caption, close)
  local bar = frame.add{type = "flow", direction = "horizontal"}
  bar.drag_target = frame
  bar.add{type = "label", caption = caption, style = "frame_title", ignored_by_interaction = true}
  local drag = bar.add{type = "empty-widget", style = "draggable_space_header", ignored_by_interaction = true}
  drag.style.horizontally_stretchable = true
  drag.style.height = 24
  drag.style.minimal_width = 40
  bar.add{type = "sprite-button", style = "close_button", sprite = "utility/close", tags = {gr = close or "close"}}
end

local function header(tbl, keys)
  for _, key in ipairs(keys) do tbl.add{type = "label", style = "bold_label", caption = {"gold-rush." .. key}} end
end

local function wrapped(parent, caption, width)
  local l = parent.add{type = "label", caption = caption}
  l.style.single_line = false
  l.style.maximal_width = width or 720
  return l
end

-- How a window explains itself: a paragraph of help, in grey, so that the figures stand out.
local HELP = {r = 0.7, g = 0.7, b = 0.7}
local function help_text(parent, caption, width)
  local l = wrapped(parent, caption, width)
  l.style.font_color = HELP
  return l
end

-- A bold heading over a part of a window.
local function heading(parent, caption)
  local l = parent.add{type = "label", style = "bold_label", caption = caption}
  l.style.top_margin = 6
  return l
end

-- Set a label's caption only when what it says has changed. `said` is the caption as a plain
-- string, kept in `st.said` under `key`: a caption set every second that says the same thing
-- is wasted work, and costs more as players open more windows.
local function show(st, key, label, caption, said)
  st.said = st.said or {}
  if st.said[key] == said then return end
  st.said[key] = said
  label.caption = caption
end

-- A figure with a small caption over it, as in a card of figures.
local function figure(parent, caption, tooltip)
  local flow = parent.add{type = "flow", direction = "vertical"}
  flow.style.vertical_spacing = 0
  local head = flow.add{type = "label", caption = caption, tooltip = tooltip}
  head.style.font_color = HELP
  local value = flow.add{type = "label", style = "heading_2_label", caption = "", tooltip = tooltip}
  return value
end

-- A window opens where the player last left it, or in the middle of the screen the first time.
local function put_where_left(player, frame)
  local where = storage.gui_where and storage.gui_where[player.index]
  local at = where and where[frame.name]
  -- Only where it can still be seen: the screen may have been made smaller since.
  local screen = player.display_resolution
  -- No window is taller than the screen: its lists (scroll panes give way to a parent's greatest
  -- height) shrink to fit, so that nothing in it is pushed off the bottom.
  local scale = player.display_scale
  if screen and scale and scale > 0 then
    frame.style.maximal_height = math.max(480, math.floor(screen.height / scale) - 48)
  end
  if at and screen and at.x >= 0 and at.y >= 0 and at.x < screen.width - 120 and at.y < screen.height - 80 then
    frame.location = at
  else
    frame.auto_center = true
  end
end

-- Remember where a window was before it is taken away.
local function note_where(player, frame)
  if not (frame and frame.valid and frame.location) then return end
  storage.gui_where = storage.gui_where or {}
  local where = storage.gui_where[player.index] or {}
  storage.gui_where[player.index] = where
  where[frame.name] = {x = frame.location.x, y = frame.location.y}
end

local function small_button(parent, caption, tags, width)
  local b = parent.add{type = "button", caption = caption, tags = tags}
  b.style.minimal_width = 0
  b.style.width = width or 44
  b.style.height = 24
  b.style.left_padding = 0
  b.style.right_padding = 0
  return b
end

local function good_cell(parent, item, tooltip)
  local flow = parent.add{type = "flow", direction = "horizontal"}
  flow.style.vertical_align = "center"
  flow.add{type = "sprite", sprite = "item/" .. item, tooltip = tooltip}
  flow.add{type = "label", caption = prototypes.item[item].localised_name, tooltip = tooltip}
  return flow
end

local function number_field(parent, value, tags, width)
  local t = parent.add{type = "textfield", text = value and tostring(value) or "", numeric = true,
    allow_decimal = true, allow_negative = false, tags = tags}
  t.style.width = width or 80
  return t
end

-- "42 km NE", measured from where the player stands.
local function where_from(origin, position)
  local dx, dy = position.x - origin.x, position.y - origin.y
  local km = math.floor(math.sqrt(dx * dx + dy * dy) + 0.5)
  return {"gold-rush.where", tostring(km), Geo.bearing(origin, position)}, km
end

local function price_text(p) return p and ("$" .. money(p)) or "—" end

-- Standing orders -------------------------------------------------------------------------------

-- What an order says, in a few words: "Sell, $12.00 or more", "Buy up to 200, $4.00 or less",
-- or both of them where the order does both.
local function order_text(item, o)
  if not (o and (o.sell or o.buy)) then return "—" end
  local sells, buys
  if o.sell then
    sells = o.sell_min and {"", {"gold-rush.order-sells"}, {"gold-rush.order-at-least", money(o.sell_min)}} or {"gold-rush.order-sells"}
  end
  if o.buy then
    local what = ((o.buy_qty or 0) == 0 and item == "coal") and {"gold-rush.order-buys-fuel"} or {"gold-rush.order-buys", tostring(o.buy_qty or 0)}
    buys = o.buy_max and {"", what, {"gold-rush.order-at-most", money(o.buy_max)}} or what
  end
  if sells and buys then return {"gold-rush.order-both", sells, buys} end
  return sells or buys
end

-- The orders for one market as a table, or the company's orders for everywhere (key =
-- E.EVERYWHERE). A market's table also says what the order for everywhere is, good by good,
-- and has a box to keep that order out of this market. Returns those labels, by good.
local function orders_table(parent, fi, key, goods)
  local everywhere = key == E.EVERYWHERE
  local ot = parent.add{type = "table", column_count = everywhere and 6 or 8}
  ot.style.horizontal_spacing = 16
  local columns = {"col-good", "col-sell-order", "col-sell-min", "col-buy-order", "col-buy-max", "col-buy-qty"}
  if not everywhere then columns[7], columns[8] = "col-everywhere", "col-not-here" end
  header(ot, columns)
  local notes = {}
  for _, item in ipairs(goods) do
    local o = E.order(fi, key, item)
    good_cell(ot, item)
    ot.add{type = "checkbox", state = o.sell, tags = {gr = "order", market = key, item = item, field = "sell"}}
    number_field(ot, o.sell_min, {gr = "order", market = key, item = item, field = "sell_min"})
    ot.add{type = "checkbox", state = o.buy, tags = {gr = "order", market = key, item = item, field = "buy"}}
    number_field(ot, o.buy_max, {gr = "order", market = key, item = item, field = "buy_max"})
    number_field(ot, (o.buy_qty or 0) > 0 and o.buy_qty or nil, {gr = "order", market = key, item = item, field = "buy_qty"})
    if not everywhere then
      notes[item] = ot.add{type = "label", caption = ""}
      ot.add{type = "checkbox", state = o.skip == true, tooltip = {"gold-rush.not-here-tooltip"},
        tags = {gr = "order", market = key, item = item, field = "skip"}}
    end
  end
  return notes
end

local function refresh_order_notes(fi, notes)
  local all = E.account(fi).orders[E.EVERYWHERE] or {}
  for item, label in pairs(notes or {}) do
    if label.valid then label.caption = order_text(item, all[item]) end
  end
end

-- Readout and the train panel ----------------------------------------------------------------

function G.create_hud(player)
  local top = player.gui.top
  if top.gr_hud then top.gr_hud.destroy() end
  local frame = top.add{type = "frame", name = "gr_hud", direction = "horizontal"}
  frame.style.vertical_align = "center"
  frame.add{type = "label", name = "gr_balance", style = "heading_2_label", tooltip = {"gold-rush.balance-tooltip"},
    caption = {"gold-rush.balance", money(E.balance(player.force.index))}}
  frame.add{type = "button", name = "gr_ledger_button", caption = {"gold-rush.ledger"}, tooltip = {"gold-rush.ledger-tooltip"},
    tags = {gr = "ledger"}}

  -- Beside the train window: the water gauge, and a list of places to send the train.
  local rel = player.gui.relative
  if rel.gr_train_water then rel.gr_train_water.destroy() end
  local panel = rel.add{type = "frame", name = "gr_train_water", direction = "vertical", caption = {"gold-rush.water-title"},
    anchor = {gui = defines.relative_gui_type.train_gui, position = defines.relative_gui_position.right}}
  panel.style.width = 280
  local inner = panel.add{type = "frame", name = "inner", direction = "vertical", style = "inside_shallow_frame_with_padding"}
  local bar = inner.add{type = "progressbar", name = "bar", value = 0}
  bar.style.horizontally_stretchable = true
  bar.style.color = {r = 0.35, g = 0.65, b = 1}
  inner.add{type = "label", name = "amount", caption = ""}
  inner.add{type = "label", name = "range", caption = ""}
  local by_tower = inner.add{type = "label", name = "tower", caption = ""}
  by_tower.style.single_line = false
  by_tower.style.maximal_width = 240
  local help = inner.add{type = "label", name = "hint", caption = {"gold-rush.water-tooltip"}}
  help.style.single_line = false
  help.style.maximal_width = 240
  help.style.font_color = {r = 0.7, g = 0.7, b = 0.7}

  local stops = panel.add{type = "frame", name = "stops", direction = "vertical", style = "inside_shallow_frame_with_padding"}
  stops.add{type = "label", style = "bold_label", caption = {"gold-rush.send-train"}}
  local list = stops.add{type = "drop-down", name = "list", items = {}}
  list.style.horizontally_stretchable = true
  list.style.maximal_width = 240
  stops.add{type = "button", name = "add_stop", caption = {"gold-rush.add-stop"}, tags = {gr = "add-stop"}}
  local note = stops.add{type = "label", name = "note", caption = {"gold-rush.send-train-help"}}
  note.style.single_line = false
  note.style.maximal_width = 240
  note.style.font_color = {r = 0.7, g = 0.7, b = 0.7}
end

function G.update_balance(force)
  local text = money(E.balance(force.index))
  for _, player in ipairs(players_of(force)) do
    local hud = player.gui.top.gr_hud
    if hud and hud.gr_balance then hud.gr_balance.caption = {"gold-rush.balance", text} end
  end
end

local function water_colour(share)
  if share < 0.15 then return {r = 1, g = 0.3, b = 0.2} end
  if share < 0.35 then return {r = 1, g = 0.75, b = 0.2} end
  return {r = 0.35, g = 0.65, b = 1}
end

local function open_train(player)
  local opened = (player.opened_gui_type == defines.gui_type.entity) and player.opened or nil
  return opened and opened.valid and opened.train or nil
end

local refresh_couplings

-- What the water costs at the towers a standing train has found beside it: free at the
-- company's own, the owner's fee at anyone else's. Only towers already found are named; nothing
-- is searched for here.
local function tower_line(train)
  local head = train.front_stock or train.carriages[1]
  if train.speed ~= 0 or not head then return "" end
  local fi, own = head.force.index, false
  for _, tower in ipairs(S.towers_by(train)) do
    local owner = tower.force.index
    if owner == fi then
      own = true
    elseif F.is_company(owner) then
      return {"gold-rush.water-at-tower", F.name(owner), money((S.tower_fee(tower)))}
    end
  end
  return own and {"gold-rush.water-at-own-tower"} or ""
end

-- The water gauge: a panel beside the train window for whichever train is open, and a small
-- bar at the left of the screen while the player rides one.
local function refresh_hud(player)
  local panel = player.gui.relative.gr_train_water
  local train = open_train(player)
  if train then refresh_couplings(player) end
  if panel and train then
    local held, cap, range, full = S.train_water(train)
    local share = cap > 0 and math.min(1, held / cap) or 0
    local inner = panel.inner
    inner.bar.value = share
    inner.bar.style.color = water_colour(share)
    inner.amount.caption = {"gold-rush.water-amount", tostring(math.floor(100 * share + 0.5))}
    inner.range.caption = {"gold-rush.water-range", tostring(math.floor(range)), tostring(math.floor(full))}
    if inner.tower then inner.tower.caption = tower_line(train) end
  end

  local left = player.gui.left
  local v = player.vehicle
  local riding = v and v.valid and v.train or nil
  local gauge = left.gr_ride_water
  if not riding then
    if gauge then gauge.destroy() end
    return
  end
  if not gauge then
    gauge = left.add{type = "frame", name = "gr_ride_water", direction = "vertical", caption = {"gold-rush.water-title"}}
    gauge.style.width = 200
    local bar = gauge.add{type = "progressbar", name = "bar", value = 0}
    bar.style.horizontally_stretchable = true
    gauge.add{type = "label", name = "range", caption = ""}
  end
  local held, cap, range, full = S.train_water(riding)
  local share = cap > 0 and math.min(1, held / cap) or 0
  gauge.bar.value = share
  gauge.bar.style.color = water_colour(share)
  gauge.range.caption = {"gold-rush.water-range", tostring(math.floor(range)), tostring(math.floor(full))}
end

-- Couplings: in the window of an engine or a car, the cars of its train from the front with a
-- switch at every coupling. Flipping one parts the train there. A car of the company's standing
-- close enough to couple on is listed at its end with the switch off, so a switch flipped by
-- mistake can be flipped back.
local GREY = {r = 0.7, g = 0.7, b = 0.7}

-- Where the list goes: in the panel beside an engine's window, or one of its own beside a car's.
local function couplings_box(player, opened)
  local rel = player.gui.relative
  local panel
  if opened.type == "locomotive" then
    panel = rel.gr_train_water
  else
    panel = rel.gr_car_couplings
    if not panel then
      panel = rel.add{type = "frame", name = "gr_car_couplings", direction = "vertical", caption = {"gold-rush.couplings"},
        anchor = {gui = defines.relative_gui_type.container_gui, position = defines.relative_gui_position.right, type = "cargo-wagon"}}
      panel.style.width = 280
    end
  end
  if not panel then return nil end
  local box = panel.couplings
  if not box then
    -- (made here rather than with the panel, so a game saved before there were couplings gets it)
    box = panel.add{type = "frame", name = "couplings", direction = "vertical", style = "inside_shallow_frame_with_padding"}
    if opened.type == "locomotive" then box.add{type = "label", style = "bold_label", caption = {"gold-rush.couplings"}} end
    local list = box.add{type = "scroll-pane", name = "list"}
    list.style.maximal_height = 260
    list.style.horizontally_stretchable = true
    local note = box.add{type = "label", name = "note", caption = {"gold-rush.couplings-help", tostring(math.floor(C.COUPLE.speed * 216 + 0.5))}}
    note.style.single_line = false
    note.style.maximal_width = 240
    note.style.font_color = GREY
  end
  return box
end

-- Draw the list for the engine or car the player has open. It is only drawn again when the
-- train has changed, or when `again` says so (after a switch was flipped, to set it right).
refresh_couplings = function(player, again)
  local opened = (player.opened_gui_type == defines.gui_type.entity) and player.opened or nil
  if not (opened and opened.valid and opened.train) then return end
  local box = couplings_box(player, opened)
  if not box then return end
  local rows = T.consist(opened.train)
  local mine = opened.force == player.force
  local parts = {}
  for i, r in ipairs(rows) do parts[i] = (r.loose and "-" or "") .. r.car.unit_number end
  local drawn = table.concat(parts, " ") .. " @" .. opened.unit_number .. (mine and "" or " theirs")
  local list = box.list
  if not again and list.tags.drawn == drawn then return end
  list.clear()
  list.tags = {drawn = drawn}
  for i, r in ipairs(rows) do
    if i > 1 then
      local before = rows[i - 1]
      local coupled = not (r.loose or before.loose)
      local switch = list.add{type = "switch", switch_state = coupled and "right" or "left",
        left_label_caption = {"gold-rush.coupling-off"}, right_label_caption = {"gold-rush.coupling-on"},
        tooltip = {"gold-rush.coupling-tooltip"}, tags = {gr = "coupling", a = before.car.unit_number, b = r.car.unit_number}}
      switch.enabled = mine
      switch.style.left_margin = 34
    end
    local row = list.add{type = "flow", direction = "horizontal"}
    row.style.vertical_align = "center"
    local icon = row.add{type = "sprite", sprite = "entity/" .. r.car.name, resize_to_sprite = false}
    icon.style.width = 28
    icon.style.height = 28
    local label = row.add{type = "label", caption = r.car.localised_name, style = (r.car == opened) and "bold_label" or "label"}
    if r.loose then label.style.font_color = GREY end
  end
end

-- Two cars coupled or parted: a sound where it happened, and a word for those of the company
-- on that surface.
function G.announce_coupling(a, b, coupled)
  local position = {x = (a.position.x + b.position.x) / 2, y = (a.position.y + b.position.y) / 2}
  a.surface.play_sound{path = coupled and "utility/build_medium" or "utility/wire_disconnect", position = position}
  for _, player in ipairs(players_of(a.force)) do
    if player.connected and player.surface_index == a.surface_index then
      player.create_local_flying_text{text = {coupled and "gold-rush.coupling-on" or "gold-rush.coupling-off"}, position = position}
    end
  end
end

-- A coupling's switch was flipped. tags: {gr = "coupling", a, b}: the unit numbers of the two cars.
function G.coupling_action(player, el)
  local tags, want = el.tags, el.switch_state == "right"
  local train = open_train(player)
  local rows = train and T.consist(train) or {}
  local a, b
  for i = 2, #rows do
    if rows[i - 1].car.unit_number == tags.a and rows[i].car.unit_number == tags.b then a, b = rows[i - 1], rows[i] end
  end
  local why
  if not (a and b) then
    why = "coupling-gone"
  elseif a.car.force ~= player.force then
    why = "not-your-train"
  elseif want == (a.loose or b.loose or false) then
    local ok
    if want then ok, why = T.couple(a.car, b.car) else ok, why = T.uncouple(a.car, b.car) end
    if ok then G.announce_coupling(a.car, b.car, want) end
  end
  if why then complain(player, why) end
  refresh_couplings(player, true)
end

-- Everywhere a train can be sent to trade: every town, and other companies' depots. Nearest first.
local function destinations(player, origin)
  local list = {}
  for _, def in ipairs(C.TOWNS) do
    local town = storage.towns[def.id]
    if town.position then
      local where, km = where_from(origin, town.position)
      list[#list + 1] = {name = def.name, km = km, caption = {"gold-rush.stop-town", def.name, where}}
    end
  end
  for _, d in ipairs(Depot.list()) do
    local name = Depot.station_name(d)
    if name and Depot.owner(d) ~= player.force.index then
      local where, km = where_from(origin, d.entity.position)
      list[#list + 1] = {name = name, km = km, caption = {"gold-rush.stop-depot", name, F.name(Depot.owner(d)), where}}
    end
  end
  table.sort(list, function(a, b)
    if a.km ~= b.km then return a.km < b.km end
    return a.name < b.name
  end)
  return list
end

-- Fill the list in the train panel for the train the player has just opened.
function G.fill_stops(player, train)
  local panel = player.gui.relative.gr_train_water
  if not (panel and panel.stops) then return end
  local items, names = {}, {}
  local head = train.front_stock or train.carriages[1]
  for i, dest in ipairs(destinations(player, head and head.position or player.position)) do
    items[i], names[i] = dest.caption, dest.name
  end
  panel.stops.list.items = items
  panel.stops.list.selected_index = (#items > 0) and 1 or 0
  storage.gui_train[player.index] = names
end

-- Add the place picked in the train panel to the open train's schedule.
function G.add_stop(player)
  local train = open_train(player)
  local panel = player.gui.relative.gr_train_water
  local names = storage.gui_train[player.index]
  local name = panel and panel.stops and names and names[panel.stops.list.selected_index]
  if not (train and name) then complain(player, "pick-a-stop") return end
  local head = train.front_stock or train.carriages[1]
  if not head or head.force ~= player.force then complain(player, "not-your-train") return end
  train.get_schedule().add_record{station = name,
    wait_conditions = {{type = "inactivity", ticks = C.STATION.idle, compare_type = "and"}}}
  player.create_local_flying_text{text = {"gold-rush.stop-added", name}, create_at_cursor = true}
end

-- The trading window --------------------------------------------------------------------------
-- One window serves every market: a town's trading post, or another company's freight depot.

local function in_reach(player, key)
  local position, surface_index = M.position(key)
  local ch = player.character
  if not (position and ch and ch.valid and ch.surface_index == surface_index) then return false end
  local dx, dy = ch.position.x - position.x, ch.position.y - position.y
  return dx * dx + dy * dy <= C.REACH * C.REACH
end

function G.close_post(player)
  drop_edits(player, "order")
  local frame = player.gui.screen.gr_post
  if frame then
    note_where(player, frame)
    frame.destroy()
  end
  storage.gui[player.index] = nil
end

local refresh_lots

function G.refresh_post(player)
  local st = storage.gui[player.index]
  if not st then return end
  if not (st.frame and st.frame.valid) then storage.gui[player.index] = nil return end
  local key = st.market
  if not M.exists(key) then G.close_post(player) return end
  -- A depot's price list can change while the window is open.
  if table.concat(M.goods(key), ",") ~= st.goods then
    G.open_post(player, key, st.tabs.selected_tab_index)
    return
  end
  local fi = player.force.index
  local inv = player.get_main_inventory()
  local cash = money(E.balance(fi))
  show(st, "balance", st.balance, {"gold-rush.your-balance", cash}, cash)
  refresh_order_notes(fi, st.order_notes)
  local def = C.TOWN_BY_ID[key]
  local short = {}
  if def then
    local town = storage.towns[key]
    local treasury = money(town.treasury)
    show(st, "treasury", st.treasury, {"gold-rush.treasury", treasury}, treasury)
    local need = C.GROWTH.minutes[town.level]
    local level = tostring(town.level)
    show(st, "level", st.level, {"gold-rush.town-badge-level", level}, level)
    if need then
      local share = math.min(1, town.progress / need)
      local pct = tostring(math.floor(100 * share))
      if st.said.growth_bar ~= pct then st.growth.value = share end
      show(st, "growth_bar", st.growth_pct, {"gold-rush.town-growth", pct}, pct)
    else
      if st.said.growth_bar ~= "max" then st.growth.value = 1 end
      show(st, "growth_bar", st.growth_pct, {"gold-rush.town-grown"}, "max")
    end
    local people = count(E.population(key))
    show(st, "population", st.population, {"gold-rush.town-population", people}, people)
    local missing = E.shortages(key)
    for _, item in ipairs(missing) do short[item] = true end
    if #missing > 0 then
      local icons_said = table.concat(missing, " ")
      local list = {}
      for i, item in ipairs(missing) do list[i] = "[item=" .. item .. "]" end
      show(st, "short", st.short, {"gold-rush.town-short", table.concat(list, " ")}, icons_said)
    else
      show(st, "short", st.short, need and {"gold-rush.town-stocked"} or {"gold-rush.town-stocked-max"}, need and "ok" or "ok-max")
    end
    local chief, chief_share = E.chief_supplier(key)
    if chief then
      local name, pct = F.name(chief), tostring(math.floor(100 * chief_share + 0.5))
      show(st, "chief", st.chief, {"gold-rush.town-chief", name, pct}, name .. ":" .. pct)
    else
      show(st, "chief", st.chief, {"gold-rush.town-no-chief"}, "")
    end
    local mine = tostring(math.floor(100 * E.supply_share(key, fi) + 0.5))
    local purse = E.next_purse(key)
    if purse then
      show(st, "share", st.share, {"gold-rush.town-your-share", mine, money(purse)}, mine .. ":" .. purse)
    else
      show(st, "share", st.share, {"gold-rush.town-your-share-max", mine}, mine)
    end
  else
    local name = M.station_name(key)
    st.note.caption = name and {"gold-rush.depot-note", name} or {"gold-rush.depot-no-station"}
  end
  if st.lots then refresh_lots(player, st) end
  if st.bank then
    local a = E.account(fi)
    st.bank.owed.caption = {"gold-rush.loan-owed", money(a.loan), money(E.round2(a.loan * C.LOAN.rate))}
    st.bank.limit.caption = {"gold-rush.loan-limit", money(E.loan_limit(fi)), money(E.can_borrow(fi))}
    st.bank.standing.caption = {a.arrears and "gold-rush.loan-arrears" or "gold-rush.loan-good"}
  end
  if st.yard then
    local yard = T.yard(fi, key)
    st.yard.visible = yard ~= nil
    if yard then
      local parts = {}
      for i, it in ipairs(yard) do
        if i > 10 then parts[#parts + 1] = "…" break end
        parts[#parts + 1] = string.format("[item=%s] %d", it.name, it.count)
      end
      st.yard_label.caption = {"gold-rush.yard", table.concat(parts, "   ")}
    end
  end
  for item, row in pairs(st.rows) do
    local stock = M.stock(key, item)
    local ask, bid = M.ask(key, item), M.bid(key, item)
    row.stock.caption = stock and tostring(math.floor(stock)) or "—"
    -- A good the town is short of, and won't grow without, is shown in red.
    local is_short = short[item] == true
    if row.short ~= is_short then
      row.short = is_short
      row.stock.style.font_color = is_short and SHORT or WHITE
    end
    row.ask.caption = price_text(ask)
    row.bid.caption = price_text(bid)
    row.have.caption = tostring(inv and inv.get_item_count(item) or 0)
    if not def then show_prices(player, key, item, ask, bid) end
  end
end

function G.refresh_market(key)
  for index, st in pairs(storage.gui) do
    if st.market == key then
      local player = get_player(index)
      if player then G.refresh_post(player) end
    end
  end
end

local SIZE_KEYS = {"size-small", "size-medium", "size-large"}

-- The parcels the land office has for sale, in a window that is open: who has bid what and how
-- long is left, and what the button beside each will do. Only what has changed is written.
refresh_lots = function(player, st)
  local fi = player.force.index
  local bidding, now = A.bidding(), game.tick
  for id, lot in pairs(st.lots) do
    if lot.status.valid then
      local p, def, au = storage.parcels[id], C.PARCEL_BY_ID[id], A.get(id)
      local status, said, action, action_said, live = nil, nil, nil, nil, true
      if p.owner then
        -- sold while the window was open
        status, said, live = F.name(p.owner), "sold:" .. p.owner, false
      elseif au then
        local left = math.max(0, math.ceil((au.ends - now) / 60))
        local clock = string.format("%d:%02d", math.floor(left / 60), left % 60)
        status, said = {"gold-rush.auction-status", money(au.bid), F.name(au.bidder), clock}, au.bid .. ":" .. au.bidder .. ":" .. clock
        if au.bidder == fi then
          action, action_said, live = {"gold-rush.bid-yours-short"}, "yours", false
        elseif now >= au.ends then
          -- time is up: it is closed within the second (A.settle), and takes no more bids
          lot.price = A.next_bid(id)
          action, action_said, live = {"gold-rush.bid-at", money(lot.price)}, "closed:" .. lot.price, false
        else
          lot.price = A.next_bid(id)
          action, action_said = {"gold-rush.bid-at", money(lot.price)}, "bid:" .. lot.price
        end
      else
        lot.price = def.price
        status, said = {"gold-rush.for-sale"}, "sale"
        if bidding then
          action, action_said = {"gold-rush.bid-at", money(lot.price)}, "open:" .. lot.price
        else
          action, action_said = {"gold-rush.buy-deed"}, "buy"
        end
      end
      if lot.said ~= said then
        lot.said = said
        lot.status.caption = status
      end
      if lot.action_said ~= action_said then
        lot.action_said = action_said
        if action then lot.button.caption = action end
        lot.button.enabled = live
        lot.button.visible = action ~= nil
        -- A bid of more than the least that will do is typed beside the button.
        lot.field.visible = live and (au ~= nil or bidding)
      end
    end
  end
end

-- What a company knows to be under a parcel, in the land office's list: the assay if it has
-- prospected the land, and if not, a button to have the town's surveyor do it.
local function ground_cell(tbl, fi, def)
  if not P.mineral(def.id) then
    tbl.add{type = "label", caption = ""}
    return
  end
  local assay = P.assay(fi, def.id)
  if assay then
    local tip = {"", {"gold-rush.assay-tooltip", count(assay.tiles), count(assay.amount)}}
    for _, o in ipairs(assay.ores) do
      tip[#tip + 1] = "\n"
      tip[#tip + 1] = {"gold-rush.assay-ore", "[item=" .. o.name .. "]", prototypes.item[o.name].localised_name, count(o.amount), count(o.tiles)}
    end
    tbl.add{type = "label", caption = P.assay_line(assay), tooltip = tip}
  elseif P.known(fi, def.id) then
    -- land sold before parcels were prospected: it holds the one ore it was sold for
    tbl.add{type = "label", caption = {"gold-rush.ground-old"}}
  else
    local fee = P.fee(def.id)
    local b = small_button(tbl, {"gold-rush.survey-at", money(fee)}, {gr = "parcel-survey", parcel = def.id, fee = fee}, 110)
    b.tooltip = {"gold-rush.survey-tooltip", tostring(C.PROSPECT.time[def.size] / 3600), tostring(math.floor(100 * P.progress(fi, def.id)))}
  end
end

local function land_office_page(page, player, town_id, st)
  local fi = player.force.index
  st.lots = {}
  st.ground = {}   -- parcel id -> the cell that says what is under it (G.prospect_notice)
  help_text(page, {"gold-rush.land-help", tostring(C.DEED.tax_rate * 100), tostring(C.DEED.tax_period / 3600), tostring(C.DEED.sell_back * 100),
    tostring(C.AUCTION.time / 3600), tostring(C.AUCTION.raise * 100), tostring(C.AUCTION.extend / 3600)})
  help_text(page, {"gold-rush.prospect-help", tostring(C.PROSPECT.time[1] / 3600), tostring(C.PROSPECT.time[3] / 3600),
    tostring(C.PROSPECT.fee * 100), money(C.PROSPECT.min_fee)})

  -- Your own deeds
  local mine = {}
  for _, def in ipairs(C.PARCELS) do
    local p = storage.parcels[def.id]
    if p and not p.open and p.owner == fi then mine[#mine + 1] = def end
  end
  st.ask_fields = {}
  if #mine > 0 then
    heading(page, {"gold-rush.your-deeds"})
    -- In a list of their own that stays a few rows high however many deeds there are, so that
    -- the parcels for sale below are never pushed out of the window. (Every deed is also a row
    -- of the list below.)
    local own_scroll = page.add{type = "scroll-pane"}
    own_scroll.style.maximal_height = 150
    own_scroll.style.vertically_squashable = false
    local own = own_scroll.add{type = "table", column_count = 5}
    own.style.horizontal_spacing = 16
    header(own, {"col-parcel", "col-tax", "col-hand-back", "col-asking", "col-deed"})
    for _, def in ipairs(mine) do
      local p = storage.parcels[def.id]
      own.add{type = "label", caption = def.name}
      own.add{type = "label", caption = "$" .. money(Land.tax(def))}
      small_button(own, "$" .. money(Land.sell_back_price(def, p)), {gr = "parcel-sell", parcel = def.id}, 100)
      st.ask_fields[def.id] = number_field(own, p.asking, {gr = "ask-field"})
      small_button(own, {p.asking and "gold-rush.relist" or "gold-rush.list"}, {gr = "parcel-list", parcel = def.id}, 100)
    end
    page.add{type = "line"}
  end

  -- Every parcel, nearest first
  local origin = storage.towns[town_id].position
  local list = {}
  for _, def in ipairs(C.PARCELS) do
    local p = storage.parcels[def.id]
    if p and not p.open then
      local where, km = where_from(origin, p.centre)
      list[#list + 1] = {def = def, p = p, where = where, km = km}
    end
  end
  table.sort(list, function(x, y)
    if x.km ~= y.km then return x.km < y.km end
    return x.def.id < y.def.id
  end)
  local scroll = page.add{type = "scroll-pane"}
  scroll.style.maximal_height = 420
  scroll.style.minimal_height = 140
  local tbl = scroll.add{type = "table", column_count = 9}
  tbl.style.horizontal_spacing = 16
  header(tbl, {"col-parcel", "col-kind", "col-ground", "col-size", "col-price", "col-tax", "col-where", "col-owner", "col-deed"})
  for _, row in ipairs(list) do
    local def, p = row.def, row.p
    tbl.add{type = "label", caption = def.name}
    tbl.add{type = "label", caption = {"gold-rush.kind-" .. def.kind}}
    -- In a cell of its own, so that it alone is written again when the parcel is prospected.
    local ground = tbl.add{type = "flow", direction = "horizontal"}
    ground.style.vertical_align = "center"
    ground_cell(ground, fi, def)
    if P.mineral(def.id) then st.ground[def.id] = ground end
    local side = tostring(2 * def.half)
    tbl.add{type = "label", caption = {"gold-rush.size-of", {"gold-rush." .. SIZE_KEYS[def.size]}, side}}
    tbl.add{type = "label", caption = "$" .. money(def.price)}
    tbl.add{type = "label", caption = "$" .. money(Land.tax(def))}
    tbl.add{type = "label", caption = row.where}
    if not p.owner then
      -- For sale at the land office: bought outright, or bid for. What these two say is kept
      -- up to date as the bidding goes (refresh_lots).
      local lot = {status = tbl.add{type = "label", caption = ""}}
      local cell = tbl.add{type = "flow", direction = "horizontal"}
      cell.style.vertical_align = "center"
      lot.button = small_button(cell, "", {gr = "parcel-bid", parcel = def.id}, 130)
      lot.field = number_field(cell, nil, {gr = "bid-field"}, 70)
      lot.field.tooltip = {"gold-rush.bid-field-tooltip", tostring(C.AUCTION.raise * 100)}
      lot.field.visible = false
      st.lots[def.id] = lot
    elseif p.owner == fi then
      tbl.add{type = "label", caption = {"gold-rush.yours"}}
      tbl.add{type = "label", caption = p.asking and {"gold-rush.listed-at", money(p.asking)} or ""}
    else
      tbl.add{type = "label", caption = F.name(p.owner)}
      if p.asking then
        small_button(tbl, {"gold-rush.buy-deed-at", money(p.asking)}, {gr = "parcel", parcel = def.id, price = p.asking, owner = p.owner}, 110)
      else
        tbl.add{type = "label", caption = ""}
      end
    end
  end
end

local function bank_page(page, st)
  help_text(page, {"gold-rush.loan-help", tostring(C.LOAN.rate * 100), tostring(C.LOAN.period / 3600), money(C.LOAN.base_limit), tostring(C.LOAN.collateral * 100)})
  st.bank = {}
  st.bank.owed = page.add{type = "label", style = "bold_label", caption = ""}
  st.bank.limit = page.add{type = "label", caption = ""}
  st.bank.standing = page.add{type = "label", caption = ""}
  local row = page.add{type = "flow", direction = "horizontal"}
  row.style.vertical_align = "center"
  row.add{type = "label", caption = {"gold-rush.loan-amount"}}
  st.bank.field = number_field(row, nil, {gr = "loan-field"})
  small_button(row, {"gold-rush.loan-borrow"}, {gr = "borrow"}, 90)
  small_button(row, {"gold-rush.loan-repay"}, {gr = "repay"}, 90)
  small_button(row, {"gold-rush.loan-repay-all"}, {gr = "repay-all"}, 140)
end

-- Open the trading window on a market: a town id, or a depot's key.
function G.open_post(player, key, tab)
  G.close_post(player)
  if not M.exists(key) then return end
  local def = C.TOWN_BY_ID[key]   -- nil for a depot
  local fi = player.force.index
  local frame = player.gui.screen.add{type = "frame", name = "gr_post", direction = "vertical"}
  put_where_left(player, frame)
  if def then
    titlebar(frame, def.name .. " — " .. def.kind_label)
  else
    titlebar(frame, {"gold-rush.depot-title", F.name(M.owner(key))})
  end
  local goods = M.goods(key)
  local st = {market = key, frame = frame, rows = {}, goods = table.concat(goods, ","), said = {}}

  if def then
    -- The town at a glance: its level and how near it is to the next, how many live there, its
    -- money and yours, what it is short of, and who has been keeping it supplied.
    local card = frame.add{type = "frame", direction = "vertical", style = "inside_shallow_frame_with_padding"}
    card.style.horizontally_stretchable = true
    local top = card.add{type = "flow", direction = "horizontal"}
    top.style.vertical_align = "center"
    top.style.horizontal_spacing = 12
    st.level = top.add{type = "label", style = "heading_2_label", caption = "", tooltip = {"gold-rush.town-level-tooltip"}}
    st.level.style.font_color = GOLD
    st.growth = top.add{type = "progressbar", value = 0, tooltip = {"gold-rush.town-level-tooltip"}}
    st.growth.style.width = 180
    st.growth.style.color = GOLD
    st.growth_pct = top.add{type = "label", caption = ""}
    local gap = top.add{type = "empty-widget"}
    gap.style.horizontally_stretchable = true
    st.population = top.add{type = "label", style = "bold_label", caption = "", tooltip = {"gold-rush.town-population-tooltip"}}
    local facts = card.add{type = "table", column_count = 2}
    facts.style.horizontal_spacing = 32
    facts.style.vertical_spacing = 2
    facts.style.top_margin = 4
    st.treasury = facts.add{type = "label", caption = ""}
    st.balance = facts.add{type = "label", caption = ""}
    st.chief = facts.add{type = "label", caption = "", tooltip = {"gold-rush.town-chief-tooltip"}}
    st.share = facts.add{type = "label", caption = "", tooltip = {"gold-rush.town-chief-tooltip"}}
    st.short = wrapped(card, "", 640)
    st.short.style.top_margin = 2
    local hand = storage.station_hand or "left"
    help_text(frame, {"gold-rush.station-note", def.name, money(def.dues), {"gold-rush.hand-" .. hand}, {"gold-rush.round-" .. hand}})
    -- Anything of this company's that was towed here waits in the town's yard.
    st.yard = frame.add{type = "flow", direction = "horizontal"}
    st.yard.style.vertical_align = "center"
    st.yard_label = wrapped(st.yard, "", 560)
    small_button(st.yard, {"gold-rush.yard-collect"}, {gr = "collect", market = key}, 110)
  else
    local info = frame.add{type = "flow", direction = "horizontal"}
    st.balance = info.add{type = "label", style = "bold_label", caption = ""}
    st.note = wrapped(frame, "")
  end

  local tabs = frame.add{type = "tabbed-pane"}
  st.tabs = tabs

  -- Trade tab
  local tab1 = tabs.add{type = "tab", caption = {"gold-rush.tab-trade"}}
  local page1 = tabs.add{type = "flow", direction = "vertical"}
  tabs.add_tab(tab1, page1)
  if def and def.bank then help_text(page1, {"gold-rush.bank-note"}) end
  if #goods == 0 then help_text(page1, {"gold-rush.depot-empty"}) end
  local scroll1 = page1.add{type = "scroll-pane"}
  scroll1.style.maximal_height = 520
  local tbl = scroll1.add{type = "table", column_count = 7}
  tbl.style.horizontal_spacing = 16
  header(tbl, {"col-good", def and "col-stock" or "col-depot-stock", def and "col-ask" or "col-depot-ask",
    def and "col-bid" or "col-depot-bid", "col-have", "col-buy", "col-sell"})
  for _, item in ipairs(goods) do
    local role
    if def then
      local dg = def.goods[item]
      role = {"gold-rush." .. ((not dg) and "good-at-bank" or (dg.rate > 0 and "good-made-here" or "good-used-here"))}
    end
    good_cell(tbl, item, role)
    local row = {}
    row.stock = tbl.add{type = "label", caption = ""}
    row.ask = tbl.add{type = "label", caption = ""}
    row.bid = tbl.add{type = "label", caption = ""}
    row.have = tbl.add{type = "label", caption = ""}
    local buy = tbl.add{type = "flow", direction = "horizontal"}
    for _, n in ipairs{1, 10, 100} do small_button(buy, tostring(n), {gr = "buy", market = key, item = item, n = n}) end
    local sell = tbl.add{type = "flow", direction = "horizontal"}
    for _, n in ipairs{1, 10} do small_button(sell, tostring(n), {gr = "sell", market = key, item = item, n = n}) end
    small_button(sell, {"gold-rush.all"}, {gr = "sell", market = key, item = item, n = 0})
    st.rows[item] = row
  end

  -- Standing orders tab
  local tab2 = tabs.add{type = "tab", caption = {"gold-rush.tab-orders"}}
  local page2 = tabs.add{type = "flow", direction = "vertical"}
  tabs.add_tab(tab2, page2)
  help_text(page2, {def and "gold-rush.orders-help" or "gold-rush.depot-orders-help"})
  local scroll2 = page2.add{type = "scroll-pane"}
  scroll2.style.maximal_height = 480
  st.order_notes = orders_table(scroll2, fi, key, goods)

  -- The bank and the land office, in towns that have them
  if def and def.bank then
    local tab3 = tabs.add{type = "tab", caption = {"gold-rush.tab-bank"}}
    local page3 = tabs.add{type = "flow", direction = "vertical"}
    tabs.add_tab(tab3, page3)
    bank_page(page3, st)
    local tab4 = tabs.add{type = "tab", caption = {"gold-rush.tab-land"}}
    local page4 = tabs.add{type = "flow", direction = "vertical"}
    tabs.add_tab(tab4, page4)
    land_office_page(page4, player, key, st)
  end
  tabs.selected_tab_index = math.min(tab or 1, #tabs.tabs)

  storage.gui[player.index] = st
  G.refresh_post(player)
  player.opened = frame
end

-- The price list beside an open depot -------------------------------------------------------------

function G.close_depot_panel(player)
  drop_edits(player, "price")
  local panel = player.gui.relative.gr_depot
  if panel then panel.destroy() end
  storage.gui_depot[player.index] = nil
end

local function refresh_depot_panel(player)
  local st = storage.gui_depot[player.index]
  if not st then return end
  local d = Depot.get(st.depot)
  if not (d and st.panel.valid and player.opened == d.entity) then G.close_depot_panel(player) return end
  local name = Depot.station_name(d)
  st.station.caption = name and {"gold-rush.depot-station", name} or {"gold-rush.depot-no-station"}
  st.takings.caption = {"gold-rush.depot-takings", money(d.sold), money(d.bought)}
  for item, label in pairs(st.stock) do label.caption = tostring(Depot.stock(d, item)) end
  -- What a sliding price stands at right now: sells at / buys at.
  for item, label in pairs(st.now or {}) do
    local p = d.prices[item]
    if p and p.slide and p.want and (p.sell or p.buy) then
      local ask, bid = Depot.ask(d, item), Depot.bid(d, item)
      label.caption = (ask and "$" .. money(ask) or "–") .. " / " .. (bid and "$" .. money(bid) or "–")
    else
      label.caption = ""
    end
  end
end

-- The owner has opened their depot: show its price list beside the warehouse window.
function G.open_depot_panel(player, d)
  G.close_depot_panel(player)
  local id = d.entity.unit_number
  local panel = player.gui.relative.add{type = "frame", name = "gr_depot", direction = "vertical", caption = {"gold-rush.price-list"},
    anchor = {gui = defines.relative_gui_type.container_gui, position = defines.relative_gui_position.right, name = C.DEPOT.name}}
  local inner = panel.add{type = "frame", direction = "vertical", style = "inside_shallow_frame_with_padding"}
  help_text(inner, {"gold-rush.price-help", tostring(C.DEPOT.reach)}, 600)
  help_text(inner, {"gold-rush.price-slide-help", tostring(C.PRICE_CEILING), tostring(C.PRICE_FLOOR)}, 600)
  local station = wrapped(inner, "", 600)
  station.style.font = "default-bold"
  local takings = inner.add{type = "label", caption = ""}
  local scroll = inner.add{type = "scroll-pane"}
  scroll.style.maximal_height = 400
  local tbl = scroll.add{type = "table", column_count = 7}
  tbl.style.horizontal_spacing = 12
  header(tbl, {"col-good", "col-in-stock", "col-sell-at", "col-buy-at", "col-up-to", "col-slide", "col-now"})
  local stock, now = {}, {}
  for _, item in ipairs(C.STORE_ITEMS) do
    local p = d.prices[item] or {}
    good_cell(tbl, item)
    stock[item] = tbl.add{type = "label", caption = ""}
    number_field(tbl, p.sell, {gr = "price", depot = id, item = item, field = "sell"}, 70)
    number_field(tbl, p.buy, {gr = "price", depot = id, item = item, field = "buy"}, 70)
    number_field(tbl, p.want, {gr = "price", depot = id, item = item, field = "want"}, 70)
    tbl.add{type = "checkbox", state = p.slide == true, tags = {gr = "price", depot = id, item = item, field = "slide"},
      tooltip = {"gold-rush.price-slide-tip"}}
    now[item] = tbl.add{type = "label", caption = ""}
  end
  storage.gui_depot[player.index] = {depot = id, panel = panel, station = station, takings = takings, stock = stock, now = now}
  refresh_depot_panel(player)
end

-- The fee beside an open water tower ---------------------------------------------------------------

function G.close_tower_panel(player)
  local panel = player.gui.relative.gr_tower
  if panel then panel.destroy() end
  storage.gui_tower[player.index] = nil
end

local function refresh_tower_panel(player)
  local st = storage.gui_tower[player.index]
  if not st then return end
  local t = storage.towers[st.tower]
  local tower = t and t.entity
  if not (tower and tower.valid and st.panel.valid and player.opened == tower) then G.close_tower_panel(player) return end
  local fee, pending, from = S.tower_fee(tower)
  local cap = settings.global["gr-water-fee-cap"].value
  st.fee.caption = {"gold-rush.tower-fee", money(fee), money(cap)}
  if pending then
    st.pending.caption = {"gold-rush.tower-pending", money(pending), tostring(math.max(0, math.ceil((from - game.tick) / 3600)))}
  else
    st.pending.caption = ""
  end
  local a = E.account(player.force.index)
  st.takings.caption = {"gold-rush.tower-takings", money(a.water_earned), money(a.water_paid)}
end

-- The owner has opened one of their water towers: the fee it charges, beside the tank's window.
-- (Factorio 2.1 has no window of its own for a storage tank: it took
-- defines.relative_gui_type.storage_tank_gui away and shows a tank in the pipe's window.)
function G.open_tower_panel(player, tower)
  G.close_tower_panel(player)
  if not S.tower(tower) then return end
  local panel = player.gui.relative.add{type = "frame", name = "gr_tower", direction = "vertical", caption = {"gold-rush.tower-title"},
    anchor = {gui = defines.relative_gui_type.pipe_gui, position = defines.relative_gui_position.right, name = "gr-water-tower"}}
  panel.style.width = 300
  local inner = panel.add{type = "frame", direction = "vertical", style = "inside_shallow_frame_with_padding"}
  help_text(inner, {"gold-rush.tower-help", tostring(C.WATER.notice / 3600)}, 260)
  local fee = inner.add{type = "label", style = "bold_label", caption = ""}
  fee.style.single_line = false
  fee.style.maximal_width = 260
  local pending = inner.add{type = "label", caption = ""}
  local set = inner.add{type = "flow", direction = "horizontal"}
  set.style.vertical_align = "center"
  set.add{type = "label", caption = {"gold-rush.tower-new"}}
  local field = number_field(set, nil, {gr = "tower-fee-field"}, 70)
  small_button(set, {"gold-rush.toll-set"}, {gr = "set-tower-fee", tower = tower.unit_number}, 60)
  local takings = wrapped(inner, "", 260)
  storage.gui_tower[player.index] = {tower = tower.unit_number, panel = panel, fee = fee, pending = pending, field = field,
    takings = takings}
  refresh_tower_panel(player)
end

function G.tower_fee_action(player, tags)
  local st = storage.gui_tower[player.index]
  local t = storage.towers[tags.tower]
  if not (st and st.field.valid and t and t.entity.valid) then complain(player, "tower-gone") return end
  local fee = typed(st.field.text)
  if not fee then return end
  local ok, why = S.set_tower_fee(t.entity, player.force.index, fee)
  if not ok then complain(player, why) return end
  st.field.text = ""
  refresh_tower_panel(player)
end

-- Water paid for at other companies' towers (S.service): a word above the engine for the
-- company whose engine it is.
function G.announce_water(paid)
  for _, p in ipairs(paid) do
    local e = p.engine
    if e.valid then
      for _, player in ipairs(players_of(e.force)) do
        if player.connected and player.surface_index == e.surface_index then
          player.create_local_flying_text{text = {"gold-rush.water-paid", money(p.cost), F.name(p.owner), money(p.fee)}, position = e.position}
        end
      end
      G.update_balance(e.force)
      local owner = game.forces[p.owner]
      if owner then G.update_balance(owner) end
    end
  end
end

-- The ending ----------------------------------------------------------------------------------------

-- "3 h 25 min", for a number of ticks.
local function duration(ticks)
  local minutes = math.floor(ticks / 3600)
  return {"gold-rush.duration", tostring(math.floor(minutes / 60)), tostring(minutes % 60)}
end

-- What the game is played for, in a line for the leaderboard.
local function goal_text()
  local goal = Goal.current()
  if not goal then return {"gold-rush.goal-none"} end
  local won = Goal.won()
  if won then return {"gold-rush.goal-won-by", won.name, duration(won.tick)} end
  if goal.kind == "fortune" then return {"gold-rush.goal-fortune", money(goal.target)} end
  if goal.kind == "books-close" then
    return {"gold-rush.goal-books-close", duration(math.max(0, Goal.closing_tick(goal) - game.tick))}
  end
  local function names(list)
    local out = {}
    for i, id in ipairs(list) do out[i] = C.TOWN_BY_ID[id].name end
    return table.concat(out, ", ")
  end
  return {"gold-rush.goal-last-spike", names(C.GOAL.pacific), names(C.GOAL.atlantic)}
end
G.goal_text = goal_text

-- Why the winner won, in a sentence.
local function won_text(won)
  local kind = won.goal.kind
  if kind == "fortune" then return {"gold-rush.goal-won-fortune", won.name, money(won.goal.target)} end
  if kind == "books-close" then return {"gold-rush.goal-won-books-close", won.name, duration(won.tick)} end
  return {"gold-rush.goal-won-last-spike", won.name, C.TOWN_BY_ID[won.from].name, C.TOWN_BY_ID[won.to].name}
end

-- The final standings, in a window of their own.
function G.show_standings(player, won)
  local old = player.gui.screen.gr_goal
  if old then old.destroy() end
  local frame = player.gui.screen.add{type = "frame", name = "gr_goal", direction = "vertical"}
  frame.auto_center = true
  titlebar(frame, {"gold-rush.goal-title"}, "close-goal")
  local inner = frame.add{type = "frame", direction = "vertical", style = "inside_shallow_frame_with_padding"}
  local head = wrapped(inner, won_text(won), 640)
  head.style.font = "default-large-bold"
  wrapped(inner, {"gold-rush.goal-goes-on"}, 640)
  local scroll = inner.add{type = "scroll-pane"}
  scroll.style.maximal_height = 400
  local tbl = scroll.add{type = "table", column_count = 6}
  tbl.style.horizontal_spacing = 20
  header(tbl, {"col-rank", "col-company", "col-worth", "col-cash", "col-land", "col-property"})
  for _, s in ipairs(won.standings) do
    local style = (s.force_index == player.force.index) and "bold_label" or nil
    tbl.add{type = "label", caption = tostring(s.rank), style = style}
    tbl.add{type = "label", caption = s.name, style = style}
    tbl.add{type = "label", caption = "$" .. money(s.total), style = style}
    tbl.add{type = "label", caption = "$" .. money(s.cash), style = style}
    tbl.add{type = "label", caption = "$" .. money(s.land), style = style}
    tbl.add{type = "label", caption = "$" .. money(s.property), style = style}
  end
end

-- A company has met the goal: everyone is told, in the chat and in a window, and play goes on.
function G.announce_winner(won)
  game.print(won_text(won), {color = {r = 1, g = 0.85, b = 0.3}})
  for i, s in ipairs(won.standings) do
    if i > C.GOAL.standings then
      game.print({"gold-rush.goal-standing-more", tostring(#won.standings - C.GOAL.standings)})
      break
    end
    game.print({"gold-rush.goal-standing", tostring(s.rank), s.name, money(s.total)})
  end
  game.print({"gold-rush.goal-goes-on"})
  game.play_sound{path = "utility/game_won"}
  for _, player in pairs(game.connected_players) do G.show_standings(player, won) end
  for _, player in pairs(G.stand_ins) do G.show_standings(player, won) end
end

-- The ledger --------------------------------------------------------------------------------------

function G.close_ledger(player)
  local frame = player.gui.screen.gr_ledger
  local st = storage.gui_ledger[player.index]
  if frame then
    note_where(player, frame)
    if st and st.tabs and st.tabs.valid then
      storage.gui_ledger_tab = storage.gui_ledger_tab or {}
      storage.gui_ledger_tab[player.index] = st.tabs.selected_tab_index
    end
    frame.destroy()
  end
  storage.gui_ledger[player.index] = nil
end

-- A new version of the mod is loading a saved game. Windows left open in the save were built
-- by the old version, and what was kept about them may lack what this version reads: shut
-- them all and start afresh.
function G.reset_windows()
  local everyone = {}
  for _, player in pairs(game.players) do everyone[#everyone + 1] = player end
  for _, player in pairs(G.stand_ins or {}) do everyone[#everyone + 1] = player end
  for _, player in ipairs(everyone) do
    for _, name in pairs({"gr_post", "gr_ledger"}) do
      local frame = player.gui.screen[name]
      if frame then frame.destroy() end
    end
    for _, name in pairs({"gr_depot", "gr_tower"}) do
      local panel = player.gui.relative[name]
      if panel then panel.destroy() end
    end
    local goal = player.gui.screen.gr_goal
    if goal then goal.destroy() end
  end
  storage.gui, storage.gui_ledger, storage.gui_depot, storage.gui_train = {}, {}, {}, {}
  storage.gui_edits, storage.gui_seen, storage.gui_tower = {}, {}, {}
end

-- The ledger is looked at again every second, by every player who has it open, and a table
-- is slow to take down and put up. So each page that is a table keeps a note of what it last
-- showed (as refresh_stores does), and is only rebuilt when that has changed.
local function same_as_shown(st, page, parts)
  local sig = table.concat(parts, "|")
  if st[page] == sig then return true end
  st[page] = sig
  return false
end

-- A table of labels that is put up once and after that put right cell by cell. Most of what
-- these pages show changes a figure at a time: how far away each place is changes with every
-- step the player takes, and taking down and putting up a couple of hundred labels for that,
-- every second, for every player with the page open, is the slowest thing a window can do.
-- rows: {key, cells = {{caption, what the caption says as a string}, ...}} in the order shown.
-- The table is only rebuilt when the rows themselves or their order change (`ident` stands for
-- whatever else the whole table depends on). Returns true if it was rebuilt.
local function grid(st, name, tbl, heads, ident, rows)
  local keys = {ident}
  for i, r in ipairs(rows) do keys[i + 1] = r.key end
  local sig = table.concat(keys, "|")
  local shown = st[name]
  if not (shown and shown.sig == sig) then
    tbl.clear()
    header(tbl, heads)
    shown = {sig = sig, labels = {}, said = {}}
    for i, r in ipairs(rows) do
      local labels, said = {}, {}
      for j, cell in ipairs(r.cells) do
        labels[j] = tbl.add{type = "label", caption = cell[1]}
        said[j] = cell[2]
      end
      shown.labels[i], shown.said[i] = labels, said
    end
    st[name] = shown
    return true
  end
  for i, r in ipairs(rows) do
    local labels, said = shown.labels[i], shown.said[i]
    for j, cell in ipairs(r.cells) do
      if said[j] ~= cell[2] then
        labels[j].caption = cell[1]
        said[j] = cell[2]
      end
    end
  end
  return false
end

-- The card at the top of the leaderboard: the player's own company in figures. Each figure is
-- only written when it has changed.
local function refresh_company(player, st, ranking)
  local fi = player.force.index
  local c = st.company
  local rank, worth = nil, nil
  for i, entry in ipairs(ranking) do
    if entry.force_index == fi then rank, worth = i, entry.worth end
  end
  local name = F.name(fi)
  if rank then
    local said = name .. ":" .. rank .. ":" .. #ranking
    show(st, "company_title", c.title, {"gold-rush.company-title", name, tostring(rank), tostring(#ranking)}, said)
  else
    show(st, "company_title", c.title, {"gold-rush.company-title-new", name}, name)
  end
  local a = E.account(fi)
  local function put(key, value)
    local text = "$" .. money(value or 0)
    show(st, "company_" .. key, c[key], text, text)
  end
  put("worth", worth and worth.total)
  put("cash", E.balance(fi))
  put("land", worth and worth.land)
  put("property", worth and worth.property)
  put("loan", a.loan)
  put("owed", E.total_debt(fi))
  put("supplied", a.supplied)
  put("purses", a.bonus_earned)
  -- What it holds, and the towns it leads in supplying.
  local deeds, stores, led = 0, 0, {}
  for _, def in ipairs(C.PARCELS) do
    local p = storage.parcels[def.id]
    if p and not p.open and p.owner == fi then deeds = deeds + 1 end
  end
  for _, d in ipairs(Depot.list()) do
    if Depot.owner(d) == fi then stores = stores + 1 end
  end
  for _, def in ipairs(C.TOWNS) do
    if E.chief_supplier(def.id) == fi then led[#led + 1] = def.name end
  end
  local holds = deeds .. ":" .. stores
  show(st, "company_holds", c.holds, {"gold-rush.company-holds", tostring(deeds), tostring(stores)}, holds)
  local towns = table.concat(led, ", ")
  if #led > 0 then
    show(st, "company_led", c.led, {"gold-rush.company-leads", tostring(#led), towns}, towns)
  else
    show(st, "company_led", c.led, {"gold-rush.company-leads-none"}, "")
  end
end

local function refresh_board(player, st)
  local fi = player.force.index
  if st.goal and st.goal.valid then
    local goal = goal_text()
    show(st, "goal", st.goal, goal, serpent.line(goal))
  end
  local ranking = F.ranking()
  refresh_company(player, st, ranking)
  local sig = {fi}
  for _, entry in ipairs(ranking) do
    local a, w = E.account(entry.force_index), entry.worth
    for _, v in ipairs({entry.force_index, entry.name, w.total, w.cash, w.land, w.property, a.supplied, a.bonus_earned}) do
      sig[#sig + 1] = v
    end
  end
  if same_as_shown(st, "board_sig", sig) then return end
  local board = st.board
  board.clear()
  header(board, {"col-rank", "col-company", "col-worth", "col-cash", "col-land", "col-property", "col-supplied", "col-purses"})
  for rank, entry in ipairs(ranking) do
    local style = (entry.force_index == fi) and "bold_label" or nil
    local a = E.account(entry.force_index)
    board.add{type = "label", caption = tostring(rank), style = style}
    board.add{type = "label", caption = entry.name, style = style}
    board.add{type = "label", caption = "$" .. money(entry.worth.total), style = style}
    board.add{type = "label", caption = "$" .. money(entry.worth.cash), style = style}
    board.add{type = "label", caption = "$" .. money(entry.worth.land), style = style}
    board.add{type = "label", caption = "$" .. money(entry.worth.property), style = style}
    board.add{type = "label", caption = "$" .. money(a.supplied), style = style}
    board.add{type = "label", caption = "$" .. money(a.bonus_earned), style = style}
  end
end

local function refresh_railroad(player, st)
  local fi = player.force.index
  local a = E.account(fi)
  st.rate.caption = {"gold-rush.toll-rate", money(E.toll_rate(fi)), money(C.TOLL.cap)}
  if a.toll_pending then
    local minutes = math.max(0, math.ceil((a.toll_pending.tick - game.tick) / 3600))
    st.pending.caption = {"gold-rush.toll-pending", money(a.toll_pending.rate), tostring(minutes)}
  else
    st.pending.caption = ""
  end
  st.earned.caption = {"gold-rush.tolls-earned", money(a.tolls_earned)}
  st.paid.caption = {"gold-rush.tolls-paid", money(a.tolls_paid)}
  if st.water then st.water.caption = {"gold-rush.tower-takings", money(a.water_earned), money(a.water_paid)} end
  st.debt.caption = {"gold-rush.debts", money(E.total_debt(fi))}
  st.loan.caption = {"gold-rush.ledger-loan", money(a.loan), money(a.interest_paid), money(a.tax_paid)}
  st.dues.caption = {"gold-rush.ledger-dues", money(a.dues_paid)}
  -- Trains standing where they can be towed: on this company's track, on a town's, and this
  -- company's own trains on someone else's.
  local list = T.standing_for(fi)
  st.standing_none.visible = #list == 0
  -- Rebuilt only when what it shows has changed, like the other tables: a Tow button that is
  -- taken down and put up again every second can lose a click in a multiplayer game.
  local sig, places = {fi}, {}
  for i, s in ipairs(list) do
    local front = s.train.carriages[1]
    local where, km = where_from(player.position, front.position)
    local place
    if s.town then
      place = {"gold-rush.standing-town", C.TOWN_BY_ID[s.town].name}
    elseif s.owner == fi then
      place = {"gold-rush.standing-yours"}
    else
      place = {"gold-rush.standing-theirs", F.name(s.owner)}
    end
    places[i] = {caption = {"", place, ", ", where}, said = km .. where[3]}
    for _, v in ipairs({s.id, s.town or "", s.owner or "", s.payer, math.floor(s.stood / 3600),
      s.wait and math.ceil(s.wait / 3600) or "-", s.wait == 0 and "tow" or ""}) do
      sig[#sig + 1] = v
    end
  end
  if same_as_shown(st, "standing_sig", sig) and st.standing_where then
    -- Only how far away each train is can have changed: as the player walks, it does.
    for i, place in ipairs(places) do
      local shown = st.standing_where[i]
      if shown and shown.label.valid and shown.said ~= place.said then
        shown.label.caption = place.caption
        shown.said = place.said
      end
    end
    return
  end
  st.standing.clear()
  st.standing_where = {}
  if #list > 0 then header(st.standing, {"col-train", "col-standing-where", "col-stood", "col-tow"}) end
  for i, s in ipairs(list) do
    st.standing.add{type = "label", caption = s.mine and {"gold-rush.your-train"} or F.name(s.payer)}
    st.standing_where[i] = {label = st.standing.add{type = "label", caption = places[i].caption}, said = places[i].said}
    st.standing.add{type = "label", caption = {"gold-rush.minutes", tostring(math.floor(s.stood / 3600))}}
    if s.wait == 0 then
      small_button(st.standing, {"gold-rush.tow"}, {gr = "tow", train = s.id}, 110)
    elseif s.wait then
      st.standing.add{type = "label", caption = {"gold-rush.tow-in", tostring(math.ceil(s.wait / 3600))}}
    else
      st.standing.add{type = "label", caption = ""}
    end
  end
end

local function depot_label(d)
  return {"gold-rush.depot-of", F.name(Depot.owner(d)), Depot.station_name(d) or {"gold-rush.no-station"}}
end

-- Where the chosen good is traded, nearest first.
local function refresh_markets(player, st)
  local item = st.good
  local origin = player.position
  local rows = {}
  for _, def in ipairs(C.TOWNS) do
    local town = storage.towns[def.id]
    if town.position and E.trades(def.id, item) then
      local where, km = where_from(origin, town.position)
      local dg = def.goods[item]
      local role = (not dg) and "role-bank" or (dg.rate > 0 and "role-makes" or "role-uses")
      rows[#rows + 1] = {km = km, name = def.name, where = where, role = {"gold-rush." .. role}, key = def.id,
        stock = M.stock(def.id, item), ask = M.ask(def.id, item), bid = M.bid(def.id, item)}
    end
  end
  for _, d in ipairs(Depot.list()) do
    if Depot.ask(d, item) or Depot.bid(d, item) then
      local where, km = where_from(origin, d.entity.position)
      rows[#rows + 1] = {km = km, name = depot_label(d), where = where, role = {"gold-rush.role-depot"},
        key = d.entity.unit_number .. ":" .. Depot.owner(d) .. ":" .. (Depot.station_name(d) or ""),
        stock = Depot.stock(d, item), ask = Depot.ask(d, item), bid = Depot.bid(d, item)}
    end
  end
  table.sort(rows, function(a, b) return a.km < b.km end)
  if st.markets_none.visible ~= (#rows == 0) then st.markets_none.visible = #rows == 0 end
  for _, r in ipairs(rows) do
    local stock, ask, bid = r.stock and tostring(math.floor(r.stock)) or "—", price_text(r.ask), price_text(r.bid)
    r.cells = {{r.name, r.key}, {r.role, r.role[1]}, {r.where, r.where[2] .. r.where[3]}, {stock, stock}, {ask, ask}, {bid, bid}}
  end
  if grid(st, "markets_grid", st.market_table, {"col-place", "col-role", "col-where", "col-stock", "col-ask", "col-bid"}, item, rows) then
    for name, button in pairs(st.chooser) do button.toggled = (name == item) end
    st.good_label.caption = {"gold-rush.market-good", prototypes.item[item].localised_name, money(C.GOODS[item] or C.GOLD_PEG)}
  end
end

local function icons(items)
  local out = {}
  for i, item in ipairs(items) do out[i] = "[item=" .. item .. "]" end
  return table.concat(out, " ")
end

-- Every town: how big it is, what it is short of, and who is supplying it.
local function refresh_towns(player, st)
  local grown, levels, people = 0, 0, 0
  local origin = player.position
  local rows = {}
  for _, def in ipairs(C.TOWNS) do
    local town = storage.towns[def.id]
    levels = levels + town.level
    people = people + E.population(def.id)
    if town.level > 1 then grown = grown + 1 end
    if town.position then
      local where, km = where_from(origin, town.position)
      local need = C.GROWTH.minutes[town.level]
      local chief, share = E.chief_supplier(def.id)
      rows[#rows + 1] = {def = def, town = town, where = where, km = km, people = count(E.population(def.id)),
        growing = need and (tostring(math.floor(100 * town.progress / need)) .. "%") or "—",
        short = icons(E.shortages(def.id)), treasury = "$" .. money(town.treasury),
        chief = chief, share = chief and tostring(math.floor(100 * share + 0.5)) or ""}
    end
  end
  table.sort(rows, function(a, b) return a.km < b.km end)
  for _, r in ipairs(rows) do
    local def, level = r.def, tostring(r.town.level)
    local chief = r.chief and F.name(r.chief) or ""
    r.key = def.id
    r.cells = {{def.name, def.name}, {def.kind_label, def.kind_label}, {level, level}, {r.people, r.people}, {r.growing, r.growing},
      {r.short, r.short},
      {r.treasury, r.treasury}, {r.chief and {"gold-rush.chief", chief, r.share} or "", chief .. ":" .. r.share},
      {r.where, r.where[2] .. r.where[3]}}
  end
  grid(st, "towns_grid", st.towns_table,
    {"col-town", "col-town-kind", "col-level", "col-population", "col-growing", "col-short", "col-treasury", "col-chief", "col-where"},
    "towns", rows)
  if not same_as_shown(st, "nation_sig", {grown, levels, people}) then
    st.nation.caption = {"gold-rush.nation", tostring(#C.TOWNS), tostring(grown), tostring(levels - #C.TOWNS), count(people)}
  end
end

-- Every company's freight depots and what they deal in.
local function refresh_stores(player, st)
  local fi = player.force.index
  local rows, sig = {}, {}
  for _, d in ipairs(Depot.list()) do
    local sells, buys = {}, {}
    for _, item in ipairs(Depot.goods(d)) do
      local ask, bid = Depot.ask(d, item), Depot.bid(d, item)
      if ask then sells[#sells + 1] = "[item=" .. item .. "] $" .. money(ask) .. " (" .. Depot.stock(d, item) .. ")" end
      if bid then buys[#buys + 1] = "[item=" .. item .. "] $" .. money(bid) .. " (" .. Depot.wanted(d, item) .. ")" end
    end
    local where, km = where_from(player.position, d.entity.position)
    local row = {id = d.entity.unit_number, owner = Depot.owner(d), station = Depot.station_name(d), where = where, km = km,
      sells = table.concat(sells, "   "), buys = table.concat(buys, "   ")}
    rows[#rows + 1] = row
    sig[#sig + 1] = table.concat({row.id, row.owner, row.station or "", row.sells, row.buys}, "|")
  end
  table.sort(rows, function(a, b)
    if a.km ~= b.km then return a.km < b.km end
    return a.id < b.id
  end)
  -- The table holds buttons, so it is only rebuilt when something in it has changed, or the
  -- order of its rows. How far away each store is changes as the player walks: that is put
  -- right where it stands.
  for i, r in ipairs(rows) do sig[#sig + 1] = r.id end
  sig = table.concat(sig, "\n")
  if sig == st.stores_sig and st.stores_where then
    for i, r in ipairs(rows) do
      local shown, said = st.stores_where[i], r.km .. r.where[3]
      if shown and shown.label.valid and shown.said ~= said then
        shown.label.caption = r.where
        shown.said = said
      end
    end
    return
  end
  st.stores_sig = sig
  st.stores_where = {}
  local tbl = st.stores_table
  tbl.clear()
  if #rows == 0 then
    st.stores_none.visible = true
    return
  end
  st.stores_none.visible = false
  header(tbl, {"col-company", "col-station", "col-where", "col-sells", "col-buys", "col-deed"})
  for i, r in ipairs(rows) do
    tbl.add{type = "label", caption = F.name(r.owner)}
    tbl.add{type = "label", caption = r.station or {"gold-rush.no-station"}}
    st.stores_where[i] = {label = tbl.add{type = "label", caption = r.where}, said = r.km .. r.where[3]}
    local sells = tbl.add{type = "label", caption = r.sells}
    sells.style.single_line = false
    sells.style.maximal_width = 260
    local buys = tbl.add{type = "label", caption = r.buys}
    buys.style.single_line = false
    buys.style.maximal_width = 260
    if r.owner == fi then
      tbl.add{type = "label", caption = {"gold-rush.yours"}}
    else
      small_button(tbl, {"gold-rush.store-open"}, {gr = "store", depot = r.id}, 90)
    end
  end
end

-- Standing orders in the ledger: the company's orders for everywhere, and the orders for any one
-- town or store, to be seen and set without going there.

-- The places a company's trains can trade, nearest first: every town, and other companies'
-- depots that have a station.
local function order_places(player)
  local fi = player.force.index
  local list = {}
  for _, def in ipairs(C.TOWNS) do
    local town = storage.towns[def.id]
    if town.position then
      local where, km = where_from(player.position, town.position)
      list[#list + 1] = {key = def.id, name = def.name, km = km, caption = {"gold-rush.stop-town", def.name, where}}
    end
  end
  for _, d in ipairs(Depot.list()) do
    local name = Depot.station_name(d)
    if name and Depot.owner(d) ~= fi then
      local where, km = where_from(player.position, d.entity.position)
      list[#list + 1] = {key = M.depot_key(d), name = name, km = km, caption = {"gold-rush.stop-depot", name, F.name(Depot.owner(d)), where}}
    end
  end
  table.sort(list, function(a, b)
    if a.km ~= b.km then return a.km < b.km end
    return a.name < b.name
  end)
  return list
end

-- A place's line in the list, saying how many goods have an order of their own there.
local function place_caption(fi, place)
  local n = 0
  for _, o in pairs(E.account(fi).orders[place.key] or {}) do
    if o.sell or o.buy or o.skip then n = n + 1 end
  end
  return n > 0 and {"gold-rush.place-orders", place.caption, tostring(n)} or place.caption
end

-- Show the orders for the place picked in the list.
local function fill_place_orders(player, st)
  local fi = player.force.index
  local box = st.place_box
  box.clear()
  st.order_notes = nil
  local place = st.places[st.place_list.selected_index]
  if not place then return end
  if not M.exists(place.key) then
    wrapped(box, {"gold-rush.gone"})
    return
  end
  local goods = M.goods(place.key)
  if #goods == 0 then wrapped(box, {"gold-rush.depot-empty"}) return end
  st.order_notes = orders_table(box, fi, place.key, goods)
  refresh_order_notes(fi, st.order_notes)
end

-- Nothing is rebuilt here, or what was being typed would be lost: only what the orders for
-- everywhere say beside each good, and the count on the place's line in the list.
local function refresh_orders(player, st)
  local fi = player.force.index
  refresh_order_notes(fi, st.order_notes)
  local index = st.place_list.selected_index
  local place = st.places[index]
  if place then st.place_list.set_item(index, place_caption(fi, place)) end
end

local function orders_page(page, player, st)
  local fi = player.force.index
  help_text(page, {"gold-rush.orders-everywhere-help"})
  heading(page, {"gold-rush.orders-everywhere"})
  local scroll = page.add{type = "scroll-pane"}
  scroll.style.maximal_height = 210
  orders_table(scroll, fi, E.EVERYWHERE, C.STORE_ITEMS)
  local head = page.add{type = "flow", direction = "horizontal"}
  head.style.vertical_align = "center"
  head.style.top_margin = 8
  head.add{type = "label", style = "bold_label", caption = {"gold-rush.orders-one-place"}}
  st.places = order_places(player)
  local items = {}
  for i, place in ipairs(st.places) do items[i] = place_caption(fi, place) end
  st.place_list = head.add{type = "drop-down", items = items, selected_index = (#items > 0) and 1 or 0, tags = {gr = "orders-place"}}
  help_text(page, {"gold-rush.orders-one-place-help"})
  st.place_box = page.add{type = "scroll-pane"}
  st.place_box.style.maximal_height = 210
  fill_place_orders(player, st)
end

local LEDGER_TABS = {refresh_board, refresh_railroad, refresh_markets, refresh_towns, refresh_stores, refresh_orders}

function G.refresh_ledger(player)
  local st = storage.gui_ledger[player.index]
  if not st then return end
  if not (st.frame and st.frame.valid) then storage.gui_ledger[player.index] = nil return end
  local refresh = LEDGER_TABS[st.tabs.selected_tab_index or 1]
  if refresh then refresh(player, st) end
end

function G.open_ledger(player, tab)
  G.close_ledger(player)
  local frame = player.gui.screen.add{type = "frame", name = "gr_ledger", direction = "vertical"}
  put_where_left(player, frame)
  titlebar(frame, {"gold-rush.ledger"})
  local tabs = frame.add{type = "tabbed-pane", tags = {gr = "ledger-tabs"}}
  local st = {frame = frame, tabs = tabs, good = "coal", said = {}}
  local function page(caption)
    local t = tabs.add{type = "tab", caption = {caption}}
    local p = tabs.add{type = "flow", direction = "vertical"}
    tabs.add_tab(t, p)
    return p
  end

  -- Leaderboard
  local page1 = page("gold-rush.tab-board")
  -- Your own company first, in figures.
  local card = page1.add{type = "frame", direction = "vertical", style = "inside_shallow_frame_with_padding"}
  card.style.horizontally_stretchable = true
  st.company = {}
  st.company.title = card.add{type = "label", style = "heading_2_label", caption = ""}
  st.company.title.style.font_color = GOLD
  local figures = card.add{type = "table", column_count = 4}
  figures.style.horizontal_spacing = 36
  figures.style.vertical_spacing = 6
  figures.style.top_margin = 4
  for _, key in ipairs({"worth", "cash", "land", "property", "loan", "owed", "supplied", "purses"}) do
    st.company[key] = figure(figures, {"gold-rush.company-" .. key}, {"gold-rush.company-" .. key .. "-tooltip"})
  end
  st.company.holds = card.add{type = "label", caption = ""}
  st.company.holds.style.top_margin = 4
  st.company.led = wrapped(card, "", 700)
  heading(page1, {"gold-rush.board-title"})
  help_text(page1, {"gold-rush.board-help"})
  st.goal = wrapped(page1, "")
  st.goal.style.font = "default-bold"
  st.board = page1.add{type = "table", column_count = 8}
  st.board.style.horizontal_spacing = 20

  -- Railroad
  local page2 = page("gold-rush.tab-railroad")
  heading(page2, {"gold-rush.railroad-tolls"})
  help_text(page2, {"gold-rush.toll-help", tostring(C.TOLL.notice / 3600)})
  st.rate = page2.add{type = "label", style = "bold_label", caption = ""}
  st.pending = page2.add{type = "label", caption = ""}
  local set = page2.add{type = "flow", direction = "horizontal"}
  set.style.vertical_align = "center"
  set.add{type = "label", caption = {"gold-rush.toll-new"}}
  st.field = number_field(set, nil, {gr = "toll-field"})
  small_button(set, {"gold-rush.toll-set"}, {gr = "set-toll"}, 80)
  st.earned = page2.add{type = "label", caption = ""}
  st.paid = page2.add{type = "label", caption = ""}
  heading(page2, {"gold-rush.railroad-water"})
  st.water = page2.add{type = "label", caption = ""}
  heading(page2, {"gold-rush.railroad-debts"})
  st.debt = page2.add{type = "label", caption = ""}
  st.loan = page2.add{type = "label", caption = ""}
  st.dues = page2.add{type = "label", caption = ""}
  page2.add{type = "line"}
  heading(page2, {"gold-rush.standing-title"})
  help_text(page2, {"gold-rush.standing-help", tostring(C.DEMURRAGE.tow / 3600)})
  st.standing_none = page2.add{type = "label", caption = {"gold-rush.standing-none"}}
  st.standing = page2.add{type = "table", column_count = 4}
  st.standing.style.horizontal_spacing = 20

  -- Markets: pick a good, see every place that trades it
  local page3 = page("gold-rush.tab-markets")
  help_text(page3, {"gold-rush.markets-help"})
  local chooser = page3.add{type = "table", column_count = 15}
  st.chooser = {}
  for _, item in ipairs(C.STORE_ITEMS) do
    if item ~= "gr-gold-ore" then
      st.chooser[item] = chooser.add{type = "sprite-button", sprite = "item/" .. item, style = "slot_button",
        tooltip = prototypes.item[item].localised_name, tags = {gr = "market-good", item = item}}
    end
  end
  st.good_label = page3.add{type = "label", style = "bold_label", caption = ""}
  st.good_label.style.top_margin = 6
  st.markets_none = page3.add{type = "label", caption = {"gold-rush.markets-none"}}
  st.markets_none.visible = false
  local scroll3 = page3.add{type = "scroll-pane"}
  scroll3.style.maximal_height = 420
  st.market_table = scroll3.add{type = "table", column_count = 6}
  st.market_table.style.horizontal_spacing = 20

  -- Towns
  local page4 = page("gold-rush.tab-towns")
  help_text(page4, {"gold-rush.towns-help", tostring(C.GROWTH.supplied * 100)})
  st.nation = page4.add{type = "label", style = "bold_label", caption = ""}
  local scroll4 = page4.add{type = "scroll-pane"}
  scroll4.style.maximal_height = 460
  st.towns_table = scroll4.add{type = "table", column_count = 9}
  st.towns_table.style.horizontal_spacing = 16

  -- Stores
  local page5 = page("gold-rush.tab-stores")
  help_text(page5, {"gold-rush.stores-help", tostring(C.DEPOT.reach)})
  st.stores_none = page5.add{type = "label", caption = {"gold-rush.no-stores"}}
  local scroll5 = page5.add{type = "scroll-pane"}
  scroll5.style.maximal_height = 460
  st.stores_table = scroll5.add{type = "table", column_count = 6}
  st.stores_table.style.horizontal_spacing = 16

  -- Standing orders
  orders_page(page("gold-rush.tab-orders"), player, st)

  -- How to play: the rules in one place. Nothing here changes, so it needs no refresh. (The one
  -- thing that can, the side trains keep to at stations, puts the windows up afresh: /gr-ports.)
  local page6 = page("gold-rush.tab-guide")
  local scroll6 = page6.add{type = "scroll-pane"}
  scroll6.style.maximal_height = 520
  local function topic(key, ...)
    scroll6.add{type = "label", style = "bold_label", caption = {"gold-rush.guide-" .. key .. "-title"}}
    local text = wrapped(scroll6, {"gold-rush.guide-" .. key, ...}, 700)
    text.style.bottom_margin = 8
  end
  topic("start", money(C.START.cash), C.TOWN_BY_ID[C.START.town].name, money(C.LOAN.base_limit))
  topic("gold", tostring(C.GOLD_PEG))
  topic("ground", tostring(C.PROSPECT.time[1] / 3600), tostring(C.PROSPECT.time[3] / 3600), tostring(C.PROSPECT.fee * 100),
    money(C.PROSPECT.min_fee), tostring(C.MINING.speed * 60))
  topic("towns")
  topic("trains", tostring(C.WATER.tower_radius), tostring(C.WATER.barrel))
  topic("cars", tostring(math.floor(C.COUPLE.speed * 216 + 0.5)))
  topic("stations", {"gold-rush.hand-" .. (storage.station_hand or "left")})
  topic("land", tostring(C.DEED.tax_rate * 100), tostring(C.DEED.tax_period / 3600), money(C.DEMURRAGE.rate), tostring(C.DEMURRAGE.grace / 60), tostring(C.DEMURRAGE.grace_lost / 3600), tostring(C.DEMURRAGE.tow / 3600))
  topic("industry")
  topic("stores", tostring(C.DEPOT.reach))
  topic("growth")
  topic("money", tostring(C.LOAN.base_limit), tostring(C.LOAN.collateral * 100), tostring(C.LOAN.rate * 100), tostring(C.LOAN.period / 3600))
  topic("goal")

  -- The tab asked for, or else the one the player last looked at.
  tab = tab or (storage.gui_ledger_tab and storage.gui_ledger_tab[player.index]) or 1
  tabs.selected_tab_index = math.max(1, math.min(tab, #tabs.tabs))
  storage.gui_ledger[player.index] = st
  G.refresh_ledger(player)
  player.opened = frame
end

function G.refresh_player(player)
  refresh_hud(player)
  if storage.gui[player.index] then G.refresh_post(player) end
  if storage.gui_ledger[player.index] then G.refresh_ledger(player) end
  if storage.gui_depot[player.index] then refresh_depot_panel(player) end
  if storage.gui_tower and storage.gui_tower[player.index] then refresh_tower_panel(player) end
end

function G.refresh_all()
  for _, player in pairs(game.connected_players) do G.refresh_player(player) end
  for _, player in pairs(G.stand_ins) do G.refresh_player(player) end
end

-- The same for the players whose turn it is: one of `turns` ticks in every second (control.lua).
function G.refresh_turn(turn, turns)
  for _, player in pairs(game.connected_players) do
    if player.index % turns == turn then G.refresh_player(player) end
  end
  for _, player in pairs(G.stand_ins) do
    if player.index % turns == turn then G.refresh_player(player) end
  end
end

-- Actions -----------------------------------------------------------------------------------

-- Trade by hand. tags: {gr = "buy"|"sell", market, item, n}; n = 0 sells everything carried.
function G.hand_trade(player, tags)
  local key, item = tags.market, tags.item
  if not in_reach(player, key) then complain(player, M.is_depot(key) and "too-far-depot" or "too-far") return end
  local inv = player.get_main_inventory()
  if not inv then complain(player, "too-far") return end
  local fi = player.force.index
  -- At a store the trade is only made at a price the player has had in front of them: not one
  -- that has got worse since the window last showed it, nor one that got worse a moment ago.
  local seen
  if M.is_depot(key) then
    local buying = tags.gr == "buy"
    local now
    if buying then now = M.ask(key, item) else now = M.bid(key, item) end
    seen = seen_prices(player, key)[item]
    if now then
      local shown, since
      if seen and buying then shown, since = seen.ask, seen.ask_tick elseif seen then shown, since = seen.bid, seen.bid_tick end
      local worse = not shown or (buying and now > shown + 0.005) or (not buying and now < shown - 0.005)
      -- A batch is priced one at a time as the price slides: it waits, as a worse price does,
      -- when the way the price slides is not the way it slid when the window showed it.
      if tags.n ~= 1 and seen and (seen.slide ~= slide_of(key, item)
        or (seen.slide_tick and game.tick - seen.slide_tick < C.DEPOT.settle)) then worse = true end
      if worse or (since and game.tick - since < C.DEPOT.settle) then
        G.refresh_market(key)
        complain(player, "price-changed")
        return
      end
    end
  end
  if tags.gr == "buy" then
    local n = math.min(tags.n, inv.get_insertable_count{name = item, quality = "normal"})
    if n <= 0 then complain(player, "no-room") return end
    local bought, _, why = M.buy(fi, key, item, n)
    if bought > 0 then inv.insert{name = item, count = bought, quality = "normal"} elseif why then complain(player, why) end
  else
    -- Towns and stores deal in normal quality only: count what can be taken.
    local have = inv.get_item_count{name = item, quality = "normal"}
    local n = (tags.n == 0) and have or math.min(tags.n, have)
    if n <= 0 then complain(player, "none-to-sell") return end
    local sold, _, why = M.sell(fi, key, item, n)
    if sold > 0 then
      inv.remove{name = item, count = sold, quality = "normal"}
      S.forget(fi, item, sold)
    elseif why then
      complain(player, why)
    end
  end
  G.update_balance(player.force)
  local owner = M.owner(key)
  if owner and game.forces[owner] then G.update_balance(game.forces[owner]) end
  -- What the player's own trade did to a sliding price is no surprise to them.
  if seen then seen.ask, seen.bid = M.ask(key, item), M.bid(key, item) end
  G.refresh_market(key)
end

-- Deeds: buy, hand back to the land office, or offer to the other companies.
function G.parcel_action(player, tags)
  local st = storage.gui[player.index]
  if not (st and in_reach(player, st.market)) then complain(player, "too-far") return end
  local fi = player.force.index
  local seller = storage.parcels[tags.parcel] and storage.parcels[tags.parcel].owner
  local ok, why
  if tags.gr == "parcel" then
    ok, why = Land.buy_parcel(fi, tags.parcel, tags.price, tags.owner)
    if ok and seller and game.forces[seller] then
      game.forces[seller].print({"gold-rush.deed-sold", C.PARCEL_BY_ID[tags.parcel].name, F.name(fi)})
      G.update_balance(game.forces[seller])
    end
    if ok then G.deed_notice(player.force, tags.parcel) end
  elseif tags.gr == "parcel-sell" then
    ok, why = Land.sell_parcel(fi, tags.parcel)
  else
    local field = st.ask_fields and st.ask_fields[tags.parcel]
    local text = field and field.valid and field.text or ""
    if text ~= "" and not typed(text) then
      ok, why = false, "bad-amount"   -- not a sensible price: the listing stays as it was
    else
      ok, why = Land.list_parcel(fi, tags.parcel, typed(text))
    end
  end
  if not ok then
    complain(player, why)
    if why == "price-changed" then G.open_post(player, st.market, st.tabs.selected_tab_index) end
    return
  end
  G.update_balance(player.force)
  G.open_post(player, st.market, st.tabs.selected_tab_index)
end

-- What a company is told about mineral land it has just been given the deed to: that its ore
-- is found, if the company had prospected it, and that it must be prospected before anything
-- can be dug there, if not.
function G.deed_notice(force, parcel_id)
  if not P.mineral(parcel_id) then return end
  local p, def = storage.parcels[parcel_id], C.PARCEL_BY_ID[parcel_id]
  if P.unfound(parcel_id) then
    force.print({"gold-rush.deed-unprospected", def.name, tostring(C.PROSPECT.time[def.size] / 3600), money(P.fee(parcel_id))})
  elseif not p.old_ore then
    force.print({"gold-rush.deed-ore-found", def.name})
  end
end

-- What a company is told as it prospects: when it sets about a parcel, and what it finds.
-- Its land office windows show what was found: only the parcel's own cell is written again, so
-- a bid being typed, or an order being changed on another tab, is left alone. Ore put in the
-- ground is known to every company, so then everybody's window is brought up to date.
function G.prospect_notice(force, parcel_id, result, found)
  local def = C.PARCEL_BY_ID[parcel_id]
  if result == "started" then
    force.print({"gold-rush.prospect-started", def.name, tostring(C.PROSPECT.time[def.size] / 3600)})
    return
  end
  local assay = P.assay(force.index, parcel_id)
  if assay then force.print({"gold-rush.prospect-done", def.name, P.assay_line(assay), count(assay.amount)}) end
  if found then
    force.print({"gold-rush.deed-ore-found", def.name})
  elseif P.unfound(parcel_id) and storage.parcels[parcel_id].owner ~= force.index then
    -- Prospected, and nothing in the ground: say why, or it looks as if something went wrong.
    force.print({"gold-rush.prospect-no-deed", def.name})
  end
  local forces = found and game.forces or {force}
  for _, f in pairs(forces) do
    for _, player in ipairs(players_of(f)) do
      local st = storage.gui[player.index]
      local cell = st and st.ground and st.ground[parcel_id]
      if cell and cell.valid then
        cell.clear()
        ground_cell(cell, f.index, def)
      end
    end
  end
end

-- Pay the town to prospect a parcel (scripts/prospect.lua).
function G.survey_action(player, tags)
  local st = storage.gui[player.index]
  if not (st and st.lots and in_reach(player, st.market)) then complain(player, "too-far") return end
  local ok, found = P.buy(player.force.index, tags.parcel, st.market, tags.fee)
  if not ok then
    complain(player, found)
    if found ~= "no-money" then G.open_post(player, st.market, st.tabs.selected_tab_index) end
    return
  end
  G.update_balance(player.force)
  G.prospect_notice(player.force, tags.parcel, "done", found)
end

-- Land the land office has for sale: buy it outright, or bid for it (scripts/auction.lua). A
-- bid is the least that will do, unless more is typed in the box beside the button.
function G.bid_action(player, tags)
  local st = storage.gui[player.index]
  if not (st and st.lots and in_reach(player, st.market)) then complain(player, "too-far") return end
  local fi = player.force.index
  local lot = st.lots[tags.parcel]
  local field = lot and lot.field
  local text = field and field.valid and field.visible and field.text or ""
  local amount
  if text ~= "" then
    amount = typed(text)
    if not amount then complain(player, "bad-amount") return end
  end
  local result, au, beaten = A.bid(fi, tags.parcel, amount, lot and lot.price)
  if not result then
    complain(player, au)
    refresh_lots(player, st)
    return
  end
  if field and field.valid then field.text = "" end
  G.update_balance(player.force)
  local name = C.PARCEL_BY_ID[tags.parcel].name
  if result == "bought" then
    G.open_post(player, st.market, st.tabs.selected_tab_index)
    G.deed_notice(player.force, tags.parcel)
    return
  end
  local left = tostring(math.ceil((au.ends - game.tick) / 3600))
  if result == "opened" then
    game.print({"gold-rush.auction-opened", F.name(fi), name, money(au.bid), left, money(A.next_bid(tags.parcel))})
  else
    game.print({"gold-rush.auction-raised", F.name(fi), name, money(au.bid), left})
    local loser = game.forces[beaten]
    if loser then
      loser.print({"gold-rush.auction-outbid", name, money(A.next_bid(tags.parcel))})
    end
    -- The money given back pays first what the beaten bidder owes (scripts/auction.lua), so
    -- other companies' balances may have moved as well as its own.
    for index in pairs(storage.companies or {}) do
      local company = game.forces[index]
      if company then G.update_balance(company) end
    end
  end
  refresh_lots(player, st)
end

function G.loan_action(player, tags)
  local st = storage.gui[player.index]
  if not (st and st.bank and in_reach(player, st.market)) then complain(player, "too-far") return end
  local fi = player.force.index
  if tags.gr == "repay-all" then
    if E.repay(fi, E.account(fi).loan) == 0 then complain(player, "nothing-to-repay") end
  else
    local amount = typed(st.bank.field.text)
    if not amount or amount <= 0 then complain(player, "bad-amount") return end
    if tags.gr == "borrow" then
      local ok, why = E.borrow(fi, amount)
      if not ok then complain(player, why) return end
    elseif E.repay(fi, amount) == 0 then
      complain(player, "nothing-to-repay")
    end
    st.bank.field.text = ""
  end
  G.update_balance(player.force)
  G.refresh_post(player)
end

-- Collect what was towed to this town's yard.
function G.collect_yard(player, tags)
  if not in_reach(player, tags.market) then complain(player, "too-far") return end
  local inv = player.get_main_inventory()
  if not inv then complain(player, "too-far") return end
  if T.collect(player.force.index, tags.market, inv) == 0 then complain(player, "no-room") end
  G.refresh_post(player)
end

-- Tow a train that has stood too long on this company's track, or on a town's.
function G.tow_action(player, tags)
  local fi = player.force.index
  local ok, r = T.tow(tags.train, fi)
  if not ok then
    complain(player, r)
  else
    local town = C.TOWN_BY_ID[r.town].name
    local payer = game.forces[r.payer]
    if payer then payer.print({"gold-rush.towed", F.name(fi), town}) end
    if r.payer ~= fi then player.force.print({"gold-rush.towed-by-you", F.name(r.payer), town}) end
  end
  G.refresh_ledger(player)
end

function G.toll_action(player)
  local st = storage.gui_ledger[player.index]
  if not (st and st.field and st.field.valid) then return end
  local rate = typed(st.field.text)
  if not rate then return end
  E.set_toll_rate(player.force.index, rate)
  st.field.text = ""
  G.refresh_ledger(player)
end

-- Events ------------------------------------------------------------------------------------

function G.on_gui_opened(e)
  if e.gui_type ~= defines.gui_type.entity then return end
  local entity = e.entity
  if not (entity and entity.valid) then return end
  local player = get_player(e.player_index)
  if not player then return end
  if entity.name == "gr-trading-post" then
    local town_id = storage.post_town[entity.unit_number]
    if town_id then G.open_post(player, town_id) end
  elseif entity.name == C.DEPOT.name then
    if entity.force == player.force then G.open_depot_panel(player, Depot.register(entity)) end
  elseif entity.name == "gr-water-tower" then
    if entity.force == player.force then G.open_tower_panel(player, entity) end
  elseif entity.train then
    if entity.type == "locomotive" then G.fill_stops(player, entity.train) end
    refresh_couplings(player)
  end
end

function G.on_gui_closed(e)
  local player = get_player(e.player_index)
  if not player then return end
  G.apply_edits(true, player.index)   -- closing a window settles what was typed into it
  if e.element and e.element.valid and e.element.name == "gr_post" and storage.gui_seen then
    storage.gui_seen[player.index] = nil   -- a window opened again is a fresh look at the prices
  end
  if e.entity and e.entity.valid and e.entity.name == C.DEPOT.name then G.close_depot_panel(player) end
  if e.entity and e.entity.valid and e.entity.name == "gr-water-tower" then G.close_tower_panel(player) end
  -- A train's window is where it is put in a train group or taken out of one, and the game
  -- reports neither. What the mod keeps of the train is brought up to date as the window shuts.
  if e.entity and e.entity.valid and e.entity.train then T.remember(e.entity.train) end
  local el = e.element
  if not (el and el.valid) then return end
  if el.name == "gr_post" then G.close_post(player) elseif el.name == "gr_ledger" then G.close_ledger(player)
  elseif el.name == "gr_goal" then el.destroy() end
end

-- The "open" key pressed on something. Another company's depot can't be opened as a warehouse,
-- so it opens as a market instead.
function G.on_open_key(e)
  local player = get_player(e.player_index)
  if not player then return end
  local entity = player.selected
  if entity and entity.valid and entity.name == C.DEPOT.name and entity.force ~= player.force then
    G.open_post(player, M.depot_key(Depot.register(entity)))
  end
end

function G.on_gui_click(e)
  local el = e.element
  if not (el and el.valid) then return end
  local tags = el.tags
  local action = tags.gr
  if not action then return end
  local player = get_player(e.player_index)
  if not player then return end
  G.apply_edits(true, player.index)   -- a click anywhere means the typing is done
  if action == "close" then
    G.close_post(player)
    G.close_ledger(player)
    if storage.gui_seen then storage.gui_seen[player.index] = nil end
  elseif action == "buy" or action == "sell" then
    G.hand_trade(player, tags)
  elseif action == "parcel-bid" then
    G.bid_action(player, tags)
  elseif action == "parcel-survey" then
    G.survey_action(player, tags)
  elseif action == "parcel" or action == "parcel-sell" or action == "parcel-list" then
    G.parcel_action(player, tags)
  elseif action == "borrow" or action == "repay" or action == "repay-all" then
    G.loan_action(player, tags)
  elseif action == "ledger" then
    if storage.gui_ledger[player.index] then G.close_ledger(player) else G.open_ledger(player) end
  elseif action == "set-toll" then
    G.toll_action(player)
  elseif action == "set-tower-fee" then
    G.tower_fee_action(player, tags)
  elseif action == "close-goal" then
    local frame = player.gui.screen.gr_goal
    if frame then frame.destroy() end
  elseif action == "add-stop" then
    G.add_stop(player)
  elseif action == "collect" then
    G.collect_yard(player, tags)
  elseif action == "tow" then
    G.tow_action(player, tags)
  elseif action == "market-good" then
    local st = storage.gui_ledger[player.index]
    if st then
      st.good = tags.item
      G.refresh_ledger(player)
    end
  elseif action == "store" then
    local d = Depot.get(tags.depot)
    if d then G.open_post(player, M.depot_key(d)) else complain(player, "gone") end
  end
end

function G.on_gui_switch_state_changed(e)
  local el = e.element
  if not (el and el.valid and el.tags.gr == "coupling") then return end
  local player = get_player(e.player_index)
  if player then G.coupling_action(player, el) end
end

-- Another place picked in the ledger's list of standing orders.
function G.on_gui_selection_state_changed(e)
  local el = e.element
  if not (el and el.valid and el.tags.gr == "orders-place") then return end
  local player = get_player(e.player_index)
  if not player then return end
  G.apply_edits(true, player.index)   -- what was typed for the last place is settled first
  local st = storage.gui_ledger[player.index]
  if st and st.place_box and st.place_box.valid then fill_place_orders(player, st) end
end

function G.on_gui_selected_tab_changed(e)
  local el = e.element
  if not (el and el.valid and el.tags.gr == "ledger-tabs") then return end
  local player = get_player(e.player_index)
  if player then G.refresh_ledger(player) end
end

-- Typed numbers. A price or a limit isn't acted on while it is still being typed: "150" would
-- otherwise be in force as $1 and then $15 on the way, and a train standing at the platform
-- trades every third of a second. What is typed is kept until the player has stopped typing for
-- a moment, presses Enter, clicks something, or closes the window.
local function apply_edit(player, edit)
  local tags, v = edit.tags, nil
  local d = tags.gr == "price" and Depot.get(tags.depot) or nil
  if edit.text ~= "" then
    v = typed(edit.text)
    if v == nil then
      -- Not a sensible number. What was there before stands, and the field goes back to it:
      -- only an empty field clears a price or a limit.
      local was
      if tags.gr == "order" then
        was = E.order(player.force.index, tags.market, tags.item)[tags.field]
        if tags.field == "buy_qty" and was == 0 then was = nil end
      elseif d and d.prices[tags.item] then
        was = d.prices[tags.item][tags.field]
      end
      if edit.el and edit.el.valid then edit.el.text = was and tostring(was) or "" end
      return
    end
  end
  if tags.gr == "order" then
    local o = E.order(player.force.index, tags.market, tags.item)
    if tags.field == "buy_qty" then o.buy_qty = v and math.floor(v) or 0 else o[tags.field] = v end
  elseif d and Depot.owner(d) == player.force.index and Depot.set_price(d, tags.item, tags.field, v) then
    return M.depot_key(d)
  end
end

-- now: don't wait for the typing to stop. only: just this player index.
function G.apply_edits(now, only)
  for index, edits in pairs(storage.gui_edits or {}) do
    if not only or index == only then
      local player = get_player(index)
      local changed = {}
      for key, edit in pairs(edits) do
        if now or game.tick - edit.tick >= C.EDIT_DELAY then
          edits[key] = nil
          local market = player and apply_edit(player, edit)
          if market then changed[market] = true end
        end
      end
      if not next(edits) then storage.gui_edits[index] = nil end
      if player and next(changed) then
        refresh_depot_panel(player)
        for market in pairs(changed) do G.refresh_market(market) end
      end
    end
  end
end

local function field_changed(e)
  local el = e.element
  if not (el and el.valid) then return end
  local tags = el.tags
  local player = get_player(e.player_index)
  if not player then return end
  if el.type == "textfield" then
    if tags.gr == "order" or tags.gr == "price" then
      storage.gui_edits = storage.gui_edits or {}
      local edits = storage.gui_edits[player.index] or {}
      storage.gui_edits[player.index] = edits
      local key = tags.gr .. ":" .. tostring(tags.market or tags.depot) .. ":" .. tags.item .. ":" .. tags.field
      edits[key] = {tags = tags, text = el.text, tick = game.tick, el = el}
    end
  elseif tags.gr == "order" then
    G.apply_edits(true, player.index)
    E.order(player.force.index, tags.market, tags.item)[tags.field] = el.state
  elseif tags.gr == "price" then
    G.apply_edits(true, player.index)
    local d = Depot.get(tags.depot)
    if d and Depot.owner(d) == player.force.index then
      Depot.set_price(d, tags.item, tags.field, el.state)
      refresh_depot_panel(player)
      G.refresh_market(M.depot_key(d))
    end
  end
end
G.on_gui_checked_state_changed = field_changed
G.on_gui_text_changed = field_changed

function G.on_gui_confirmed(e)
  if e.element and e.element.valid and e.element.type == "textfield" then G.apply_edits(true, e.player_index) end
end

return G
