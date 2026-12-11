-- Used only by tools/make_docs.py. When a map is created it writes to the log where the game
-- really put every town and parcel (the mod moves them off water and away from each other), so
-- that the documentation's map shows the game's places and not only the latitudes in config.lua.
script.on_init(function()
  local gr = remote.interfaces["GoldRush"] and remote.call or nil
  if not gr then return end
  local towns = {}
  for _, id in ipairs(remote.call("GoldRush", "list_towns")) do
    local t = remote.call("GoldRush", "get_town", id)
    towns[id] = {x = t.position.x, y = t.position.y}
  end
  local parcels = {}
  for _, p in ipairs(remote.call("GoldRush", "get_parcels")) do
    parcels[p.id] = {x = p.centre.x, y = p.centre.y, half = p.half}
  end
  log("GRDOCS " .. helpers.table_to_json({towns = towns, parcels = parcels}))
end)
