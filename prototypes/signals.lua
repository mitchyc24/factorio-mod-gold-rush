-- The rail signals and the train stop, redrawn the western way (art/make_signals.py): a semaphore
-- with its blade level for stop, raised halfway for caution and straight up for clear, the chain
-- signal with a distant signal's yellow fishtail blade, and a plank halt with a shelter, a water
-- barrel and a mail crane. What they do is untouched: only their pictures change. Required from
-- data-final-fixes.lua, so that every rail signal and train stop in the game is drawn this way.
local art = require("graphics.signals")
local function icon(name) return "__GoldRush__/graphics/icons/" .. name .. ".png" end

local function sheet(def, extra)
  local out = {
    filename = def.filename, width = def.width, height = def.height, frame_count = def.frame_count,
    direction_count = def.direction_count, line_length = def.line_length, shift = def.shift, scale = def.scale,
    priority = "high",
  }
  for k, v in pairs(extra or {}) do out[k] = v end
  return out
end

local ICONS = {["rail-signal"] = icon("rail-signal"), ["rail-chain-signal"] = icon("rail-chain-signal"), ["train-stop"] = icon("train-stop")}
local function new_icon(name, kind)
  local entity = data.raw[kind] and data.raw[kind][name]
  local item = data.raw.item[name]
  for _, proto in ipairs({entity, item}) do
    if proto then
      proto.icon = ICONS[name]
      proto.icon_size = 64
      proto.icons = nil
    end
  end
end

-- Signals ----------------------------------------------------------------------------------------
-- Only the standing signal itself (the structure) is redrawn. The base game's picture set also
-- says which of the structure's pictures each of a signal's places on the track uses, the piece
-- of rail under it, where its light shines, its circuit connector and its selection box; all of
-- that is kept. The sheets hold one row for each of the sixteen ways a signal faces and one
-- picture for each state, with the lit lamp as a glow layer so that its colour reads at night.
-- Signals on elevated rails (Space Age) keep the base game's pictures: those stand on the bridge,
-- and nothing here could be checked against it without the game.
local function semaphore(kind)
  local proto = data.raw[kind] and data.raw[kind][kind]
  local base = proto and proto.ground_picture_set
  if not base then return end
  local ways = art[kind].direction_count
  for _, i in pairs(base.structure_align_to_animation_index or {}) do
    if i >= ways then
      log("Gold Rush: " .. kind .. " keeps the base game's pictures (its picture set has more than " .. ways .. " ways)")
      return
    end
  end
  local set = table.deepcopy(base)
  set.structure = {layers = {
    sheet(art[kind]),
    sheet(art[kind .. "-lights"], {draw_as_glow = true}),
    sheet(art[kind .. "-shadow"], {draw_as_shadow = true}),
  }}
  -- Which picture shows each state. A state the base game has and these sheets don't draw
  -- shows the unlit signal.
  local ours, frames = art[kind .. "-frames"], {}
  for colour in pairs(base.signal_color_to_structure_frame_index or {}) do frames[colour] = ours.none end
  for colour, i in pairs(ours) do frames[colour] = i end
  set.signal_color_to_structure_frame_index = frames
  -- A semaphore stands up: drawn with the other standing things, it is in front of a train on the
  -- near side of the track and behind one on the far side.
  set.structure_render_layer = "object"
  proto.ground_picture_set = set
  new_icon(kind, kind)
end
semaphore("rail-signal")
semaphore("rail-chain-signal")

-- The train stop ---------------------------------------------------------------------------------
-- Four ways, side by side in each sheet: the halt, its roof again in white for the stop's own
-- colour, and its shadow. The two lanterns are the stop's two lights (lit, or red), placed for
-- each way. The halt stands beside the track, so nothing of it is drawn over a train (no top
-- layer) and nothing is drawn on the track itself.
local stop = data.raw["train-stop"]["train-stop"]
if stop then
  local WAYS = {"north", "east", "south", "west"}
  local function way(def, i, extra)
    local out = {
      filename = def.filename, width = def.width, height = def.height, x = (i - 1) * def.width,
      shift = def.shift, scale = def.scale, priority = "high",
    }
    for k, v in pairs(extra or {}) do out[k] = v end
    return out
  end
  local function lantern(def, at)
    return {filename = def.filename, width = def.width, height = def.height, shift = at, scale = def.scale, draw_as_glow = true}
  end
  local animations = {}
  local lights = {{picture = {}, red_picture = {}}, {picture = {}, red_picture = {}}}
  for i, w in ipairs(WAYS) do
    animations[w] = {layers = {
      way(art["train-stop"], i),
      way(art["train-stop-mask"], i, {apply_runtime_tint = true}),
      way(art["train-stop-shadow"], i, {draw_as_shadow = true}),
    }}
    for n, l in ipairs(lights) do
      local at = art["train-stop-light" .. n][w]
      l.picture[w] = lantern(art["train-stop-lamp"], at)
      l.red_picture[w] = lantern(art["train-stop-lamp-red"], at)
    end
  end
  stop.animations = animations
  stop.top_animations = nil
  stop.rail_overlay_animations = nil
  stop.light1 = {light = stop.light1 and stop.light1.light or {intensity = 0.2, size = 2},
    picture = lights[1].picture, red_picture = lights[1].red_picture}
  stop.light2 = {light = stop.light2 and stop.light2.light or {intensity = 0.2, size = 2},
    picture = lights[2].picture, red_picture = lights[2].red_picture}
  stop.drawing_boxes = art["train-stop-drawing-boxes"]
  new_icon("train-stop", "train-stop")
end
