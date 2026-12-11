-- Map settings. The first two are things to look at that a game can do without; neither changes
-- how it plays. The rest are rules, each with the default the game is meant to be played with.
data:extend({
  {type = "bool-setting", name = "gr-wildlife", setting_type = "runtime-global", default_value = true, order = "a"},
  {type = "bool-setting", name = "gr-telegraph-poles", setting_type = "runtime-global", default_value = true, order = "b"},
  -- The most a water tower's owner may charge another company for a unit of water.
  {type = "double-setting", name = "gr-water-fee-cap", setting_type = "runtime-global", default_value = 0.1,
    minimum_value = 0, maximum_value = 10, order = "c"},
  -- What the game is played for (scripts/goal.lua). With none, it goes on for ever and the
  -- leaderboard is the only score.
  {type = "string-setting", name = "gr-goal", setting_type = "runtime-global", default_value = "none",
    allowed_values = {"none", "fortune", "last-spike", "books-close"}, order = "d"},
  {type = "int-setting", name = "gr-goal-fortune", setting_type = "runtime-global", default_value = 100000,
    minimum_value = 1000, maximum_value = 1000000000, order = "e"},
  {type = "double-setting", name = "gr-goal-hours", setting_type = "runtime-global", default_value = 6,
    minimum_value = 0.25, maximum_value = 1000, order = "f"},
})
