-- Things a company works with that were still the base game's pictures, redrawn: the track, the
-- drill, the furnace, the chest and the conveyor. What each one does is untouched, but for the
-- conveyor's speed.
local art = require("graphics.scenery")
local function icon(name) return "__GoldRush__/graphics/icons/" .. name .. ".png" end

-- Track ------------------------------------------------------------------------------------------
-- The base game keeps every piece of rail in a handful of big sheets. art/make_rails.py makes
-- sheets of the same layout, so only the file names change: the pieces line up as they always did.
local RAIL_SHEETS = require("graphics.rails")
local function repaint(t, seen)
  if type(t) ~= "table" or seen[t] then return end
  seen[t] = true
  for k, v in pairs(t) do
    if k == "filename" and type(v) == "string" then
      local name = v:match("^__base__/graphics/entity/rails/rail/(.+)$")
      if name and RAIL_SHEETS[name] then t[k] = "__GoldRush__/graphics/entity/rails/" .. name end
    elseif type(v) == "table" then
      repaint(v, seen)
    end
  end
end
for _, kind in ipairs({"straight-rail", "half-diagonal-rail", "curved-rail-a", "curved-rail-b", "rail-remnants"}) do
  for _, proto in pairs(data.raw[kind] or {}) do
    repaint(proto.pictures, {})
  end
end

-- The steam drill ----------------------------------------------------------------------------------
-- The burner mining drill: a churn drill under a timber derrick, with a small upright boiler.
local body, shadow, smoke_at = art["steam-drill"], art["steam-drill-shadow"], art["steam-drill-smoke"]
local frames = body.line_length
local function drill_way(row)
  local function strip(def, extra)
    local out = {
      filename = def.filename, width = def.width, height = def.height, y = row * def.height,
      frame_count = frames, line_length = frames, shift = def.shift, scale = 0.5,
      priority = "high", animation_speed = 0.35,
    }
    for k, v in pairs(extra or {}) do out[k] = v end
    return out
  end
  return {layers = {strip(body), strip(shadow, {draw_as_shadow = true})}}
end
local drill = data.raw["mining-drill"]["burner-mining-drill"]
local drill_animation = {north = drill_way(0), east = drill_way(1), south = drill_way(2), west = drill_way(3)}
drill.graphics_set = {animation = drill_animation}
drill.graphics_set_flipped = nil
drill.use_mirroring = false
drill.drawing_box_vertical_extension = 1.4
drill.icon = icon("steam-drill")
drill.icon_size = 64
drill.icons = nil
drill.circuit_connector = nil
drill.circuit_wire_max_distance = nil
drill.factoriopedia_simulation = nil
for _, smoke in pairs(drill.energy_source.smoke or {}) do
  smoke.north_position, smoke.east_position = smoke_at[1], smoke_at[2]
  smoke.south_position, smoke.west_position = smoke_at[3], smoke_at[4]
  smoke.starting_vertical_speed = 0.06
end
local drill_item = data.raw.item["burner-mining-drill"]
drill_item.icon = icon("steam-drill")
drill_item.icon_size = 64
drill_item.icons = nil

-- The furnace ------------------------------------------------------------------------------------
-- The stone furnace: brick, with an arched mouth and a chimney. The fire shows while it burns.
local function still(def, extra)
  local out = {filename = def.filename, width = def.width, height = def.height, shift = def.shift, scale = 0.5, priority = "high"}
  for k, v in pairs(extra or {}) do out[k] = v end
  return out
end
local furnace = data.raw.furnace["stone-furnace"]
local fire = art["furnace-fire"]
furnace.graphics_set = {
  animation = {layers = {still(art["furnace"]), still(art["furnace-shadow"], {draw_as_shadow = true})}},
  working_visualisations = {
    {
      fadeout = true,
      effect = "flicker",
      animation = {
        filename = fire.filename, width = fire.width, height = fire.height, frame_count = fire.count, line_length = fire.line_length,
        shift = fire.shift, scale = 0.5, priority = "high", animation_speed = 0.4, draw_as_glow = true,
      },
    },
  },
}
furnace.drawing_box_vertical_extension = 1.4
furnace.icon = icon("furnace")
furnace.icon_size = 64
furnace.icons = nil
furnace.icon_draw_specification = nil
furnace.circuit_connector = nil
furnace.circuit_wire_max_distance = nil
furnace.factoriopedia_simulation = nil
furnace.water_reflection = nil
furnace.energy_source.light_flicker = {
  color = {r = 1, g = 0.6, b = 0.2}, minimum_intensity = 0.5, maximum_intensity = 0.8, minimum_light_size = 1.5,
}
for _, smoke in pairs(furnace.energy_source.smoke or {}) do
  smoke.position = art["furnace-smoke"]
end
local furnace_item = data.raw.item["stone-furnace"]
furnace_item.icon = icon("furnace")
furnace_item.icon_size = 64
furnace_item.icons = nil

-- The crate --------------------------------------------------------------------------------------
-- The wooden chest: a packing crate, strapped with iron.
local chest = data.raw.container["wooden-chest"]
chest.picture = {layers = {still(art["crate"]), still(art["crate-shadow"], {draw_as_shadow = true})}}
chest.icon = icon("crate")
chest.icon_size = 64
chest.icons = nil
chest.circuit_connector = nil
chest.circuit_wire_max_distance = nil
chest.factoriopedia_simulation = nil
local chest_item = data.raw.item["wooden-chest"]
chest_item.icon = icon("crate")
chest_item.icon_size = 64
chest_item.icons = nil

-- The conveyor -----------------------------------------------------------------------------------
-- The transport belt: a canvas belt between timber stringers, with a drum and a sill at each end
-- of a run (art/make_belts.py). It runs at half the base game's speed, 7.5 things a second, and
-- the pictures step at half the pace to match: the sheet's 16 pictures carry the canvas 32
-- pixels, which is what the belt covers in 32 ticks.
local belt = data.raw["transport-belt"]["transport-belt"]
local belt_sheet = require("graphics.conveyor")["conveyor"]
belt.speed = 0.015625
belt.animation_speed_coefficient = 32
belt.belt_animation_set = {
  animation_set = {
    filename = belt_sheet.filename, priority = "extra-high", size = belt_sheet.width, scale = belt_sheet.scale,
    frame_count = belt_sheet.frame_count, direction_count = belt_sheet.direction_count,
  },
}
belt.icon = icon("conveyor")
belt.icon_size = 64
belt.icons = nil
-- There is one conveyor: nothing to upgrade it to, nothing that goes underground, and no wires.
belt.next_upgrade = nil
belt.related_underground_belt = nil
belt.connector_frame_sprites = nil
belt.circuit_connector = nil
belt.circuit_wire_max_distance = nil
belt.corpse = nil
belt.dying_explosion = nil
belt.factoriopedia_simulation = nil
local belt_item = data.raw.item["transport-belt"]
belt_item.icon = icon("conveyor")
belt_item.icon_size = 64
belt_item.icons = nil
