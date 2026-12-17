-- Gold Rush removes factory building: there is no research, and nothing is made by hand. A
-- company smelts what its own land yields, and can set up a logging camp, a sawmill and a smithy.
-- Everything else is bought from towns.
local allowed = {["gr-gold-bar"] = true, ["iron-plate"] = true, ["copper-plate"] = true,
  -- made in a company's own works (see data.lua)
  ["gr-felling"] = true, ["gr-lumber"] = true, ["gr-tools"] = true, ["gr-rail"] = true,
  ["gr-conveyor"] = true,
  -- stone from a quarry parcel, burnt to brick in a furnace
  ["stone-brick"] = true}
for name, recipe in pairs(data.raw.recipe) do
  if not allowed[name] then
    recipe.enabled = false
    recipe.hidden_in_factoriopedia = true
  end
end
-- The lists show what is part of the game and nothing else (prototypes/catalogue.lua).
require("prototypes.catalogue")(allowed)
for _, tech in pairs(data.raw.technology) do
  tech.enabled = false
  tech.hidden = true
end

-- Coal is the fuel, and the only one an engine burns. Wood burns too, at half the heat, in
-- whatever stands still: the furnace, the drill, the inserter, the sawmill and the smithy. It
-- is a fuel of its own kind, so that a firebox will not take it. Rocks hold only stone.
local C = require("scripts.config")
data:extend({{type = "fuel-category", name = C.WOOD_FUEL.category}})
for _, burner in ipairs(C.WOOD_FUEL.burners) do
  local proto = data.raw[burner[1]][burner[2]]
  local kinds = proto.energy_source.fuel_categories or {"chemical"}
  kinds[#kinds + 1] = C.WOOD_FUEL.category
  proto.energy_source.fuel_categories = kinds
end
local wood = data.raw.item["wood"]
wood.fuel_categories = {C.WOOD_FUEL.category}
wood.fuel_value = C.WOOD_FUEL.value
wood.fuel_acceleration_multiplier = nil
wood.fuel_top_speed_multiplier = nil
for _, name in ipairs({"wooden-chest", "small-electric-pole"}) do
  local item = data.raw.item[name]
  if item then
    item.fuel_value = nil
    item.fuel_categories = nil
    item.fuel_acceleration_multiplier = nil
    item.fuel_top_speed_multiplier = nil
  end
end
for _, group in pairs(data.raw) do
  for _, proto in pairs(group) do
    local es = proto.energy_source
    if type(es) == "table" and es.initial_fuel == "wood" then
      es.initial_fuel = "coal"
      es.initial_fuel_percent = 0.1
    end
  end
end
for _, rock in pairs(data.raw["simple-entity"]) do
  local m = rock.minable
  if m and m.results then
    local kept = {}
    for _, r in ipairs(m.results) do
      if r.name ~= "coal" then kept[#kept + 1] = r end
    end
    m.results = kept
  end
end

-- The player is a railroad baron: top hat, frock coat, a waistcoat in his company's colour
-- (art/baron.py). There are no guns, so the same pictures do for a man holding one, and one
-- set does for every armour another mod might add.
local baron = require("graphics.character")
local function baron_layers(name)
  local function layer(key, extra)
    local l = table.deepcopy(baron[key])
    l.animation_speed = baron[name .. "-speed"]
    l.usage = "player"
    for k, v in pairs(extra) do l[k] = v end
    return l
  end
  return {layers = {
    layer(name, {}),
    layer(name .. "-mask", {apply_runtime_tint = true}),
    layer(name .. "-shadow", {draw_as_shadow = true}),
  }}
end
local character = data.raw.character.character
character.animations = {{
  idle = baron_layers("idle"),
  idle_with_gun = baron_layers("idle"),
  running = baron_layers("running"),
  running_with_gun = baron_layers("running-gun"),
  mining_with_tool = baron_layers("mining"),
}}
character.mining_with_tool_particles_animation_positions = {19}   -- the frame the pick lands on
character.icon = "__GoldRush__/graphics/icons/baron.png"
character.icon_size = 64
local corpse = data.raw["character-corpse"]["character-corpse"]
corpse.pictures = {baron_layers("dead")}
corpse.armor_picture_mapping = {}
corpse.icon = character.icon
corpse.icon_size = 64

-- Wildlife keeps out of the water: its one collision layer goes on every tile a person can't
-- walk on. Nothing else has that layer, so nothing else is affected (prototypes/wildlife.lua).
for _, tile in pairs(data.raw.tile) do
  local mask = tile.collision_mask
  if mask and mask.layers and mask.layers.player then
    mask.layers.gr_wildlife = true
  end
end

-- The map. Gold Rush's North America has no ore but what is laid on claims and parcels, no lakes
-- but those on the map, and no biters (scripts/world.lua). They are switched off in Nauvis's own
-- map settings, so that the map generator never makes them, instead of making them in every
-- chunk for the script to take away again. A new game's settings say so from the start, and the
-- map preview shows the country as it will be. (W.init switches the same off again, in case they
-- were set otherwise for a game.) Other planets are left as they are.
local nauvis = data.raw.planet and data.raw.planet.nauvis
local controls = nauvis and nauvis.map_gen_settings and nauvis.map_gen_settings.autoplace_controls
if controls then
  for _, name in ipairs({"iron-ore", "copper-ore", "coal", "stone", "uranium-ore", "crude-oil", "enemy-base", "water"}) do
    if controls[name] then controls[name].size = 0 end
  end
end

-- The main menu shows Gold Rush scenes in place of the base game's (prototypes/menu.lua).
require("prototypes.menu")

-- The rail signals and the train stop are redrawn last, so that every one in the game gets the
-- western pictures (prototypes/signals.lua).
require("prototypes.signals")

-- The pipes and the pump are redrawn last for the same reason (prototypes/water.lua).
require("prototypes.water")
