-- North America: where the land, water and mountains are, and where a latitude and longitude
-- fall on the map. One tile is one kilometre. The data comes from art/make_map.py.
local M = require("scripts.mapdata")
local Geo = {}

local P = M.projection
local rad, sin, cos, sqrt, floor = math.rad, math.sin, math.cos, math.sqrt, math.floor

-- Albers equal-area conic, the same as in art/make_map.py.
function Geo.tile(lat, lon)
  local rho = P.radius * sqrt(math.max(0, P.c - 2 * P.n * sin(rad(lat)))) / P.n
  local th = P.n * (rad(lon) - rad(P.lon0))
  local x = rho * sin(th) - P.ox
  local y = -((P.rho0 - rho * cos(th)) - P.oy)
  return {x = floor(x + 0.5), y = floor(y + 0.5)}
end

-- And back again: the latitude and longitude of a tile.
function Geo.latlon(x, y)
  local a, b = x + P.ox, P.rho0 - P.oy + y
  local rho = sqrt(a * a + b * b)
  local th = math.atan2(a, b)
  local s = (P.c - (rho * P.n / P.radius) ^ 2) / (2 * P.n)
  return math.deg(math.asin(math.max(-1, math.min(1, s)))), P.lon0 + math.deg(th / P.n)
end

-- The part of the country a tile lies in, for what grows and grazes there (scripts/scenery.lua,
-- scripts/wildlife.lua). The lines are drawn by latitude and longitude, roughly where the
-- country changes: the Sonoran desert, the canyon lands of the Colorado plateau, the Great
-- Basin, California west of the Sierra, the north-west, the Great Plains, Texas, and the East.
function Geo.region(x, y)
  local lat, lon = Geo.latlon(x, y)
  if lon > -95 then return "east", lat, lon end
  if lon > -108.5 and lat < 34 then return "texas", lat, lon end
  if lon > -105 then return "plains", lat, lon end
  if lat < 35.2 and lon > -117.5 then return "sonora", lat, lon end
  if lon < -119.5 or (lon < -117.5 and lat < 36) then
    return (lat < 42) and "california" or "northwest", lat, lon
  end
  if lat >= 45.5 then return "northwest", lat, lon end
  if lat < 39.5 and lon > -114.5 and lon < -107 then return "canyon", lat, lon end
  if lon > -109 and lat >= 39.5 then return "plains", lat, lon end
  return "basin", lat, lon
end

local function in_runs(row, i)
  if not row then return false end
  for k = 1, #row, 2 do
    if i < row[k] then return false end
    if i < row[k + 1] then return true end
  end
  return false
end

function Geo.is_land(x, y)
  return in_runs(M.land[y - M.y0 + 1], x - M.x0)
end

function Geo.is_mountain(x, y)
  local c = M.mountain_cell
  return in_runs(M.mountains[floor((y - M.y0) / c) + 1], floor((x - M.x0) / c))
end

-- The tables handed to set_tiles are made once and used again. A chunk of sea is 1,024 of them,
-- and making them afresh for every chunk the map generates was most of the work of a chunk.
-- (The game reads them when set_tiles is called and keeps nothing of them.)
local pool = {}
local function tile(n, name, x, y)
  local t = pool[n]
  if t then
    t.name = name
    local p = t.position
    p[1], p[2] = x, y
  else
    t = {name = name, position = {x, y}}
    pool[n] = t
  end
  return t
end

-- Water tiles for one chunk, or nil if the chunk is all land. The list is good until the next
-- call: its entries are used again then.
function Geo.water_tiles(left, top)
  local tiles, n = {}, 0
  local i0 = left - M.x0
  local i1 = i0 + 32
  for y = top, top + 31 do
    local row = M.land[y - M.y0 + 1]
    -- Walk the row's runs of land across the chunk: what lies between them is water. Most of
    -- the map is far from any shore, and there one run reaches right across and nothing is added.
    local i = i0                      -- the first column not yet accounted for
    if row then
      for k = 1, #row, 2 do
        local a, b = row[k], row[k + 1]
        if a >= i1 then break end
        if b > i then
          for c = i, a - 1 do
            n = n + 1
            tiles[n] = tile(n, "water", left + c - i0, y)
          end
          i = b
          if i >= i1 then break end
        end
      end
    end
    for c = i, i1 - 1 do
      n = n + 1
      tiles[n] = tile(n, "water", left + c - i0, y)
    end
  end
  if n == 0 then return nil end
  if n == 1024 then
    for k = 1, n do tiles[k].name = "deepwater" end
  end
  return tiles
end

-- Compass bearing from one tile to another, as one of eight names.
local NAMES = {"N", "NE", "E", "SE", "S", "SW", "W", "NW"}
function Geo.bearing(from, to)
  local a = math.atan2(to.x - from.x, -(to.y - from.y))   -- 0 = north, clockwise
  return NAMES[floor((a / (2 * math.pi)) * 8 + 0.5) % 8 + 1]
end

return Geo
