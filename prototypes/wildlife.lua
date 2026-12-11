-- Wildlife: buffalo on the plains, wild horses in the west, a hawk overhead. They are there to
-- be looked at. They cannot be hurt, hunted, caught or run down, they do not block a person,
-- a building or a train, and they are worth nothing. scripts/wildlife.lua brings a herd onto
-- open range near a player and takes it away again when nobody is near.
-- The pictures are drawn by art/wildlife.py.
local art = require("graphics.wildlife")
local function icon(name) return "__GoldRush__/graphics/icons/" .. name .. ".png" end
local function ogg(name) return "__GoldRush__/sound/" .. name .. ".ogg" end

-- The only thing an animal runs into is water: this layer is put on every tile a person can't
-- walk on (data-final-fixes.lua) and on nothing else, so nothing else in the game is affected.
data:extend({{type = "collision-layer", name = "gr_wildlife"}})

-- tint: the colour of the coat, for the horses, whose pictures are drawn in grey (art/wildlife.py).
local function pictures(key, size, tint)
  local function layer(def, shadow)
    return {
      filename = def.filename, width = def.width, height = def.height,
      frame_count = def.frame_count, direction_count = def.direction_count, line_length = def.line_length,
      shift = {def.shift[1] * size, def.shift[2] * size}, scale = def.scale * size,
      draw_as_shadow = shadow or nil,
      tint = (not shadow) and tint or nil,
    }
  end
  return {layers = {layer(art[key]), layer(art[key .. "-shadow"], true)}}
end

local hooves = {
  variations = {{filename = ogg("hoof-1"), volume = 0.22}, {filename = ogg("hoof-2"), volume = 0.22}, {filename = ogg("hoof-3"), volume = 0.22}},
  aggregation = {max_count = 3, remove = true, count_already_playing = true},
  audible_distance_modifier = 0.45,
}

-- name: what it is called; look: which pictures; size: 1 for a grown animal; voice: its sound;
-- coat: for a horse, which coat's tint its pictures take.
local function animal(name, look, size, graze_speed, run_speed, voice, icon_name, order, coat)
  for _, state in ipairs({"grazing", "running"}) do
    local key = look .. "-" .. state
    local running = state == "running"
    local animation = pictures(key, size, coat and art["horse-" .. coat .. "-tint"])
    data:extend({{
      type = "unit", name = name .. (running and "-running" or ""),
      localised_name = {"entity-name." .. name},
      localised_description = {"entity-description." .. name},
      icon = icon(icon_name), icon_size = 64,
      flags = {"placeable-neutral", "placeable-off-grid", "not-repairable", "not-on-map", "not-in-kill-statistics", "not-flammable",
        "not-blueprintable", "not-deconstructable", "breaths-air"},
      hidden_in_factoriopedia = true,
      subgroup = "creatures", order = "z[gold-rush]-" .. order .. (running and "-b" or "-a"),
      max_health = 1000, healing_per_tick = 1,
      alert_when_damaged = false,
      collision_mask = {layers = {gr_wildlife = true}, not_colliding_with_itself = true},
      collision_box = {{-0.3 * size, -0.3 * size}, {0.3 * size, 0.3 * size}},
      selection_box = {{-0.8 * size, -1.3 * size}, {0.8 * size, 0.5 * size}},
      selection_priority = 1,
      movement_speed = running and run_speed or graze_speed,
      distance_per_frame = art[key .. "-step"] * size,
      rotation_speed = 0.02,
      vision_distance = 8,
      distraction_cooldown = 600,
      min_pursue_time = 0, max_pursue_distance = 1,
      has_belt_immunity = true,
      affected_by_tiles = false,
      -- The game can keep units from crowding each other, but only by working out, every tick,
      -- which others each one is near. A herd is spread out by the script instead: each animal
      -- is sent to a spot of its own (scripts/wildlife.lua).
      ai_settings = {destroy_when_commands_fail = false, allow_try_return_to_spawner = false, do_separation = false, join_attacks = false},
      run_animation = animation,
      -- The game insists that a unit can attack. This one never has anything to attack, and
      -- would do no harm if it did.
      attack_parameters = {
        type = "projectile", ammo_category = "melee", range = 0.5, cooldown = 600,
        ammo_type = {target_type = "entity"},
        animation = animation,
      },
      walking_sound = hooves,
      running_sound_animation_positions = running and {1, 3, 5} or {2, 6},
      working_sound = {
        sound = {variations = {{filename = ogg(voice .. "-1"), volume = 0.3}, {filename = ogg(voice .. "-2"), volume = 0.3}},
          audible_distance_modifier = 0.5},
        probability = 1 / (40 * 60),
        max_sounds_per_prototype = 1,
      },
    }})
  end
end
animal("gr-buffalo", "buffalo", 1, 0.010, 0.135, "grunt", "buffalo", "a")
animal("gr-buffalo-calf", "buffalo", 0.58, 0.012, 0.135, "grunt", "buffalo", "b")
animal("gr-wild-horse", "horse", 1, 0.012, 0.17, "snort", "wild-horse", "c", "bay")
animal("gr-wild-horse-dun", "horse", 1, 0.012, 0.17, "snort", "wild-horse", "d", "dun")
animal("gr-foal", "horse", 0.6, 0.014, 0.17, "snort", "wild-horse", "e", "bay")

-- The hawk: turned and moved by the script as it circles.
local hawk, hawk_shadow = art["hawk"], art["hawk-shadow"]
data:extend({
  {type = "animation", name = "gr-hawk", filename = hawk.filename, width = hawk.width, height = hawk.height,
    frame_count = hawk.frame_count, line_length = hawk.line_length, scale = 0.5, animation_speed = 0.08},
  {type = "sprite", name = "gr-hawk-shadow", filename = hawk_shadow.filename, width = hawk_shadow.width, height = hawk_shadow.height,
    scale = 0.5},
})
