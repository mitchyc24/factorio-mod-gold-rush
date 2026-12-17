-- What the game's lists show. Gold Rush has no research and locks nearly every recipe, and the
-- base game leaves an item out of its selection lists (an inserter's filter, a wagon's slot
-- filter, a train's wait condition) when the only recipes that make it are locked: with Space
-- Age switched on that hid coal, which the game has a locked recipe for. So every item that is
-- part of Gold Rush is flagged to be shown always, and everything that is not part of it (the
-- factory's machines, science, weapons, the items of the expansion) is hidden from the lists
-- and from Factoriopedia: items, the entities they place, fluids and recipes.
--
-- Part of the game: what the towns trade and a depot can deal in (C.STORE_ITEMS), what a
-- newcomer carries, stone, and whatever goes into or comes out of a recipe that is left open.
-- Returns nothing; `allowed` is the set of recipes left open (data-final-fixes.lua).
local C = require("scripts.config")

-- Tools of the game's own interface, which are no part of any factory: left as they are.
local INTERFACE = {
  ["blueprint"] = true, ["blueprint-book"] = true, ["deconstruction-item"] = true, ["upgrade-item"] = true,
  ["copy-paste-tool"] = true, ["selection-tool"] = true,
}
-- The country itself: left as it is.
local NATURE = {["tree"] = true, ["cliff"] = true, ["fish"] = true, ["simple-entity"] = true,
  ["character"] = true, ["character-corpse"] = true}
local FLUIDS = {["water"] = true, ["steam"] = true}

return function(allowed)
  local kept = {stone = true}
  for _, name in ipairs(C.STORE_ITEMS) do kept[name] = true end
  for name in pairs(C.START_ITEMS) do kept[name] = true end
  for name, recipe in pairs(data.raw.recipe) do
    if allowed[name] then
      for _, list in ipairs({recipe.ingredients or {}, recipe.results or {}}) do
        for _, part in ipairs(list) do
          if part.type == "item" then kept[part.name] = true end
        end
      end
    else
      recipe.hidden = true
    end
  end

  local placed = {}   -- the entities that the game's items set down
  for type_name in pairs(defines.prototypes.item) do
    for name, item in pairs(data.raw[type_name] or {}) do
      if kept[name] then
        local flags, shown = item.flags or {}, false
        for _, flag in ipairs(flags) do shown = shown or flag == "always-show" end
        if not shown then flags[#flags + 1] = "always-show" end
        item.flags = flags
        if item.place_result then placed[item.place_result] = true end
        for _, rail in ipairs(item.rails or {}) do placed[rail] = true end
      elseif not INTERFACE[type_name] and name:sub(1, 3) ~= "gr-" then
        item.hidden = true
        item.hidden_in_factoriopedia = true
      end
    end
  end

  local ores = {}
  for _, name in pairs(C.PARCEL_RESOURCE) do ores[name] = true end
  for type_name in pairs(defines.prototypes.entity) do
    if not NATURE[type_name] then
      for name, entity in pairs(data.raw[type_name] or {}) do
        local ours = placed[name] or name:sub(1, 3) == "gr-" or (type_name == "resource" and ores[name])
        if not ours then
          entity.hidden = true
          entity.hidden_in_factoriopedia = true
        end
        -- (The game will not have an entity upgrade to one whose item is hidden.)
        if entity.next_upgrade and not placed[entity.next_upgrade] then entity.next_upgrade = nil end
      end
    end
  end

  for name, fluid in pairs(data.raw.fluid) do
    if not FLUIDS[name] then
      fluid.hidden = true
      fluid.hidden_in_factoriopedia = true
    end
  end
end
