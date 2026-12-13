-- Gold Rush prototypes. Sprites and icons are drawn by art/make_art.py.
local util = require("util")
local sprites = require("graphics.sprites")

local function icon(name) return "__GoldRush__/graphics/icons/" .. name .. ".png" end

-- A picture as the game wants it: only what it knows about (the art scripts add notes of their own).
local function picture_of(def)
  return {filename = def.filename, width = def.width, height = def.height, shift = def.shift, scale = def.scale, priority = "high"}
end

-- A building: its picture, its windows again as a glow (so they stay lit at night), its shadow.
local function building_layers(picture, glow, shadow)
  local layers = {picture_of(picture)}
  if glow then
    local g = picture_of(glow)
    g.draw_as_glow = true
    layers[#layers + 1] = g
  end
  local s = picture_of(shadow)
  s.draw_as_shadow = true
  layers[#layers + 1] = s
  return {layers = layers}
end

local function building_picture(name)
  return building_layers(sprites[name], sprites[name .. "-glow"], sprites[name .. "-shadow"])
end

-- Town life: smoke from a building's chimneys, and the light from its windows on the street
-- after dark. Both are only drawn, never simulated, so they cost the game nothing to run.
local scenery_art = require("graphics.scenery")
local function town_life(def, key)
  local out = {}
  local plume = scenery_art["chimney-smoke"]
  local n = 0
  for c in key:gmatch(".") do n = n + c:byte() end
  for i, at in ipairs(def.smoke or {}) do
    out[#out + 1] = {
      count = 1, render_layer = "smoke",
      animation = {
        filename = plume.filename, width = plume.width, height = plume.height, frame_count = plume.count, line_length = plume.line_length,
        animation_speed = 0.16 + 0.03 * ((n + i) % 4),      -- so a street of chimneys doesn't puff in step
        shift = {plume.shift[1] + at[1], plume.shift[2] + at[2]}, scale = 0.5,
      },
    }
  end
  if def.light then
    local tall = key == "lighthouse"
    out[#out + 1] = {light = {
      intensity = tall and 0.7 or 0.4, size = tall and 22 or 8, color = {r = 1, g = 0.80, b = 0.52},
      minimum_darkness = 0.3, shift = def.light,
    }}
  end
  if #out == 0 then return nil end
  return out
end

-- Resources ----------------------------------------------------------------------------------
-- Nothing can be dug by hand: ore comes out of the ground only through drills, so it stays a
-- trickle and stays on land somebody owns.
data:extend({{type = "resource-category", name = "gr-gold"}, {type = "resource-category", name = "gr-by-hand"}})
data.raw.character.character.mining_categories = {"gr-by-hand"}  -- a category no resource uses
table.insert(data.raw["mining-drill"]["burner-mining-drill"].resource_categories, "gr-gold")
-- The drill is slow and sparing of coal, and the ground is rich: see C.MINING in scripts/config.lua.
local MINING = require("scripts.config").MINING
data.raw["mining-drill"]["burner-mining-drill"].mining_speed = MINING.speed
data.raw["mining-drill"]["burner-mining-drill"].energy_usage = MINING.power

local ore = table.deepcopy(data.raw.resource["copper-ore"])
ore.name = "gr-gold-ore"
ore.icon = icon("gold-ore")
ore.icon_size = 64
ore.category = "gr-gold"
ore.minable = {mining_particle = "copper-ore-particle", mining_time = 8, result = "gr-gold-ore"}
ore.autoplace = nil
ore.map_color = {r = 1.0, g = 0.84, b = 0.0}
ore.mining_visualisation_tint = {r = 1.0, g = 0.82, b = 0.25}
ore.stage_counts = {350, 300, 250, 200, 150, 100, 50, 10}
ore.stages = {sheet = {
  filename = sprites["gold-ore"].filename, priority = "extra-high",
  size = 128, frame_count = 8, variation_count = 8, scale = 0.5,
}}
ore.factoriopedia_simulation = nil
data:extend({ore})

-- Items --------------------------------------------------------------------------------------
data:extend({
  {type = "item", name = "gr-gold-ore", icon = icon("gold-ore"), icon_size = 64,
    subgroup = "raw-resource", order = "z[gold]-a[ore]", stack_size = 50},
  {type = "item", name = "gr-gold-bar", icon = icon("gold-bar"), icon_size = 64,
    subgroup = "raw-material", order = "z[gold]-b[bar]", stack_size = 50},
  {type = "item", name = "gr-lumber", icon = icon("lumber"), icon_size = 64,
    subgroup = "raw-material", order = "z[trade]-a[lumber]", stack_size = 100},
  {type = "item", name = "gr-whiskey", icon = icon("whiskey"), icon_size = 64,
    subgroup = "raw-material", order = "z[trade]-b[whiskey]", stack_size = 50},
  {type = "item", name = "gr-tools", icon = icon("tools"), icon_size = 64,
    subgroup = "raw-material", order = "z[trade]-c[tools]", stack_size = 50},
  {type = "item", name = "gr-water-tower", icon = icon("water-tower"), icon_size = 64,
    subgroup = "train-transport", order = "d[water-tower]", stack_size = 5, place_result = "gr-water-tower"},
  {type = "item", name = "gr-depot", icon = icon("freight-depot"), icon_size = 64,
    subgroup = "train-transport", order = "e[depot]", stack_size = 5, place_result = "gr-depot"},
  {type = "item", name = "gr-logging-camp", icon = icon("logging-camp"), icon_size = 64,
    subgroup = "extraction-machine", order = "z[gr]-a[logging-camp]", stack_size = 5, place_result = "gr-logging-camp"},
  {type = "item", name = "gr-sawmill", icon = icon("sawmill"), icon_size = 64,
    subgroup = "production-machine", order = "z[gr]-a[sawmill]", stack_size = 5, place_result = "gr-sawmill"},
  {type = "item", name = "gr-smithy", icon = icon("smithy"), icon_size = 64,
    subgroup = "production-machine", order = "z[gr]-b[smithy]", stack_size = 5, place_result = "gr-smithy"},
  -- Only used as a map marker.
  {type = "item", name = "gr-trading-post", icon = icon("trading-post"), icon_size = 64,
    subgroup = "other", order = "z[gr]-a", stack_size = 1, hidden = true},
  {type = "item", name = "gr-deed", icon = icon("bank"), icon_size = 64,
    subgroup = "other", order = "z[gr]-b", stack_size = 1, hidden = true},
  {
    type = "recipe", name = "gr-gold-bar",
    categories = {"smelting"},
    energy_required = 16,
    ingredients = {{type = "item", name = "gr-gold-ore", amount = 5}},
    results = {{type = "item", name = "gr-gold-bar", amount = 1}},
    allow_productivity = false,
    auto_recycle = false,
    enabled = true,
  },
})

-- Cliff explosives are sold as dynamite.
local dynamite = data.raw.capsule["cliff-explosives"]
dynamite.icon = icon("dynamite")
dynamite.icon_size = 64
dynamite.icons = nil

-- Towns --------------------------------------------------------------------------------------
-- The trading post is the base game's market entity type, opened with our own window.
local post = table.deepcopy(data.raw.market["market"])
post.name = "gr-trading-post"
post.icon = icon("trading-post")
post.icon_size = 64
post.hidden = false
post.minable = nil
post.flags = {"placeable-neutral", "not-deconstructable", "not-blueprintable"}
post.allow_access_to_all_forces = true
post.max_health = 10000
post.picture = building_picture("general-store")
post.stateless_visualisation = town_life(sprites["general-store"], "general-store")
data:extend({post})

local function scenery(name, sprite, half_w, half_h, icon_name)
  data:extend({{
    type = "simple-entity-with-owner", name = name,
    icon = icon(icon_name), icon_size = 64,
    flags = {"placeable-neutral", "not-deconstructable", "not-blueprintable", "not-rotatable"},
    hidden = true,
    max_health = 10000,
    render_layer = "object",
    collision_box = {{-half_w + 0.15, -half_h + 0.15}, {half_w - 0.15, half_h - 0.15}},
    selection_box = {{-half_w, -half_h}, {half_w, half_h}},
    picture = building_picture(sprite),
    stateless_visualisation = town_life(sprites[sprite], sprite),
  }})
end
scenery("gr-bank", "bank", 1.5, 1.5, "bank")
scenery("gr-saloon", "saloon", 2, 1.5, "trading-post")
scenery("gr-land-office", "land-office", 1.5, 1, "trading-post")
scenery("gr-cabin", "cabin", 1, 1, "trading-post")

-- The rest of the towns' buildings, drawn by art/make_towns.py; scripts/townplans.lua says where
-- each town has them.
for key, b in pairs(require("graphics.towns")) do
  data:extend({{
    type = "simple-entity-with-owner", name = "gr-" .. key, localised_name = b.title,
    icon = icon("trading-post"), icon_size = 64,
    flags = {"placeable-neutral", "not-deconstructable", "not-blueprintable", "not-rotatable"},
    hidden = true,
    max_health = 10000,
    render_layer = "object",
    collision_box = {{-b.w / 2 + 0.15, -b.d / 2 + 0.15}, {b.w / 2 - 0.15, b.d / 2 - 0.15}},
    selection_box = {{-b.w / 2, -b.d / 2}, {b.w / 2, b.d / 2}},
    picture = building_layers(b.picture, b.glow, b.shadow),
    stateless_visualisation = town_life(b, key),
  }})
end

-- A company's name board at a town (scripts/station.lua): a station that stands beside no track,
-- so no train can go to it, and that nobody can see, touch or walk into. It is there so that the
-- town's name is in the station list of the company's trains.
local board = table.deepcopy(data.raw["train-stop"]["train-stop"])
board.name = "gr-name-board"
board.hidden = true
board.minable = nil
board.flags = {"placeable-neutral", "not-on-map", "not-deconstructable", "not-blueprintable", "not-rotatable", "hide-alt-info",
  "not-flammable", "not-in-kill-statistics", "not-selectable-in-game"}
board.selectable_in_game = false
board.collision_mask = {layers = {}}
board.chart_name = false
board.animations, board.top_animations, board.rail_overlay_animations = nil, nil, nil
board.light1, board.light2 = nil, nil
board.working_sound, board.open_sound, board.close_sound = nil, nil, nil
board.circuit_connector, board.circuit_wire_max_distance = nil, 0
board.water_reflection, board.drawing_boxes = nil, nil
board.fast_replaceable_group, board.next_upgrade = nil, nil
data:extend({board})

-- Freight depot --------------------------------------------------------------------------------
-- A warehouse on a company's own land that is also its store (scripts/depots.lua). Pressing the
-- open key on another company's depot opens it as a market instead of as a warehouse.
local depot = table.deepcopy(data.raw.container["wooden-chest"])
depot.name = "gr-depot"
depot.icon = icon("freight-depot")
depot.icon_size = 64
depot.icons = nil
depot.minable = {mining_time = 1, result = "gr-depot"}
depot.max_health = 500
depot.inventory_size = 48
depot.collision_box = {{-1.35, -1.35}, {1.35, 1.35}}
depot.selection_box = {{-1.5, -1.5}, {1.5, 1.5}}
depot.fast_replaceable_group = nil
depot.next_upgrade = nil
depot.picture = building_picture("freight-depot")
depot.circuit_connector = nil
depot.circuit_wire_max_distance = nil
depot.factoriopedia_simulation = nil
data:extend({depot})
data:extend({{type = "custom-input", name = "gr-open", key_sequence = "", linked_game_control = "open-gui"}})

-- Industry -----------------------------------------------------------------------------------
-- Three works a company can set up on its own land. Each is a crafting machine that burns
-- something: the sawmill and the smithy burn coal, and the logging camp wears out tools.
-- A logging camp only works while timber stands on its land (scripts/industry.lua).
data:extend({
  {type = "recipe-category", name = "gr-felling"},
  {type = "recipe-category", name = "gr-sawing"},
  {type = "recipe-category", name = "gr-smithing"},
  {type = "fuel-category", name = "gr-tools"},
  {
    type = "recipe", name = "gr-felling", categories = {"gr-felling"},
    energy_required = 30,
    ingredients = {},
    results = {{type = "item", name = "wood", amount = 20}},
    allow_productivity = false, auto_recycle = false, hide_from_player_crafting = true, enabled = true,
  },
  {
    type = "recipe", name = "gr-lumber", categories = {"gr-sawing"},
    energy_required = 3,
    ingredients = {{type = "item", name = "wood", amount = 2}},
    results = {{type = "item", name = "gr-lumber", amount = 1}},
    allow_productivity = false, auto_recycle = false, hide_from_player_crafting = true, enabled = true,
  },
  {
    type = "recipe", name = "gr-tools", categories = {"gr-smithing"},
    energy_required = 20,
    ingredients = {{type = "item", name = "iron-plate", amount = 2}, {type = "item", name = "gr-lumber", amount = 1}},
    results = {{type = "item", name = "gr-tools", amount = 1}},
    allow_productivity = false, auto_recycle = false, hide_from_player_crafting = true, enabled = true,
  },
  {
    type = "recipe", name = "gr-rail", categories = {"gr-smithing"},
    energy_required = 6,
    ingredients = {{type = "item", name = "iron-plate", amount = 1}, {type = "item", name = "gr-lumber", amount = 1}},
    results = {{type = "item", name = "rail", amount = 4}},
    allow_productivity = false, auto_recycle = false, hide_from_player_crafting = true, enabled = true,
  },
  {
    type = "recipe", name = "gr-conveyor", categories = {"gr-smithing"},
    energy_required = 6,
    ingredients = {{type = "item", name = "iron-plate", amount = 1}, {type = "item", name = "gr-lumber", amount = 1}},
    results = {{type = "item", name = "transport-belt", amount = 4}},
    allow_productivity = false, auto_recycle = false, hide_from_player_crafting = true, enabled = true,
  },
})
-- Tools are what a logging camp runs on: one set sees ten trees felled.
local tools = data.raw.item["gr-tools"]
tools.fuel_categories = {"gr-tools"}
tools.fuel_value = "3MJ"

local furnace = data.raw.furnace["stone-furnace"]
local assembler = data.raw["assembling-machine"]["assembling-machine-1"]
local function works(def)
  local half = def.size / 2
  local source
  if def.fuel == "chemical" then
    source = table.deepcopy(furnace.energy_source)
    source.emissions_per_minute = nil
    source.light_flicker = nil
    for _, smoke in pairs(source.smoke or {}) do
      smoke.position = def.smoke
      smoke.north_position, smoke.south_position, smoke.east_position, smoke.west_position = nil, nil, nil, nil
    end
  else
    source = {type = "burner", fuel_categories = {def.fuel}, effectivity = 1, fuel_inventory_size = 1}
  end
  data:extend({{
    type = "assembling-machine", name = def.name,
    icon = icon(def.art), icon_size = 64,
    flags = {"placeable-neutral", "placeable-player", "player-creation", "not-rotatable"},
    minable = {mining_time = 0.5, result = def.name},
    max_health = 400,
    collision_box = {{-half + 0.2, -half + 0.2}, {half - 0.2, half - 0.2}},
    selection_box = {{-half, -half}, {half, half}},
    crafting_categories = {def.category},
    fixed_recipe = def.recipe,
    crafting_speed = 1,
    energy_source = source,
    energy_usage = def.power,
    graphics_set = {animation = building_picture(def.art)},
    open_sound = assembler.open_sound,
    close_sound = assembler.close_sound,
    impact_category = "wood",
    show_recipe_icon = def.recipe == nil,
    show_recipe_icon_on_map = def.recipe == nil,
  }})
end
works{name = "gr-logging-camp", art = "logging-camp", size = 2, category = "gr-felling", recipe = "gr-felling", fuel = "gr-tools", power = "10kW"}
works{name = "gr-sawmill", art = "sawmill", size = 3, category = "gr-sawing", recipe = "gr-lumber", fuel = "chemical", power = "60kW", smoke = {0.95, -2.3}}
works{name = "gr-smithy", art = "smithy", size = 3, category = "gr-smithing", fuel = "chemical", power = "90kW", smoke = {0.83, -2.45}}

-- Steam ------------------------------------------------------------------------------------
-- A barrel of water, to carry to an engine that has run dry. Used like dynamite: aimed at the
-- engine. What it does is in scripts/steam.lua.
data:extend({{
  type = "capsule", name = "gr-water-barrel",
  icon = icon("water-barrel"), icon_size = 64,
  flags = {"hide-from-bonus-gui"},
  subgroup = "train-transport", order = "d[water-tower]-b[barrel]", stack_size = 10,
  capsule_action = {
    type = "throw",
    attack_parameters = {
      type = "projectile", activation_type = "throw", ammo_category = "grenade",
      cooldown = 20, projectile_creation_distance = 0.6, range = 8,
      ammo_type = {
        target_type = "position",
        action = {type = "direct", action_delivery = {type = "instant", target_effects = {{type = "script", effect_id = "gr-water-barrel"}}}},
      },
    },
  },
}})

-- The water tower is a tank; trains that stop beside it are watered by script.
local tower = table.deepcopy(data.raw["storage-tank"]["storage-tank"])
tower.name = "gr-water-tower"
tower.icon = icon("water-tower")
tower.icon_size = 64
tower.minable = {mining_time = 0.5, result = "gr-water-tower"}
tower.fast_replaceable_group = nil
tower.next_upgrade = nil
tower.fluid_box.volume = 5000
tower.fluid_box.filter = "water"
tower.pictures = {
  picture = building_picture("water-tower"),
  window_background = util.empty_sprite(),
  fluid_background = util.empty_sprite(),
  flow_sprite = util.empty_sprite(),
  gas_flow = util.empty_animation(),
}
tower.circuit_connector = nil
tower.circuit_wire_max_distance = nil
data:extend({tower})

-- Rolling stock: our own engines, tender and boxcar, rendered by art/train3d.py. Each has a
-- paint layer that takes the colour its owner picks in the vehicle's own window.
local rolling = require("graphics.rolling-stock")
local function rolling_pictures(name)
  local body = table.deepcopy(rolling[name])
  local paint = table.deepcopy(rolling[name .. "-mask"])
  local shadow = table.deepcopy(rolling[name .. "-shadow"])
  for _, layer in ipairs({body, paint, shadow}) do
    layer.priority = "very-low"
    layer.allow_low_quality_rotation = true
  end
  paint.apply_runtime_tint = true
  shadow.draw_as_shadow = true
  return {rotated = {layers = {body, paint, shadow}}}
end
local function painted(proto, art)
  proto.pictures = rolling_pictures(art)
  proto.wheels = nil                 -- the wheels are part of the picture
  proto.allow_manual_color = true
  proto.color = rolling[art .. "-paint"]
  proto.default_copy_color_from_train_stop = false
  proto.icon = icon(art)
  proto.icon_size = 64
  proto.icons = nil
  proto.factoriopedia_simulation = nil
end

-- The American: the base game's locomotive, redrawn. The firebox holds one stack; the tender
-- carries the rest of the coal.
local loco = data.raw.locomotive["locomotive"]
painted(loco, "steam-locomotive")
loco.front_light_pictures = nil
loco.energy_source.fuel_inventory_size = 1
for _, smoke in pairs(loco.energy_source.smoke or {}) do
  smoke.position = {0, -2.05}     -- out of the smokestack
  smoke.height = 2.3
  smoke.frequency = 160
end
local loco_item = data.raw["item-with-entity-data"]["locomotive"]
loco_item.icon = icon("steam-locomotive")
loco_item.icon_size = 64
loco_item.icons = nil
loco_item.order = "a[train-system]-f[locomotive]-b"

-- The other classes of engine. Each is its own machine: how fast it runs, how hard it pulls, how
-- much it weighs and how well it burns its coal are fixed here. How much water it carries and
-- uses is in scripts/config.lua (C.ENGINES).
local CLASSES = {
  {name = "gr-switcher", art = "switcher", order = "a", speed = 0.65, power = "320kW", weight = 1300, braking = 8, effectivity = 1.0, health = 700},
  {name = "gr-consolidation", art = "consolidation", order = "c", speed = 0.8, power = "1100kW", weight = 3200, braking = 16, effectivity = 0.9, health = 1300},
  {name = "gr-mastodon", art = "mastodon", order = "d", speed = 1.05, power = "1500kW", weight = 3800, braking = 20, effectivity = 0.6, health = 1500},
}
for _, class in ipairs(CLASSES) do
  local e = table.deepcopy(loco)
  e.name = class.name
  painted(e, class.art)
  e.minable = {mining_time = 0.5, result = class.name}
  e.max_speed = class.speed
  e.max_power = class.power
  e.weight = class.weight
  e.braking_force = class.braking
  e.max_health = class.health
  e.energy_source.effectivity = class.effectivity
  local item = table.deepcopy(loco_item)
  item.name = class.name
  item.icon = icon(class.art)
  item.place_result = class.name
  item.order = "a[train-system]-f[locomotive]-" .. class.order
  data:extend({e, item})
end

-- The cargo wagon is a wooden boxcar.
local boxcar = data.raw["cargo-wagon"]["cargo-wagon"]
painted(boxcar, "boxcar")
boxcar.horizontal_doors = nil
boxcar.vertical_doors = nil
-- Cars have no top speed of their own, so a train runs at the average of its engines' speeds.
boxcar.max_speed = nil
local boxcar_item = data.raw["item-with-entity-data"]["cargo-wagon"]
boxcar_item.icon = icon("boxcar")
boxcar_item.icon_size = 64
boxcar_item.icons = nil

local tender = table.deepcopy(boxcar)
tender.name = "gr-tender"
painted(tender, "tender")
tender.inventory_size = 10
tender.minable = {mining_time = 0.5, result = "gr-tender"}
data:extend({tender})

local tender_item = table.deepcopy(data.raw["item-with-entity-data"]["cargo-wagon"])
tender_item.name = "gr-tender"
tender_item.icon = icon("tender")
tender_item.icon_size = 64
tender_item.icons = nil
tender_item.place_result = "gr-tender"
tender_item.order = "c[rolling-stock]-a[tender]"
data:extend({tender_item})

-- Two more cars. The boxcar is the all-rounder; these trade one thing for another.
--   ore car: carries nearly twice as much, but it is heavy and drags, so it wants a freight engine
--   express car: carries little, but it is light and runs free, so a train of them is quick away
local CARS = {
  {name = "gr-ore-car", art = "ore-car", order = "b", slots = 70, weight = 2400, friction = 0.75, health = 800},
  {name = "gr-express-car", art = "express-car", order = "c", slots = 16, weight = 450, friction = 0.3, health = 400},
}
for _, car in ipairs(CARS) do
  local e = table.deepcopy(boxcar)
  e.name = car.name
  painted(e, car.art)
  e.inventory_size = car.slots
  e.weight = car.weight
  e.friction_force = car.friction
  e.max_health = car.health
  e.minable = {mining_time = 0.5, result = car.name}
  local item = table.deepcopy(boxcar_item)
  item.name = car.name
  item.icon = icon(car.art)
  item.place_result = car.name
  item.order = "c[rolling-stock]-b[cargo-wagon]-" .. car.order
  data:extend({e, item})
end

-- The country, the towns after dark, the sounds and the wildlife (prototypes/).
require("prototypes.atmosphere")
require("prototypes.scenery")
require("prototypes.redraw")
require("prototypes.wildlife")
require("prototypes.buggy")
