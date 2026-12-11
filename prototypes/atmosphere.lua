-- The look of the light and the sound of the country. Nothing here changes how the game plays.
-- The colour tables are drawn by art/make_luts.py and the sounds are made by art/make_sound.py.

-- Light ----------------------------------------------------------------------------------------
-- The game runs every pixel of the world through a colour table and blends between tables as
-- the day goes round: 0 is noon, the sun is down from 0.45 to 0.55. The base game leaves the
-- day as it is and turns the night blue. Here the day is dry and sunlit, dusk is amber, the
-- night is as dark as it was, and dawn is rose.
local function lut(name) return "__GoldRush__/graphics/lut/" .. name .. ".png" end
local day_and_night = {
  {0.00, lut("day")},
  {0.20, lut("day")},
  {0.33, lut("dusk")},
  {0.45, lut("night")},
  {0.55, lut("night")},
  {0.67, lut("dawn")},
  {0.80, lut("day")},
}
data.raw["utility-constants"]["default"].daytime_color_lookup = day_and_night
local nauvis = data.raw.planet and data.raw.planet.nauvis
if nauvis then
  nauvis.surface_render_parameters = nauvis.surface_render_parameters or {}
  nauvis.surface_render_parameters.day_night_cycle_color_lookup = table.deepcopy(day_and_night)
end

-- Sound ----------------------------------------------------------------------------------------
local function ogg(name) return "__GoldRush__/sound/" .. name .. ".ogg" end
local function several(name, n, volume)
  local out = {}
  for i = 1, n do out[i] = {filename = ogg(name .. "-" .. i), volume = volume} end
  return out
end

-- Played by scripts/wildlife.lua and scripts/scenery.lua.
data:extend({
  {type = "sound", name = "gr-whistle", category = "environment", variations = several("whistle", 2, 0.55),
    aggregation = {max_count = 2, remove = true, count_already_playing = true}},
  {type = "sound", name = "gr-bell", category = "environment", filename = ogg("bell"), volume = 0.6,
    aggregation = {max_count = 1, remove = true, count_already_playing = true}},
  {type = "sound", name = "gr-crickets", category = "world-ambient", filename = ogg("crickets"), volume = 0.30},
  {type = "sound", name = "gr-coyote", category = "world-ambient", variations = several("coyote", 2, 0.22),
    aggregation = {max_count = 1, remove = true, count_already_playing = true}},
  {type = "sound", name = "gr-hawk", category = "world-ambient", filename = ogg("hawk"), volume = 0.30,
    aggregation = {max_count = 1, remove = true, count_already_playing = true}},
})

-- The engines are steam engines: exhaust beats that quicken as the engine works, and a
-- simmering boiler with the air pump knocking when it stands. The wheels on the rails are the
-- base game's.
for _, engine in pairs(data.raw.locomotive) do
  local ws = engine.working_sound
  if ws and ws.main_sounds and ws.main_sounds[1] and ws.main_sounds[2] then
    local drive, idle = ws.main_sounds[1], ws.main_sounds[2]
    drive.sound.filename = ogg("chuff")
    drive.sound.volume = 0.55
    drive.match_speed_to_activity = true
    drive.activity_to_speed_modifiers = {multiplier = 1.2, offset = 0.55, minimum = 0.6, maximum = 1.75}
    idle.sound.filename = ogg("steam-idle")
    idle.sound.volume = 0.30
  end
end

-- The towns: a piano in the saloon, the sounder in the telegraph office.
local function plays(name, sound, volume, reach)
  local e = data.raw["simple-entity-with-owner"][name]
  if not e then return end
  e.working_sound = {
    sound = {filename = ogg(sound), volume = volume, audible_distance_modifier = reach},
    max_sounds_per_prototype = 1,
    fade_in_ticks = 30, fade_out_ticks = 60,
  }
end
plays("gr-saloon", "piano", 0.45, 0.5)
plays("gr-telegraph", "telegraph", 0.35, 0.25)

-- A company's works: the axe, the saw and the anvil, while they are working.
local function works(name, sound, volume)
  local e = data.raw["assembling-machine"][name]
  if not e then return end
  e.working_sound = {
    sound = {filename = ogg(sound), volume = volume, audible_distance_modifier = 0.5},
    max_sounds_per_prototype = 2,
    fade_in_ticks = 10, fade_out_ticks = 40,
  }
end
works("gr-logging-camp", "logging", 0.6)
works("gr-sawmill", "sawmill", 0.5)
works("gr-smithy", "smithy", 0.55)
