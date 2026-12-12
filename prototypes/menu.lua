-- The main menu: Gold Rush scenes in place of the base game's factories.
-- The scenes themselves are in prototypes/menu_scenes.lua.
local scenes = require("__GoldRush__.prototypes.menu_scenes")

local menu = data.raw["utility-constants"]["default"]
menu.main_menu_simulations = {}
for name, init in pairs(scenes) do
  -- The map starts as the plain checkerboard, which is quick to make; the init paves over all of it in view.
  menu.main_menu_simulations[name] = {init = init, length = 60 * 40}
end
