-- Reads the mod's own Lua tables and prints them as JSON, for tools/make_docs.py.
-- Usage (from the mod's folder): luajit tools/docs/dump.lua config | plans | graphics | map
-- Nothing here is loaded by the game.
package.path = "./?.lua;" .. package.path

local function is_array(t)
  local n = #t
  if n == 0 then return next(t) == nil end
  local count = 0
  for _ in pairs(t) do count = count + 1 end
  return count == n
end

local function quote(s)
  return '"' .. s:gsub('[%c"\\]', function(c)
    if c == '"' then return '\\"' elseif c == "\\" then return "\\\\" elseif c == "\n" then return "\\n" end
    return string.format("\\u%04x", c:byte())
  end) .. '"'
end

local out = {}
local function emit(v)
  local kind = type(v)
  if kind == "table" then
    if is_array(v) then
      out[#out + 1] = "["
      for i = 1, #v do
        if i > 1 then out[#out + 1] = "," end
        emit(v[i])
      end
      out[#out + 1] = "]"
    else
      local keys = {}
      for k in pairs(v) do keys[#keys + 1] = k end
      table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
      out[#out + 1] = "{"
      for i, k in ipairs(keys) do
        if i > 1 then out[#out + 1] = "," end
        out[#out + 1] = quote(tostring(k)) .. ":"
        emit(v[k])
      end
      out[#out + 1] = "}"
    end
  elseif kind == "number" then
    if v ~= v or v == math.huge or v == -math.huge then out[#out + 1] = "null"
    elseif v == math.floor(v) and math.abs(v) < 1e15 then out[#out + 1] = string.format("%d", v)
    else out[#out + 1] = string.format("%.14g", v) end
  elseif kind == "string" then out[#out + 1] = quote(v)
  elseif kind == "boolean" then out[#out + 1] = tostring(v)
  else out[#out + 1] = "null" end
end

local what = arg[1]
local result
if what == "config" then
  local C = require("scripts.config")
  local Geo = require("scripts.geo")
  -- The lookups by id repeat the lists.
  C.TOWN_BY_ID, C.PARCEL_BY_ID, C.STORE_ITEM_SET = nil, nil, nil
  for _, t in ipairs(C.TOWNS) do t.tile = Geo.tile(t.lat, t.lon) end
  for _, p in ipairs(C.PARCELS) do p.tile = Geo.tile(p.lat, p.lon) end
  result = C
elseif what == "plans" then
  result = require("scripts.townplans")
elseif what == "graphics" then
  result = {
    sprites = require("graphics.sprites"),
    towns = require("graphics.towns"),
    rolling = require("graphics.rolling-stock"),
    character = require("graphics.character"),
    scenery = require("graphics.scenery"),
    wildlife = require("graphics.wildlife"),
  }
elseif what == "map" then
  local M = require("scripts.mapdata")
  result = {x0 = M.x0, y0 = M.y0, width = M.width, height = M.height, land = M.land,
    mountain_cell = M.mountain_cell, mountains = M.mountains}
else
  io.stderr:write("usage: luajit tools/docs/dump.lua config|plans|graphics|map\n")
  os.exit(2)
end
emit(result)
io.write(table.concat(out), "\n")
