-- What stands about the country and along the line: cactus, sagebrush, red rock, bones, a
-- wrecked wagon, telegraph poles, street lamps. None of it can be walked into, built against
-- or picked up, and anything in the way of something a company builds is cleared away
-- (scripts/scenery.lua). The pictures are drawn by art/make_scenery.py.
local art = require("graphics.scenery")
local function icon(name) return "__GoldRush__/graphics/icons/" .. name .. ".png" end

-- Picture i (from 0) of a sheet.
local function cell(def, i, extra)
  local out = {
    filename = def.filename, width = def.width, height = def.height, shift = def.shift, scale = def.scale,
    x = (i % def.line_length) * def.width, y = math.floor(i / def.line_length) * def.height,
  }
  for k, v in pairs(extra or {}) do out[k] = v end
  return out
end

local NO_COLLISION = {layers = {}}

-- Things that stand up. They are plain scenery entities that collide with nothing.
local function prop(name, key, half, layer)
  local body, shadow = art[key], art[key .. "-shadow"]
  local pictures = {}
  for i = 0, body.count - 1 do
    pictures[#pictures + 1] = {layers = {cell(body, i), cell(shadow, i, {draw_as_shadow = true})}}
  end
  data:extend({{
    type = "simple-entity", name = name,
    icon = icon("saguaro"), icon_size = 64,
    flags = {"placeable-neutral", "placeable-off-grid", "not-on-map", "not-repairable", "not-deconstructable", "not-blueprintable",
      "not-flammable", "not-in-kill-statistics"},
    hidden_in_factoriopedia = true,
    selectable_in_game = false,
    collision_mask = NO_COLLISION,
    collision_box = {{-half, -half}, {half, half}},
    selection_box = {{-half, -half}, {half, half}},
    protected_from_tile_building = false,
    count_as_rock_for_filtered_deconstruction = false,
    max_health = 100,
    render_layer = layer or "object",
    pictures = pictures,
  }})
end
prop("gr-saguaro", "saguaro", 0.3)
prop("gr-prickly-pear", "prickly-pear", 0.3)
prop("gr-snag", "snag", 0.3)
prop("gr-hoodoo", "hoodoo", 0.6)
prop("gr-skull", "skull", 0.3, "lower-object")
prop("gr-wagon-wreck", "wagon-wreck", 1.0)

-- Things that lie on the ground. Decoratives: the game clears them from under anything built.
local function ground(name, key, half, only)
  local body = art[key]
  local pictures = {}
  for i = 0, body.count - 1 do
    if not only or only == i then pictures[#pictures + 1] = cell(body, i) end
  end
  data:extend({{
    type = "optimized-decorative", name = name,
    order = "z[gold-rush]-" .. name,
    collision_box = {{-half, -half}, {half, half}},
    render_layer = "decorative",
    pictures = pictures,
  }})
end
ground("gr-sagebrush", "sagebrush", 0.45)
ground("gr-grass-tuft", "grass-tuft", 0.3)
-- flowers by kind, so that each part of the country has its own: 0 lupine, 1 poppy, 2 sunflower, 3 mixed
ground("gr-lupines", "flowers", 0.3, 0)
ground("gr-poppies", "flowers", 0.3, 1)
ground("gr-sunflowers", "flowers", 0.3, 2)
ground("gr-wildflowers", "flowers", 0.3)
ground("gr-stones", "stones", 0.45)

-- The telegraph: poles the game strings with wire, which carry no power and supply nothing.
-- There are four, alike but for which way the arms lie, so that they can sit across whatever
-- line the pole follows: 1 for track running north and south, 2 for east and west, 3 for track
-- running north-east, 4 for track running south-east.
local pole, pole_shadow = art["telegraph-pole"], art["telegraph-pole-shadow"]
local POLE = "gr-telegraph-pole-"
for way = 1, 4 do
  data:extend({{
    type = "electric-pole", name = POLE .. way,
    localised_name = {"entity-name.gr-telegraph-pole"},
    icon = icon("telegraph-pole"), icon_size = 64,
    flags = {"placeable-neutral", "placeable-off-grid", "not-on-map", "not-repairable", "not-deconstructable", "not-blueprintable",
      "hide-alt-info", "not-flammable", "not-in-kill-statistics"},
    hidden = true,
    selectable_in_game = false,
    collision_mask = NO_COLLISION,
    collision_box = {{-0.15, -0.15}, {0.15, 0.15}},
    selection_box = {{-0.3, -0.3}, {0.3, 0.3}},
    drawing_box_vertical_extension = 3.4,
    max_health = 100,
    maximum_wire_distance = 30,
    supply_area_distance = 0,
    auto_connect_up_to_n_wires = 0,      -- scripts/scenery.lua joins each pole to the next along the line
    draw_copper_wires = true,
    draw_circuit_wires = false,
    pictures = {layers = {
      {filename = pole.filename, width = pole.width, height = pole.height, x = (way - 1) * pole.width, direction_count = 1,
        shift = pole.shift, scale = 0.5},
      {filename = pole_shadow.filename, width = pole_shadow.width, height = pole_shadow.height, x = (way - 1) * pole_shadow.width,
        direction_count = 1, shift = pole_shadow.shift, scale = 0.5, draw_as_shadow = true},
    }},
    connection_points = {{wire = {copper = {0, -3.10}}, shadow = {copper = {2.95, 0.93}}}},
  }})
end

-- Street lamps: lit by nobody and burning nothing, they come on at dusk.
local lamp, lamp_on, lamp_shadow = art["street-lamp"], art["street-lamp-on"], art["street-lamp-shadow"]
data:extend({{
  type = "lamp", name = "gr-street-lamp",
  icon = icon("street-lamp"), icon_size = 64,
  flags = {"placeable-neutral", "placeable-off-grid", "not-on-map", "not-repairable", "not-deconstructable", "not-blueprintable",
    "hide-alt-info", "not-flammable", "not-in-kill-statistics"},
  hidden = true,
  selectable_in_game = false,
  collision_mask = NO_COLLISION,
  collision_box = {{-0.15, -0.15}, {0.15, 0.15}},
  selection_box = {{-0.3, -0.3}, {0.3, 0.3}},
  drawing_box_vertical_extension = 2.2,
  max_health = 100,
  energy_source = {type = "void"},
  energy_usage_per_tick = "1W",
  darkness_for_all_lamps_on = 0.45,
  darkness_for_all_lamps_off = 0.25,
  light = {intensity = 0.55, size = 16, color = {r = 1, g = 0.80, b = 0.50}, shift = {0, -0.4}},
  glow_size = 4, glow_color_intensity = 0.25,
  picture_off = {layers = {cell(lamp, 0), cell(lamp_shadow, 0, {draw_as_shadow = true})}},
  picture_on = cell(lamp_on, 0, {draw_as_glow = true}),
}})

-- A tumbleweed, for scripts/wildlife.lua to roll across the desert.
local weed, weed_shadow = art["tumbleweed"], art["tumbleweed-shadow"]
data:extend({
  {type = "animation", name = "gr-tumbleweed", filename = weed.filename, width = weed.width, height = weed.height,
    frame_count = weed.count, line_length = weed.line_length, shift = weed.shift, scale = 0.5, animation_speed = 0.35},
  {type = "sprite", name = "gr-tumbleweed-shadow", filename = weed_shadow.filename, width = weed_shadow.width, height = weed_shadow.height,
    shift = weed_shadow.shift, scale = 0.5},
})
