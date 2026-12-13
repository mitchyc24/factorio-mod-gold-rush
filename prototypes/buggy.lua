-- The horse and buggy: what a newcomer gets about in, and carries a little in. It is the base
-- game's car with the engine taken out: it needs no fuel, carries a few stacks (C.BUGGY.slots),
-- has no gun, and is slower than any train. The pictures are drawn by art/make_buggy.py.
local C = require("scripts.config")
local art = require("graphics.buggy")
local B = C.BUGGY

local function sheet(def, shadow)
  local stripes = {}
  for _, file in ipairs(def.filenames) do
    stripes[#stripes + 1] = {filename = file, width_in_frames = def.line_length, height_in_frames = def.lines_per_file}
  end
  return {
    priority = "low", width = def.width, height = def.height, frame_count = 1, direction_count = def.direction_count,
    shift = def.shift, scale = def.scale, stripes = stripes, draw_as_shadow = shadow or nil,
  }
end

local buggy = table.deepcopy(data.raw.car.car)
buggy.name = B.name
buggy.icon = "__GoldRush__/graphics/icons/buggy.png"
buggy.icon_size = 64
buggy.icons = nil
buggy.minable = {mining_time = 0.4, result = B.name}
buggy.max_health = 200
buggy.corpse = nil
buggy.dying_explosion = nil
buggy.collision_box = {{-0.4, -1.3}, {0.4, 1.15}}
buggy.selection_box = {{-0.5, -1.9}, {0.5, 1.2}}
buggy.energy_source = {type = "void"}
buggy.consumption = B.power
buggy.effectivity = 1
buggy.weight = B.weight
buggy.friction_force = B.friction
buggy.braking_force = (60 * 1000) / 60
buggy.rotation_speed = 0.012
buggy.inventory_size = B.slots
buggy.guns = nil
buggy.turret_animation = nil
buggy.turret_rotation_speed = nil
buggy.light = nil
buggy.light_animation = nil
buggy.animation = {layers = {sheet(art["buggy"]), sheet(art["buggy-shadow"], true)}}
buggy.water_reflection = nil
buggy.sound_no_fuel = nil
buggy.stop_trigger = nil
buggy.working_sound = nil
buggy.open_sound = nil
buggy.close_sound = nil
buggy.equipment_grid = nil
buggy.factoriopedia_simulation = nil
buggy.minimap_representation = nil
buggy.selected_minimap_representation = nil
data:extend({buggy})

local item = table.deepcopy(data.raw["item-with-entity-data"]["car"])
item.name = B.name
item.icon = "__GoldRush__/graphics/icons/buggy.png"
item.icon_size = 64
item.icons = nil
item.place_result = B.name
item.stack_size = 1
item.order = "a[buggy]"
data:extend({item})
