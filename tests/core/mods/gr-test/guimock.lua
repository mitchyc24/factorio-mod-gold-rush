-- A stand-in for a player and their GUI, so the mod's windows can be exercised without a real
-- player. It is loaded into GoldRush's own Lua state (only when this test mod is enabled), so
-- the real window code runs against the real game state.
--
-- The stand-in accepts only what the Factorio API description says a GUI element accepts: element
-- types, add() parameters, attributes (and which element types have them), methods and style
-- attributes. Anything else raises an error, as the game would. Sprite paths are checked with the
-- game itself. Style names and locale keys are collected for the test runner to check against the
-- game's style list and the mod's locale file.
local Spec = require("__gr-test__/guispec")
local M = {}

local used = {styles = {}, locale = {}, flying = {}}
M.used = used

local STYLE_CLASSES = {
  label = {LabelStyle = true, LuaLabelStyle = true},
  progressbar = {LuaProgressBarStyle = true},
  table = {LuaTableStyle = true},
  flow = {LuaFlowStyle = true, LuaHorizontalFlowStyle = true, LuaVerticalFlowStyle = true},
  frame = {LuaFrameStyle = true},
  button = {LuaButtonStyle = true},
  ["sprite-button"] = {LuaButtonStyle = true},
  ["choose-elem-button"] = {LuaButtonStyle = true},
  textfield = {LuaTextBoxStyle = true},
  ["text-box"] = {LuaTextBoxStyle = true},
  ["scroll-pane"] = {ScrollPaneStyle = true},
  tab = {TabStyle = true, LuaTabStyle = true},
  ["tabbed-pane"] = {LuaTabbedPaneStyle = true},
  sprite = {ImageStyle = true},
}

local function note_locale(v)
  if type(v) ~= "table" then return end
  -- remember the fewest parameters each key was ever given
  if type(v[1]) == "string" and v[1] ~= "" then used.locale[v[1]] = math.min(used.locale[v[1]] or 99, #v - 1) end
  for i = 2, #v do note_locale(v[i]) end
end

local function fail(msg) error("GUI: " .. msg, 3) end

-- Styles ---------------------------------------------------------------------------------------

local style_mt = {}
function style_mt.__index(t, k)
  local a = Spec.style[k]
  if not a then fail("no style attribute '" .. tostring(k) .. "'") end
  return rawget(t, "_").values[k]
end
function style_mt.__newindex(t, k, v)
  local s = rawget(t, "_")
  local a = Spec.style[k]
  if not a then fail("no style attribute '" .. tostring(k) .. "'") end
  if not a.write then fail("style attribute '" .. k .. "' can't be written") end
  if next(a.only) then
    local ok = false
    for class in pairs(STYLE_CLASSES[s.type] or {}) do ok = ok or a.only[class] end
    if not ok then fail("style attribute '" .. k .. "' doesn't apply to a " .. s.type) end
  end
  s.values[k] = v
end
local function new_style(el_type) return setmetatable({_ = {type = el_type, values = {}}}, style_mt) end

-- Elements -------------------------------------------------------------------------------------

local element_mt = {}
local new_element

local function check_attr(s, k, writing)
  local a = Spec.attributes[k]
  if not a then return nil end
  if next(a.only) and not a.only[s.type] then fail("a " .. s.type .. " has no '" .. k .. "'") end
  if writing and not a.write then fail("'" .. k .. "' can't be written") end
  return a
end

local function set_prop(s, k, v)
  if k == "style" then
    if type(v) ~= "string" then fail("style must be set to a style name") end
    used.styles[v] = true
    return
  end
  if k == "caption" or k == "tooltip" or k == "badge_text" or k == "left_label_caption" or k == "right_label_caption" then note_locale(v) end
  if (k == "sprite" or k == "hovered_sprite" or k == "clicked_sprite") and v and not helpers.is_valid_sprite_path(v) then
    fail("no such sprite '" .. tostring(v) .. "'")
  end
  s.props[k] = v
end

local function destroy(el)
  local s = rawget(el, "_")
  for _, c in ipairs(s.children) do destroy(c) end
  s.children = {}
  s.valid = false
end

local methods = {}
function methods.add(el, params)
  local s = rawget(el, "_")
  if type(params) ~= "table" or not Spec.types[params.type] then fail("add: unknown element type '" .. tostring(params and params.type) .. "'") end
  local by_type = Spec.add_by_type[params.type] or {}
  for k in pairs(params) do
    if not (Spec.add_common[k] or by_type[k]) then fail("add: a " .. params.type .. " takes no '" .. tostring(k) .. "'") end
  end
  if params.type == "table" and not params.column_count then fail("add: a table needs column_count") end
  if params.type == "choose-elem-button" and not params.elem_type then fail("add: a choose-elem-button needs elem_type") end
  if params.name then
    -- A child is reached as parent.<name>, which only works if nothing else answers to that name.
    if Spec.methods[params.name] or Spec.attributes[params.name] or params.name == "help" or params.name == "valid"
      or params.name == "object_name" then
      fail("add: a child named '" .. params.name .. "' would be hidden by the element's own '" .. params.name .. "'")
    end
    for _, c in ipairs(s.children) do
      if rawget(c, "_").props.name == params.name then fail("add: there is already a child named '" .. params.name .. "'") end
    end
  end
  if params.anchor and s.root ~= "relative" then fail("add: only elements of gui.relative take an anchor") end
  -- A window the game no longer has reads as nil from defines.relative_gui_type, and the game
  -- raises an error for an anchor with no gui (Factorio 2.1 took storage_tank_gui away).
  if params.anchor and (type(params.anchor) ~= "table" or params.anchor.gui == nil or params.anchor.position == nil) then
    fail("add: an anchor needs a gui and a position that the game has (defines.relative_gui_type, defines.relative_gui_position)")
  end
  local child = new_element(params.type, el)
  local cs = rawget(child, "_")
  for k, v in pairs(params) do
    if k ~= "type" and k ~= "index" then set_prop(cs, k, v) end
  end
  if params.index then table.insert(s.children, params.index, child) else s.children[#s.children + 1] = child end
  return child
end
function methods.clear(el)
  local s = rawget(el, "_")
  for _, c in ipairs(s.children) do destroy(c) end
  s.children = {}
end
function methods.destroy(el)
  local s = rawget(el, "_")
  local parent = s.parent
  if parent then
    local ps = rawget(parent, "_")
    for i, c in ipairs(ps.children) do
      if c == el then table.remove(ps.children, i) break end
    end
  end
  destroy(el)
end
function methods.add_tab(el, tab, content)
  local s = rawget(el, "_")
  if s.type ~= "tabbed-pane" then fail("add_tab on a " .. s.type) end
  local ts, cs = rawget(tab, "_"), rawget(content, "_")
  if ts.type ~= "tab" then fail("add_tab: first argument must be a tab") end
  if ts.parent ~= el or cs.parent ~= el then fail("add_tab: the tab and its content must be children of the tabbed-pane") end
  s.tabs[#s.tabs + 1] = {tab = tab, content = content}
end
function methods.set_item(el, index, item)
  local s = rawget(el, "_")
  if s.type ~= "drop-down" and s.type ~= "list-box" then fail("set_item on a " .. s.type) end
  local items = s.props.items or {}
  if index < 1 or index > #items then fail("set_item: index " .. tostring(index) .. " is out of range") end
  note_locale(item)
  items[index] = item
end
function methods.focus() end
function methods.bring_to_front() end
function methods.force_auto_center() end
function methods.select_all() end
function methods.scroll_to_top() end
function methods.scroll_to_bottom() end

function element_mt.__index(el, k)
  local s = rawget(el, "_")
  if k == "valid" then return s.valid end
  if k == "object_name" then return "LuaGuiElement" end
  if not s.valid then fail("element is no longer valid (reading '" .. tostring(k) .. "')") end
  if methods[k] then
    return function(...) return methods[k](el, ...) end
  end
  if Spec.methods[k] then fail("the stand-in GUI has no method '" .. k .. "'") end
  if k == "type" then return s.type end
  if k == "parent" then return s.parent end
  if k == "children" then
    local out = {}
    for i, c in ipairs(s.children) do out[i] = c end
    return out
  end
  if k == "style" then return s.style end
  if k == "tags" then return s.props.tags or {} end
  if k == "tabs" and s.type == "tabbed-pane" then return s.tabs end
  if check_attr(s, k, false) then return s.props[k] end
  for _, c in ipairs(s.children) do
    if rawget(c, "_").props.name == k then return c end
  end
  return nil
end

function element_mt.__newindex(el, k, v)
  local s = rawget(el, "_")
  if not s.valid then fail("element is no longer valid (writing '" .. tostring(k) .. "')") end
  if not check_attr(s, k, true) then fail("a GUI element has no attribute '" .. tostring(k) .. "'") end
  if k == "selected_tab_index" and v ~= nil and (v < 1 or v > #s.tabs) then fail("selected_tab_index " .. tostring(v) .. " is out of range") end
  set_prop(s, k, v)
end

new_element = function(el_type, parent, root)
  local ps = parent and rawget(parent, "_")
  return setmetatable({_ = {type = el_type, parent = parent, root = root or (ps and ps.root), children = {}, props = {},
    tabs = {}, valid = true, style = new_style(el_type)}}, element_mt)
end

-- The player -------------------------------------------------------------------------------------

function M.new_player(index, force, position)
  local p = {index = index, name = "Tester", force = force, admin = true, connected = true, valid = true, surface_index = 1,
    position = position, character = {valid = true, position = position, surface_index = 1}}
  p.gui = {}
  for _, name in ipairs({"top", "left", "center", "goal", "screen", "relative"}) do p.gui[name] = new_element("flow", nil, name) end
  p.inventory = game.create_inventory(80)
  function p.get_main_inventory() return p.inventory end
  function p.create_local_flying_text(t)
    note_locale(t.text)
    used.flying[#used.flying + 1] = type(t.text) == "table" and t.text[1] or tostring(t.text)
  end
  function p.print(msg) note_locale(msg) end
  function p.add_custom_alert() end
  return p
end

-- Everything in a window that can be acted on.
local function actionable(el, out)
  for _, c in ipairs(el.children) do
    if c.tags.gr then out[#out + 1] = c end
    actionable(c, out)
  end
  return out
end
M.actionable = actionable

local ORDER = {textfield = 1, checkbox = 2}
function M.fire(G, el, player_index)
  local t = el.type
  if t == "textfield" then
    el.text = "7"
    G.on_gui_text_changed({element = el, player_index = player_index})
  elseif t == "checkbox" then
    el.state = not el.state
    G.on_gui_checked_state_changed({element = el, player_index = player_index})
  elseif t == "drop-down" then
    local n = #(el.items or {})
    if n > 0 then el.selected_index = el.selected_index % n + 1 end
    G.on_gui_selection_state_changed({element = el, player_index = player_index})
  elseif t == "switch" then
    el.switch_state = (el.switch_state == "right") and "left" or "right"
    G.on_gui_switch_state_changed({element = el, player_index = player_index})
  else
    G.on_gui_click({element = el, player_index = player_index, button = defines.mouse_button_type.left})
  end
end

-- Act on every control of a window once: fill in the fields, tick the boxes, then press every
-- button, the close button last. get_root is called afresh each time because pressing a button
-- may rebuild the window. Returns how many controls were used.
function M.use_everything(G, get_root, player_index)
  local seen, n = {}, 0
  for pass = 1, 2 do
    while true do
      local root = get_root()
      if not root then return n end
      local list = actionable(root, {})
      table.sort(list, function(a, b) return (ORDER[a.type] or 3) < (ORDER[b.type] or 3) end)
      local target
      for _, el in ipairs(list) do
        local closing = el.tags.gr == "close"
        local key = el.type .. serpent.line(el.tags)
        if not seen[key] and (closing == (pass == 2)) then
          seen[key] = true
          target = el
          break
        end
      end
      if not target then break end
      M.fire(G, target, player_index)
      n = n + 1
    end
  end
  return n
end

-- Find a control by its tags.
function M.find(root, want)
  for _, el in ipairs(actionable(root, {})) do
    local ok = true
    for k, v in pairs(want) do
      if el.tags[k] ~= v then ok = false end
    end
    if ok then return el end
  end
  return nil
end

function M.report()
  local styles, keys = {}, {}
  for k in pairs(used.styles) do styles[#styles + 1] = k end
  for k, n in pairs(used.locale) do keys[#keys + 1] = k .. ":" .. n end
  table.sort(styles); table.sort(keys)
  return {styles = styles, locale = keys, flying = used.flying}
end

return M
