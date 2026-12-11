-- The station every town is built inside: a one-way loop of track around the town square.
--
-- Four straight lines form a "#". Their middles are the sides of the loop, joined at the corners
-- by curves. Each line carries on straight past both corners to the edge of the station: one
-- end is a way in, the other a way out.
--
-- Beside each of those eight ends runs a second track that goes the other way, four tiles
-- nearer the middle of its face, and joins or leaves the loop by a curve of its own. So every
-- face of the town has two ports, each a way in and a way out side by side, and a company whose
-- line reaches any one port can get its trains in and out again.
--
--             a    b                     c    d
--             |    |                     |    |
--             |    '---.           .-----'    |
--    e  ------+---------+---------+-----------+------ g      the north line; its middle is
--    f  ---.  |                               |  .--- h      the north side of the loop
--           '-+                               +-'
--             |                               |
--
-- (The north-west and north-east corners of a town: the two ports of its north face, a-b and
-- c-d, and one of the two on its west face, e-f, and on its east, g-h. The other faces are the
-- same, turned.)
--
-- Which way the trains run is a matter of signals alone; the rails are the same. Where they
-- keep to the right, as in every new game, the loop runs counter-clockwise: b, d, f and g are
-- ways in, a, c, e and h ways out, and a train coming to the town finds its way in on the
-- right-hand track. A station of a game begun before there were ports runs clockwise, and
-- there the trains keep to the left: every way in above is a way out, and the other way
-- about. (W.turn_stations turns a game's stations round.) In this file a side's "ahead" and
-- "behind", and all the distances along it, are reckoned clockwise: `clockwise` is passed
-- wherever the way the trains run makes a difference.
--
-- Signals make the whole inside a single block, so only one train is ever in town. Each way in
-- has a waiting bay, a block of its own long enough for a train, so that a train waiting its
-- turn doesn't stand on the track the train inside needs to leave by. Each way out has the
-- same: a train that has left the loop but can't yet get on to its company's line stands there,
-- and the town is free for the next. The platform is in the middle of the south side, past the
-- way in that joins there and short of the way out that leaves.
local C = require("scripts.config")
local St = {}

local D = defines.direction
local CD = defines.rail_connection_direction
local RD = defines.rail_direction

-- Sides in clockwise order. u is the direction of travel, l points from the centre to the side.
local SIDES = {
  {heading = D.east, ux = 1, uy = 0, lx = 0, ly = -1},    -- north side
  {heading = D.south, ux = 0, uy = 1, lx = 1, ly = 0},    -- east side
  {heading = D.west, ux = -1, uy = 0, lx = 0, ly = 1},    -- south side
  {heading = D.north, ux = 0, uy = -1, lx = -1, ly = 0},  -- west side
}
local RAILS = {"straight-rail", "curved-rail-a", "curved-rail-b", "half-diagonal-rail"}

local function protect(e)
  e.minable_flag = false
  e.destructible = false
end

-- The end of a rail that points the given way, if it has one.
local function rail_end(rail, heading)
  for _, d in pairs({RD.front, RD.back}) do
    local re = rail.get_rail_end(d)
    if re.location.direction == heading then return re end
  end
end

local function end_at(surf, x, y, heading)
  for _, rail in pairs(surf.find_entities_filtered{type = "straight-rail", position = {x, y}}) do
    local re = rail_end(rail, heading)
    if re then return re end
  end
  error("Gold Rush: no rail at " .. x .. "," .. y)
end

-- Lay one more piece of track from a rail end: turn is -1 (left), 0 (straight) or 1 (right).
local function extend(surf, re, turn, force)
  local cur = re.location.direction
  for _, x in pairs(re.get_rail_extensions("rail")) do
    if (x.goal.direction - cur) % 16 == turn % 16 then
      local e = surf.create_entity{name = x.name, position = x.position, direction = x.direction, force = force}
      if not e then error("Gold Rush: could not lay " .. x.name .. " at " .. x.position.x .. "," .. x.position.y) end
      re.move_forward(turn == 0 and CD.straight or (turn < 0 and CD.left or CD.right))
      return e
    end
  end
  error("Gold Rush: no way to extend the track")
end
St.extend = extend
St.rail_end = rail_end

-- Move a rail end along track that is there: turn is -1 (left), 0 (straight) or 1 (right).
local function walk(re, turn, n)
  for _ = 1, n do
    if not re.move_forward(turn == 0 and CD.straight or (turn < 0 and CD.left or CD.right)) then
      error("Gold Rush: a piece of station track is missing")
    end
  end
end

-- The signal where two blocks meet. `re` is a rail end there that points clockwise round the
-- station: its signal for trains going that way stands on one side of the track, the one for
-- trains going the other way on the other. Whichever is wanted is put up if it isn't there,
-- and the other taken down if it is. Returns the signal if one was put up.
local function signal(surf, re, clockwise)
  local with, against = re.out_signal_location, re.in_signal_location
  local want, other = clockwise and with or against, clockwise and against or with
  for _, e in pairs(surf.find_entities_filtered{name = "rail-signal", force = "neutral", position = other.position}) do e.destroy() end
  if surf.find_entities_filtered{name = "rail-signal", force = "neutral", position = want.position, limit = 1}[1] then return nil end
  local s = surf.create_entity{name = "rail-signal", position = want.position, direction = want.direction, force = "neutral"}
  if not s then error("Gold Rush: could not place a signal") end
  protect(s)
  return s
end

local function side_point(centre, s, k)
  return centre.x + s.lx * C.STATION.half + s.ux * k, centre.y + s.ly * C.STATION.half + s.uy * k
end

-- A place by the station: k tiles along a side from its middle, the way trains run, and `out`
-- tiles from the town centre across it.
local function place(centre, s, k, out)
  return centre.x + s.lx * out + s.ux * k, centre.y + s.ly * out + s.uy * k
end

-- Distances in tiles: along a line from its middle, or out from the town centre.
local function short_end() return C.STATION.half + 2 * C.STATION.tip end        -- centre of the last rail of a line's short end, before it is carried on
local function way_in_end() return C.STATION.half + 6 + C.STATION.bay end       -- centre of the outermost rail of every way in and out
local function quarter() return C.STATION.half - C.STATION.side end              -- a quarter turn takes this much room each way
local function turnout() return C.STATION.side - C.STATION.lane end              -- the second ways join and leave a side this far from its middle
local function lane() return C.STATION.half - C.STATION.lane end                 -- and run out to the edge this far along it

-- The way across a side towards the town.
local function inward(i) return SIDES[i % 4 + 1].heading end

local function town_rail(surf, x, y)
  return surf.find_entities_filtered{type = "straight-rail", position = {x, y}, force = "neutral", limit = 1}[1]
end

local function protected_stop(surf, position, direction, force, name)
  local stop = surf.create_entity{name = "train-stop", position = position, direction = direction, force = force}
  if stop then
    stop.backer_name = name
    protect(stop)
  end
  return stop
end

-- The pieces a station is made of ----------------------------------------------------------------
-- Each lays track for one side of the town and adds what it made to `made`.

local function straight(surf, x, y, upright, made)
  local e = surf.create_entity{name = "straight-rail", position = {x, y}, direction = upright and D.north or D.east, force = "neutral"}
  if not e then error("Gold Rush: could not lay station track at " .. x .. "," .. y) end
  made[#made + 1] = e
  return e
end

local function run(surf, re, turn, n, made)
  for _ = 1, n do made[#made + 1] = extend(surf, re, turn, "neutral") end
end

local function signals(surf, points, clockwise, made)
  for _, re in ipairs(points) do
    local e = signal(surf, re, clockwise)
    if e and made then made[#made + 1] = e end
  end
end

-- The line a side of the loop is the middle of: the side itself, 56 tiles of track behind it
-- and a short end ahead of it, past the far corner.
local function line(surf, centre, i, made)
  local s = SIDES[i]
  for k = -way_in_end(), short_end(), 2 do
    local x, y = side_point(centre, s, k)
    straight(surf, x, y, s.ux == 0, made)
  end
end

-- The corner: a curve from the end of this side round to the start of the next.
local function corner(surf, centre, i, made)
  local s = SIDES[i]
  local x, y = side_point(centre, s, C.STATION.side - 1)
  run(surf, end_at(surf, x, y, s.heading), 1, 4, made)
end

-- Where blocks meet on a side's line: at the far end of the long track behind the side, where
-- that track meets the loop, and where the loop ends past the far crossing ahead.
local function line_points(surf, centre, i)
  local s, a, out = SIDES[i], C.STATION.half, {}
  for _, k in ipairs({-way_in_end(), -(a + 4), a + 2}) do
    local x, y = side_point(centre, s, k)
    out[#out + 1] = end_at(surf, x, y, s.heading)
  end
  return out
end

-- How many straight rails a second way has between its curve and the edge of the station.
local function lane_rails() return (way_in_end() - (C.STATION.half + quarter()) - 1) / 2 + 1 end

-- The pieces that make ports of a station's eight rail ends. Each side of the loop has three:
--   "run"   its line's short end carried on to the edge of the station, as long as the other;
--   "fore"  the second way ahead of its middle: off the side by a curve to the left, and
--           straight out to the edge beside the next side's line;
--   "aft"   the second way behind its middle, the same the other way round.
-- A piece has `lay`, which lays its rails, and `points`, the rail ends where its blocks meet:
-- one rail in from its mouth at the edge of the station, and for a second way half way round
-- its curve, which is where the loop ends.
local PIECES = {
  run = {
    lay = function(surf, centre, i, made)
      local s = SIDES[i]
      for k = short_end() + 2, way_in_end(), 2 do
        local x, y = side_point(centre, s, k)
        straight(surf, x, y, s.ux == 0, made)
      end
    end,
    points = function(surf, centre, i)
      local s = SIDES[i]
      local x, y = side_point(centre, s, way_in_end() - 2)
      return {end_at(surf, x, y, s.heading)}
    end,
  },
  fore = {
    lay = function(surf, centre, i, made)
      local s = SIDES[i]
      local x, y = side_point(centre, s, turnout() - 1)
      local re = end_at(surf, x, y, s.heading)
      run(surf, re, -1, 4, made)
      run(surf, re, 0, lane_rails(), made)
    end,
    points = function(surf, centre, i)
      local s = SIDES[i]
      local x, y = side_point(centre, s, turnout() - 1)
      local re = end_at(surf, x, y, s.heading)
      walk(re, -1, 2)
      local half_way = re.make_copy()
      walk(re, -1, 2)
      walk(re, 0, lane_rails() - 1)
      return {half_way, re}
    end,
  },
  aft = {
    lay = function(surf, centre, i, made)
      local s = SIDES[i]
      local x, y = place(centre, s, -lane(), way_in_end())
      local re = rail_end(straight(surf, x, y, s.ux ~= 0, made), inward(i))
      run(surf, re, 0, lane_rails() - 1, made)
      run(surf, re, -1, 4, made)
    end,
    points = function(surf, centre, i)
      local s = SIDES[i]
      local x, y = place(centre, s, -lane(), way_in_end())
      local re = end_at(surf, x, y, inward(i))
      local mouth = re.make_copy()
      walk(re, 0, lane_rails() - 1)
      walk(re, -1, 2)
      return {mouth, re}
    end,
  },
}
local KINDS = {"run", "fore", "aft"}

-- Where the platform's stop stands and the way it faces: beside the middle of the south side,
-- a little further on than the middle for the trains, and to their right. In a station that
-- runs clockwise that is the town's side of the track; in one that runs counter-clockwise, the
-- other.
local function platform_place(centre, clockwise)
  local south = SIDES[3]
  local way = clockwise and 1 or -1
  local x, y = side_point(centre, south, C.STATION.platform * way)
  return {x - south.lx * 2 * way, y - south.ly * 2 * way}, clockwise and south.heading or SIDES[1].heading
end

local function protect_all(surf, centre)
  local reach = way_in_end() + 2
  for _, e in pairs(surf.find_entities_filtered{type = RAILS, force = "neutral",
    area = {{centre.x - reach, centre.y - reach}, {centre.x + reach, centre.y + reach}}}) do
    protect(e)
  end
end

-- Build the heart of the station around a town centre (odd coordinates): the loop, the four
-- lines and the platform. Returns the platform stop. The ports are added afterwards
-- (St.add_ports), when every town's loop is down.
function St.build(surf, centre, name, clockwise)
  local made = {}
  for i = 1, 4 do line(surf, centre, i, made) end
  for i = 1, 4 do
    corner(surf, centre, i, made)
    signals(surf, line_points(surf, centre, i), clockwise)
  end
  local position, direction = platform_place(centre, clockwise)
  local stop = protected_stop(surf, position, direction, "neutral", name)
  protect_all(surf, centre)
  return stop
end

-- The ports ----------------------------------------------------------------------------------------
-- The pieces that turn a station's eight rail ends into eight ports are added one at a time,
-- and only where the ground is free: two towns can stand too close for both to have every
-- port, and in a game begun with an older version a company may have built where one would go.

-- The ground a piece stands on beyond the town square, as areas. A track and the signals
-- beside it take up just under two tiles either side of its middle.
local function piece_ground(centre, i, kind)
  local s = SIDES[i]
  local edge, far, w = C.TOWN_HALF, way_in_end() + 4, 1.9
  local function box(k1, k2, o1, o2)
    local x1, y1 = place(centre, s, k1, o1)
    local x2, y2 = place(centre, s, k2, o2)
    return {{math.min(x1, x2), math.min(y1, y2)}, {math.max(x1, x2), math.max(y1, y2)}}
  end
  if kind == "run" then return {box(edge, far, C.STATION.half - w, C.STATION.half + w)} end
  local sign = (kind == "fore") and 1 or -1
  return {
    box(sign * (lane() - w), sign * (lane() + w), edge, far),                               -- the straight
    box(sign * (turnout() - w), sign * (lane() + w), edge, C.STATION.half + quarter() + w),   -- as much of the curve as is out of town
  }
end

-- Is the piece there?
local function piece_built(surf, centre, i, kind)
  local s = SIDES[i]
  local x, y
  if kind == "run" then
    x, y = side_point(centre, s, way_in_end())
  else
    x, y = place(centre, s, (kind == "fore") and lane() or -lane(), way_in_end())
  end
  return town_rail(surf, x, y) ~= nil
end

-- Which pieces a station has, as {run = {...}, fore = {...}, aft = {...}}, each with a true or
-- false for every side. Kept with the town (town.ports), for the town limits.
function St.ports(surf, centre)
  local out = {}
  for _, kind in ipairs(KINDS) do
    out[kind] = {}
    for i = 1, 4 do out[kind][i] = piece_built(surf, centre, i, kind) end
  end
  return out
end

-- Add whatever pieces a station lacks. `taken(areas)` says why a piece's ground can't be built
-- on: nil when it can, "never" when it never will be, anything else when it might be one day.
-- `clear(areas)` makes the ground ready. Returns how many pieces were laid, and how many might
-- be one day.
function St.add_ports(surf, centre, clockwise, taken, clear)
  local laid, left = 0, 0
  for i = 1, 4 do
    for _, kind in ipairs(KINDS) do
      if not piece_built(surf, centre, i, kind) then
        local ground = piece_ground(centre, i, kind)
        local why = taken(ground)
        if not why then
          clear(ground)
          local piece, made = PIECES[kind], {}
          local ok = pcall(function()
            piece.lay(surf, centre, i, made)
            signals(surf, piece.points(surf, centre, i), clockwise, made)
          end)
          if ok then
            laid = laid + 1
          else
            -- Nothing is left half laid.
            for _, e in ipairs(made) do
              if e.valid then e.destroy() end
            end
            why = "failed"
          end
        end
        if why and why ~= "never" then left = left + 1 end
      end
    end
  end
  protect_all(surf, centre)
  return laid, left
end

-- Set every signal of a station for trains that run this way round it.
function St.signal(surf, centre, clockwise)
  for i = 1, 4 do
    signals(surf, line_points(surf, centre, i), clockwise)
    for _, kind in ipairs(KINDS) do
      if piece_built(surf, centre, i, kind) then signals(surf, PIECES[kind].points(surf, centre, i), clockwise) end
    end
  end
end

-- Put the platform where this version has it, for trains that run this way round. Returns the
-- stop, and the number the old one had if there was one and it has been taken away.
function St.move_platform(surf, centre, name, old, clockwise)
  local position, direction = platform_place(centre, clockwise)
  if old and not old.valid then old = nil end
  if old and math.abs(old.position.x - position[1]) < 0.5 and math.abs(old.position.y - position[2]) < 0.5 then
    return old, nil
  end
  local stop = protected_stop(surf, position, direction, "neutral", name)
  if not stop then return old, nil end
  local number = old and old.unit_number
  if old then old.destroy() end
  return stop, number
end

-- A company's name board at a town. The station list in a train's window only shows stops of
-- the player's own company, so every company gets a stop of its own at every town, named after
-- it. The board is a station nobody can see or touch (gr-name-board in data.lua), in the middle
-- of the town where no track is; a stop beside the loop would count against every route through
-- the town. No train can reach it; its only job is to put the town's name in the list. Trains
-- sent to that name go to the platform. Returns the board, and whether it was already there.
function St.add_company_stop(surf, centre, name, force)
  local old = surf.find_entities_filtered{name = "gr-name-board", force = force, position = centre, radius = 1}[1]
  if old then return old, true end
  local stop = surf.create_entity{name = "gr-name-board", position = centre, direction = D.north, force = force}
  if stop then
    stop.backer_name = name
    protect(stop)
  end
  return stop, false
end

-- What towns had before the boards went out of sight: nine rails that joined nothing in the
-- north of the square, and the companies' stops beside them. Takes them away.
function St.remove_old_boards(surf, centre)
  local n = C.STATION.side
  local area = {{centre.x - n - 2, centre.y - 19.5}, {centre.x + n + 2, centre.y - 12.5}}
  local stops = {}
  for _, e in pairs(surf.find_entities_filtered{name = "train-stop", area = area}) do
    stops[#stops + 1] = e.unit_number
    e.destroy()
  end
  for _, e in pairs(surf.find_entities_filtered{type = "straight-rail", force = "neutral", area = area}) do
    if math.abs(e.position.y - (centre.y - 16)) < 0.5 then e.destroy() end
  end
  return stops
end

-- Is this position inside the loop, where a train holds the town's one block?
function St.inside(centre, position)
  local r = C.STATION.half + 1.5
  return math.abs(position.x - centre.x) <= r and math.abs(position.y - centre.y) <= r
end

-- Town limits: the square around the loop, the long ends of its four lines, and whatever
-- pieces of ports the town has (town.ports; a town of an older game has none until they are laid).
function St.in_limits(town, position)
  local dx, dy = position.x - town.position.x, position.y - town.position.y
  local half = C.TOWN_HALF
  if math.abs(dx) < half and math.abs(dy) < half then return true end
  local a, far, w = C.STATION.half, way_in_end() + 1.5, 2.5
  local ports = town.ports
  for i, s in ipairs(SIDES) do
    local k, out = dx * s.ux + dy * s.uy, dx * s.lx + dy * s.ly
    -- the side's own line: the long track behind it, and ahead of it if that runs on to the edge
    if math.abs(out - a) < w then
      if k <= -half and k > -far then return true end
      if ports and ports.run[i] and k >= half and k < far then return true end
    end
    -- its second ways: the straight of each, and the ground its curve crosses
    if ports and out >= half and out < far then
      local bend = out < a + quarter() + w
      if ports.fore[i] and (math.abs(k - lane()) < w or (bend and k > turnout() - w and k < lane())) then return true end
      if ports.aft[i] and (math.abs(k + lane()) < w or (bend and k < w - turnout() and k > -lane())) then return true end
    end
  end
  return false
end

-- The ground under the long ends of the four lines, as areas to clear and fill.
function St.bay_areas(centre)
  local out = {}
  for _, s in ipairs(SIDES) do
    local x1, y1 = side_point(centre, s, -(way_in_end() + 1))
    local x2, y2 = side_point(centre, s, -math.floor(C.TOWN_HALF))
    out[#out + 1] = {{math.min(x1, x2) - 3, math.min(y1, y2) - 3}, {math.max(x1, x2) + 3, math.max(y1, y2) + 3}}
  end
  return out
end

-- All the ground a station's ports may come to stand on, bays included, as areas: on each
-- face, at each end, two tracks and a curve, with `pad` tiles to either side of a track.
function St.port_areas(centre, pad)
  local out = {}
  local near, far = math.floor(C.TOWN_HALF) - pad, way_in_end() + 1.5
  local function box(s, k1, k2, o1, o2)
    local x1, y1 = place(centre, s, k1, o1)
    local x2, y2 = place(centre, s, k2, o2)
    out[#out + 1] = {{math.min(x1, x2), math.min(y1, y2)}, {math.max(x1, x2), math.max(y1, y2)}}
  end
  for _, s in ipairs(SIDES) do
    for _, sign in ipairs({-1, 1}) do
      box(s, sign * (lane() - pad), sign * (C.STATION.half + pad), near, far)
      box(s, sign * (turnout() - pad), sign * (lane() - pad), near, C.STATION.half + quarter() + pad)
    end
  end
  return out
end

-- Does a square of this half-width at this position come within margin of the town's land:
-- the square, the waiting bays, or the ground its ports stand on or may come to? (Claims and
-- parcels are kept clear of it.) The ports are given less room than the rest, C.STATION.clear,
-- or the nearest towns' would push the first claims out of the gold field.
function St.touches(centre, position, half, margin)
  local function overlaps(area, gap)
    local reach = half + gap
    return position.x + reach > area[1][1] and position.x - reach < area[2][1] and position.y + reach > area[1][2] and position.y - reach < area[2][2]
  end
  local t = C.TOWN_HALF
  if overlaps({{centre.x - t, centre.y - t}, {centre.x + t, centre.y + t}}, margin) then return true end
  for _, area in ipairs(St.bay_areas(centre)) do
    if overlaps(area, margin) then return true end
  end
  for _, area in ipairs(St.port_areas(centre, 2.5)) do
    if overlaps(area, math.min(margin, C.STATION.clear)) then return true end
  end
  return false
end

-- How far the station reaches from the town centre.
function St.reach() return way_in_end() + 2 end

-- The outermost rail of every way out and of every way in, for those that are there. (A
-- station of an older game may lack some, and four of its lines' ends may be short.)
function St.ends(surf, centre, clockwise)
  local ahead, behind = {}, {}     -- where a clockwise station's trains leave, and where they come in
  for _, s in ipairs(SIDES) do
    local x, y = side_point(centre, s, way_in_end())
    local far = town_rail(surf, x, y)
    if not far then
      x, y = side_point(centre, s, short_end())
      far = town_rail(surf, x, y)
    end
    ahead[#ahead + 1] = far
    x, y = place(centre, s, lane(), way_in_end())
    ahead[#ahead + 1] = town_rail(surf, x, y)
    x, y = side_point(centre, s, -way_in_end())
    behind[#behind + 1] = town_rail(surf, x, y)
    x, y = place(centre, s, -lane(), way_in_end())
    behind[#behind + 1] = town_rail(surf, x, y)
  end
  if clockwise then return ahead, behind end
  return behind, ahead
end

-- Look for company track that joins a way out of town to a way in with no signal between: a
-- train waiting to get in would then stand in the way of the train trying to leave. Takes the
-- station's rail ends (St.ends) and returns the set of companies with track at those involved.
function St.find_jams(surf, outs, ins)
  local forces = {}
  local function owners(rail)
    for _, e in pairs(surf.find_entities_filtered{type = RAILS, position = rail.position, radius = 5}) do
      if e.force.name ~= "neutral" then forces[e.force.index] = true end
    end
  end
  for _, o in pairs(outs) do
    for _, i in pairs(ins) do
      if o.is_rail_in_same_rail_block_as(i) then
        owners(o); owners(i)
      end
    end
  end
  return forces
end

return St
