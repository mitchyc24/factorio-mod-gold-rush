-- Water: the pipe, the pipe that goes underground, the caps on an open pipe end, and the pump,
-- redrawn (art/make_pipes.py). Done last, like the signals, so that every prototype in the game
-- that draws a pipe or a cap gets the new pictures, whichever mod made it.
local function icon(name) return "__GoldRush__/graphics/icons/" .. name .. ".png" end

-- The pipe, the caps on an open pipe end and the pipe that goes underground: riveted sheet iron
-- with bolted flanges, on timber sleepers (art/make_pipes.py). The pictures have the base
-- game's own names and sizes, so only the file names change, wherever a prototype uses one:
-- every machine with a pipe to it has its caps redrawn as well.
local water = require("graphics.pipes")
local function repipe(t, seen)
  if type(t) ~= "table" or seen[t] then return end
  seen[t] = true
  for k, v in pairs(t) do
    if k == "filename" and type(v) == "string" then
      local name = v:match("^__base__/graphics/entity/pipe/([^/]+)$") or v:match("^__base__/graphics/entity/pipe%-covers/([^/]+)$")
        or v:match("^__base__/graphics/entity/pipe%-to%-ground/([^/]+)$")
      if name and water.files[name] then t[k] = "__GoldRush__/graphics/entity/pipes/" .. name end
    elseif type(v) == "table" then
      repipe(v, seen)
    end
  end
end
local seen_pipes = {}
for _, group in pairs(data.raw) do
  for _, proto in pairs(group) do repipe(proto, seen_pipes) end
end
-- The base game's pipe has a glass window in every straight length, with the water shown
-- running behind it. Sheet iron has no window, and is slimmer than what the game would draw
-- behind one: nothing is drawn there.
local function nothing() return {filename = "__core__/graphics/empty.png", width = 1, height = 1, priority = "extra-high"} end
for _, pipe in pairs(data.raw.pipe) do
  local p = pipe.pictures
  if p then
    for _, key in ipairs({"horizontal_window_background", "vertical_window_background", "fluid_background",
      "low_temperature_flow", "middle_temperature_flow", "high_temperature_flow"}) do
      p[key] = nothing()
    end
    p.gas_flow = nothing()
    p.gas_flow.frame_count = 1
  end
end
for _, def in ipairs({{"pipe", "pipe", "pipe"}, {"pipe-to-ground", "pipe-to-ground", "pipe-to-ground"}, {"offshore-pump", "offshore-pump", "wind-pump"}}) do
  for _, proto in ipairs({data.raw[def[1]][def[2]], data.raw.item[def[2]]}) do
    proto.icon = icon(def[3])
    proto.icon_size = 64
    proto.icons = nil
    proto.factoriopedia_simulation = nil
  end
end

-- The pump is a wind pump: a timber tower on a staging over the water, with a wheel that turns
-- whenever it is drawing water. It is the base game's offshore pump, and pumps as that does.
local mill, mill_shadow = water["wind-pump"], water["wind-pump-shadow"]
local function mill_way(row)
  local function strip(def, extra)
    local out = {
      filename = def.filename, width = def.width, height = def.height, y = row * def.height,
      frame_count = def.line_length, line_length = def.line_length, shift = def.shift, scale = 0.5,
      priority = "high", animation_speed = 0.3,
    }
    for k, v in pairs(extra or {}) do out[k] = v end
    return out
  end
  return {layers = {strip(mill), strip(mill_shadow, {draw_as_shadow = true})}}
end
local pump = data.raw["offshore-pump"]["offshore-pump"]
pump.graphics_set = {animation = {north = mill_way(0), east = mill_way(1), south = mill_way(2), west = mill_way(3)}}
pump.drawing_box_vertical_extension = 2.6
pump.water_reflection = nil
pump.circuit_connector = nil
pump.circuit_wire_max_distance = nil
pump.working_sound = nil
pump.corpse = nil
pump.dying_explosion = nil
