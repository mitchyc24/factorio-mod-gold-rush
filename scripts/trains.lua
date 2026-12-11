-- Whose train is whose, and trains that stand where they are in the way.
--
-- A train belongs to one company: tolls, dues and trading all go by the company of its front
-- car. So cars of two companies are never left coupled together.
--
-- Trains may run over anyone's track, and nothing can stop a train being parked on a rival's
-- line or across it. What the mod can do is make that cost: a train that stands on or across
-- another company's track pays that company demurrage for every second it stays. One that
-- stays too long, there or on a town's track, can be towed to the nearest town's yard.
local C = require("scripts.config")
local E = require("scripts.economy")
local F = require("scripts.companies")
local W = require("scripts.world")
local S = require("scripts.steam")
local T = {}

local RD = defines.rail_direction

function T.init()
  storage.train_was = storage.train_was or {}         -- train id -> its company, schedule and whether it was running
  storage.train_merged = storage.train_merged or {}   -- train id -> what its parts were, for a train made by coupling
  storage.standing = storage.standing or {}           -- train id -> a train standing on another company's track
  storage.yards = storage.yards or {}                 -- company -> town id -> an inventory of towed stock and cargo
  storage.train_auto = nil                            -- (an earlier build's name for train_was)
  -- (An unreleased build kept a yard as a list of names and counts.)
  for _, yards in pairs(storage.yards) do
    for town_id, yard in pairs(yards) do
      if type(yard) == "table" and yard.object_name ~= "LuaInventory" then
        local inv = game.create_inventory(math.max(1, #yard * 4))
        for _, it in ipairs(yard) do
          if prototypes.item[it.name] and prototypes.quality[it.quality or "normal"] then inv.insert(it) end
        end
        yards[town_id] = inv
      end
    end
  end
end

-- What a train is, kept so that it can be put back as it was after a rival couples on to it.
-- The game gives two trains coupled together one schedule and leaves them in manual.
-- It is written down whenever the game says the train has changed: its state, its schedule.
-- Putting a train in a train group, or taking it out, is reported as neither, so the record is
-- also made afresh when a player shuts the train's window (scripts/gui.lua), which is where
-- groups are set. A train grouped by a script is on record once it next starts or stops.
local function remember(train)
  if not train.valid then return end
  local front = train.carriages[1]
  if not front then return end
  storage.train_was[train.id] = {force = front.force.index, auto = not train.manual_mode, schedule = train.schedule, group = train.group}
end
T.remember = remember

function T.on_train_changed_state(e) remember(e.train) end
function T.on_train_schedule_changed(e) remember(e.train) end

local function has_engine(train)
  local l = train.locomotives
  return #l.front_movers + #l.back_movers > 0
end

-- Of two records of one company's trains, the one worth putting back: the train that was
-- running, or failing that the one that had a schedule. (The other is a car just set down.)
local function better(a, b)
  if not a then return b end
  if not b then return a end
  if a.auto ~= b.auto then return a.auto and a or b end
  local function planned(r) return r.schedule ~= nil or (r.group ~= nil and r.group ~= "") end
  if planned(b) and not planned(a) then return b end
  return a
end

local function put_back(train, was)
  if was.group and was.group ~= "" then
    if train.group ~= was.group then train.group = was.group end
  else
    -- A train made by coupling, or a piece parted from it, can be left in a group that was
    -- not its own: a rival's, or another of its company's. It leaves that group first, and the
    -- schedule written is its own. (Factorio 2.1 takes a train out of its group when a script
    -- writes its schedule, and leaves the group's schedule alone; this says so outright.)
    if train.group and train.group ~= "" then train.group = "" end
    train.schedule = was.schedule
  end
  if was.auto and train.manual_mode and has_engine(train) then train.manual_mode = false end
end

-- Coupling and uncoupling make new trains, and the game leaves a new train in manual mode.
-- That is the game's own rule and is left alone for a company's own trains. Two cases are put
-- right: a rival's car or engine coupled on, and a car that is set down against the rules and
-- handed straight back. In both, the train is put back as it was.
-- How long a train has stood in the way is kept by train, and coupling or uncoupling makes a
-- new train. The clock goes with the cars: a new train takes the oldest record of the trains it
-- was made from that is its own company's. (Without this, uncoupling a car and coupling it
-- again would start the clock afresh.) Records met this tick are kept to hand, because parting
-- a rival's car makes the pieces one event at a time.
local function carry_standing(train, old_ids)
  local met = storage.standing_met
  if not met or met.tick ~= game.tick then
    met = {tick = game.tick, recs = {}}
    storage.standing_met = met
  end
  for _, old in pairs(old_ids) do
    local rec = storage.standing[old]
    if rec then met.recs[#met.recs + 1] = rec end
  end
  if not train.valid then return end
  local front = train.carriages[1]
  local fi = front and front.force.index
  local best
  for _, rec in ipairs(met.recs) do
    if rec.payer == fi and (not best or rec.since < best.since) then best = rec end
  end
  if best then
    local copy = {}
    for k, v in pairs(best) do copy[k] = v end
    storage.standing[train.id] = copy
  end
end

function T.on_train_created(e)
  local was, undone = {}, {}   -- by company: its train before this, and before a coupling made this tick
  carry_standing(e.train, {e.old_train_id_1, e.old_train_id_2})
  for _, old in pairs({e.old_train_id_1, e.old_train_id_2}) do
    local rec = storage.train_was[old]
    if rec then was[rec.force] = better(was[rec.force], rec) end
    local merged = storage.train_merged[old]
    if merged and merged.tick == game.tick then
      for fi, r in pairs(merged.was) do undone[fi] = better(undone[fi], r) end
    end
    storage.train_was[old] = nil
    storage.train_merged[old] = nil
  end
  local train = e.train
  if not train.valid then return end
  local carriages = train.carriages
  local cuts = {}
  for i = 1, #carriages - 1 do
    if carriages[i].force ~= carriages[i + 1].force then cuts[#cuts + 1] = {carriages[i], carriages[i + 1]} end
  end
  if #cuts == 0 then
    local fi = carriages[1] and carriages[1].force.index
    if fi and undone[fi] then
      put_back(train, undone[fi])
    elseif next(was) then
      storage.train_merged[train.id] = {tick = game.tick, was = was}
    end
    remember(train)
    return
  end
  for fi, r in pairs(undone) do was[fi] = better(r, was[fi]) end
  -- Cars of two companies: part them, and put each company's train back as it was.
  for _, cut in ipairs(cuts) do
    local a, b = cut[1], cut[2]
    if a.valid and b.valid then
      for _, dir in pairs({RD.front, RD.back}) do
        if a.get_connected_rolling_stock(dir) == b then
          a.disconnect_rolling_stock(dir)
          break
        end
      end
    end
  end
  local seen = {}
  for _, c in ipairs(carriages) do
    if c.valid then
      local piece = c.train
      if not seen[piece.id] then
        seen[piece.id] = true
        local rec = was[c.force.index]
        if rec then put_back(piece, rec) end
        remember(piece)
      end
    end
  end
end

-- Couplings ------------------------------------------------------------------------------------
--
-- The game couples a car to a train when it is set down against it, and a rider can couple and
-- part the car they sit in with a key. The mod adds two ways. A train driven by hand slowly up
-- to an engine or car of its own company couples on to it. And the train window has a switch at
-- every coupling (scripts/gui.lua).
--
-- The game will couple two cars whose centres are up to 8 tiles apart, and then draws them to 7.
-- A train that strikes a car stops with them 5 apart. So a train creeping up is coupled before
-- it touches, and takes the car's weight on without a blow.

local ROLLING = {"locomotive", "cargo-wagon", "fluid-wagon", "artillery-wagon"}
local REACH = 8.05   -- the farthest apart two cars can be coupled, centre to centre

-- How far a place is from a car: along the car, counted towards its front, and to the side.
local function offset(car, position)
  local a = car.orientation * 2 * math.pi
  local dx, dy = position.x - car.position.x, position.y - car.position.y
  return dx * math.sin(a) - dy * math.cos(a), math.abs(dx * math.cos(a) + dy * math.sin(a))
end

-- The end of a car that faces a place.
local function end_towards(car, position)
  return offset(car, position) >= 0 and RD.front or RD.back
end

-- Couple a car at one end to whatever stands there. The game chooses what that is: if `to` is
-- given and it is something else, the coupling is undone. (Cars of two companies are parted
-- again by on_train_created before this returns.) Returns the car coupled to, or nil.
local function join(car, dir, to)
  if car.get_connected_rolling_stock(dir) then return nil end
  if not car.connect_rolling_stock(dir) then return nil end
  local got = car.valid and car.get_connected_rolling_stock(dir) or nil
  if got and to and got ~= to then
    car.disconnect_rolling_stock(dir)
    return nil
  end
  return got
end

-- A train driven slowly up to an engine or car of its own company couples on. Only the end that
-- leads is tried: a train drawing away from a car it has just been parted from would otherwise
-- take it up again. Returns the two cars now coupled, or nil.
function T.bump(train)
  if not (train.valid and train.manual_mode) then return nil end
  local speed = train.speed
  if speed == 0 or math.abs(speed) > C.COUPLE.speed then return nil end
  local lead = speed > 0 and train.front_stock or train.back_stock
  if not lead then return nil end
  local id, near = train.id, false
  for _, e in pairs(lead.surface.find_entities_filtered{type = ROLLING, force = lead.force, position = lead.position, radius = REACH}) do
    if e.train.id ~= id then near = true break end
  end
  if not near then return nil end
  -- A car's own speed is counted towards its own front, whichever way it faces in the train.
  local other = join(lead, lead.speed > 0 and RD.front or RD.back)
  if other then return lead, other end
  return nil
end

-- A car of the same company standing off one end of a car, close enough to couple to.
function T.neighbour(car, dir)
  if car.get_connected_rolling_stock(dir) then return nil end
  local id, best, nearest = car.train.id, nil, nil
  for _, e in pairs(car.surface.find_entities_filtered{type = ROLLING, force = car.force, position = car.position, radius = REACH}) do
    if e.train.id ~= id then
      local along, aside = offset(car, e.position)
      local d = along * along + aside * aside
      -- In line with the car and off the right end of it (a car on the next track is 4 to the
      -- side), within reach, and with its own end this way free.
      if (along >= 0) == (dir == RD.front) and math.abs(along) >= 4 and aside <= 3 and d <= REACH * REACH
        and not e.get_connected_rolling_stock(end_towards(e, car.position)) and (not nearest or d < nearest) then
        best, nearest = e, d
      end
    end
  end
  return best
end

-- A train's cars from the front, as {car = entity}. A car standing close enough to couple on
-- at either end is listed too, marked loose.
function T.consist(train)
  local out = {}
  if not train.valid then return out end
  local cars = train.carriages
  local head, tail = cars[1], cars[#cars]
  if not head then return out end
  local before, after
  if head == tail then
    before, after = T.neighbour(head, RD.front), T.neighbour(head, RD.back)
  else
    for _, dir in pairs({RD.front, RD.back}) do
      if not head.get_connected_rolling_stock(dir) then before = T.neighbour(head, dir) end
      if not tail.get_connected_rolling_stock(dir) then after = T.neighbour(tail, dir) end
    end
  end
  if before then out[1] = {car = before, loose = true} end
  for _, c in ipairs(cars) do out[#out + 1] = {car = c} end
  if after then out[#out + 1] = {car = after, loose = true} end
  return out
end

-- Couple two cars of one company that stand close together. Returns true, or false and why not.
function T.couple(a, b)
  if not (a.valid and b.valid) or a.force ~= b.force or a.train.id == b.train.id then return false, "coupling-gone" end
  if a.train.speed ~= 0 or b.train.speed ~= 0 then return false, "coupling-moving" end
  if not join(a, end_towards(a, b.position), b) then return false, "coupling-too-far" end
  return true
end

-- Part two cars that are coupled. The train must be standing: the game leaves both pieces in
-- manual, and a piece set loose at speed would roll on with nobody driving it.
function T.uncouple(a, b)
  if not (a.valid and b.valid) then return false, "coupling-gone" end
  if a.train.speed ~= 0 then return false, "coupling-moving" end
  for _, dir in pairs({RD.front, RD.back}) do
    if a.get_connected_rolling_stock(dir) == b then
      if a.disconnect_rolling_stock(dir) then return true end
      return false, "coupling-gone"
    end
  end
  return false, "coupling-gone"
end

-- Demurrage ------------------------------------------------------------------------------------

-- Another company whose rail the train is standing on.
local function rail_owner(rails, fi)
  for _, rail in pairs(rails) do
    local owner = rail.force.index
    if owner ~= fi and F.is_company(owner) then return owner end
  end
end

local CONNECTIONS = {defines.rail_connection_direction.left, defines.rail_connection_direction.straight,
  defines.rail_connection_direction.right}

-- Another company's older line that a train standing on its own spur holds at red: the spur
-- joins that line with no signal between, so the train sits in the line's block though no rail
-- of the line lies under it or beside it. Only where the stretch of track under each end of
-- the train meets other track is looked at, rail by rail, so this costs no searches.
local function joined_owner(train, rails, fi)
  local own
  for _, rail in pairs(rails) do
    if rail.force.index == fi and (not own or rail.unit_number < own) then own = rail.unit_number end
  end
  if not own then return end
  local seen = {}
  for _, ends in pairs({train.front_end, train.back_end}) do
    local under = ends and ends.rail
    if under and under.valid then
      for _, dir in pairs({RD.front, RD.back}) do
        local last, last_dir = under.get_rail_segment_end(dir)
        if last and not seen[last.unit_number .. "/" .. last_dir] then
          seen[last.unit_number .. "/" .. last_dir] = true
          for _, cd in pairs(CONNECTIONS) do
            local next_rail = last.get_connected_rail{rail_direction = last_dir, rail_connection_direction = cd}
            if next_rail then
              local owner = next_rail.force.index
              if owner ~= fi and next_rail.unit_number < own and F.is_company(owner)
                and next_rail.is_rail_in_same_rail_block_as(under) then
                return owner
              end
            end
          end
        end
      end
    end
  end
end

-- Another company whose line the train is standing across, on track of its own.
--
-- Where two lines cross or join, the one laid first has the right of way: a train standing on
-- its own track is only in the way of a line that was there before that track was. Otherwise a
-- company could join a curve on to a rival's station and be paid for every train that waits
-- there. Rails are numbered in the order they are laid. Rails that cross are one signal block,
-- which is what tells a crossing from a line that merely runs close by.
local function crossing_owner(train, rails, fi)
  local surf = train.carriages[1].surface
  for _, c in pairs(train.carriages) do
    local o = c.orientation * 2 * math.pi
    local dx, dy = math.sin(o), -math.cos(o)
    local pos = c.position
    for k = -2, 2, 2 do
      local here = surf.find_entities_filtered{type = C.RAIL_TYPES, position = {pos.x + dx * k, pos.y + dy * k}}
      local own
      for _, rail in pairs(here) do
        if rail.force.index == fi and (not own or rail.unit_number < own) then own = rail.unit_number end
      end
      if own then
        for _, rail in pairs(here) do
          local owner = rail.force.index
          if owner ~= fi and rail.unit_number < own and F.is_company(owner) then
            for _, under in pairs(rails) do
              if rail.is_rail_in_same_rail_block_as(under) then return owner end
            end
          end
        end
      end
    end
  end
end

-- A town's own track: the station loop and the ports on each side of it, waiting bays and all.
local function on_town_track(rails)
  for _, rail in pairs(rails) do
    if rail.force.name == "neutral" then return true end
  end
  return false
end

-- Whose way a standing train is in: another company's (returned first), or a town's (second).
local function in_the_way(train, fi)
  local front = train.carriages[1]
  local rails = train.get_rails()
  local owner
  -- A train doing business at a store is the owner's customer, not in the way.
  if not storage.docked[train.id] then
    -- Waiting at a signal on someone's line is traffic. Standing across a line never is:
    -- with a signal before the crossing, a train doesn't stop on it.
    if train.state ~= defines.train_state.wait_signal then owner = rail_owner(rails, fi) end
    owner = owner or crossing_owner(train, rails, fi) or joined_owner(train, rails, fi)
  end
  if owner then return owner, nil end
  -- A train left on a town's track is in everybody's way. It pays the town its dues as long
  -- as it is inside the loop; here it is only timed, so that it can be towed. A train held
  -- at a signal is waiting its turn. One at the platform is timed even while it trades, or
  -- a schedule that calls at the same town over and over would never be done.
  if train.state ~= defines.train_state.wait_signal and on_town_track(rails) then
    return nil, W.nearest_town(front.position)
  end
end

-- in_the_way, remembered. Working it out means reading the track under every car, so for a
-- train that stands where it stood it is done once and kept: until the train moves (S.sample
-- drops what is kept), until any track or signal is laid, taken up or changes hands, or until
-- the train starts or stops waiting at a signal or doing business at a store. It is worked out
-- afresh every so often all the same, in case a script has changed the track without saying so.
-- That is only a precaution, so it waits its turn: an answer old enough to be read again is
-- used once more and the train is put on the `due` list, and T.demurrage reads a few of the
-- list at the end of each second (WAY_TURNS). Reading them as they came due put up to sixteen
-- trains of a full yard on one tick, which was the slowest tick the mod had.
-- Returns the two answers and the train's company (nil if it is no company's), and true if the
-- track had to be read.
local WAY_KEPT = 1800
local WAY_TURNS = 4     -- trains read again in a second because their answer is old, at least
local WAY_ROUND = 40    -- seconds in which every standing train should have had its turn

local function read_way(train, id, docked, waiting)
  local fi = train.front_stock.force.index
  local owner, town
  if F.is_company(fi) then owner, town = in_the_way(train, fi) else fi = nil end
  local p = storage.parked[id]
  if not p then
    p = {}
    storage.parked[id] = p
  end
  p.way = {epoch = storage.rail_epoch, docked = docked, waiting = waiting, stale = game.tick + WAY_KEPT + 60 * (id % 29),
    owner = owner, town = town, fi = fi}
  return owner, town, fi
end

-- What is kept about these trains is old enough to be read again (for the tests).
function T.age_ways(train_ids)
  for _, id in ipairs(train_ids) do
    local p = storage.parked[id]
    if p and p.way then p.way.stale = game.tick end
  end
end

local function way_of(train, id, due)
  local docked = storage.docked[id] ~= nil
  local waiting = train.state == defines.train_state.wait_signal
  local p = storage.parked[id]
  local w = p and p.way
  if w and w.epoch == storage.rail_epoch and w.docked == docked and w.waiting == waiting then
    if game.tick >= w.stale then due[#due + 1] = train end
    return w.owner, w.town, w.fi, false
  end
  local owner, town, fi = read_way(train, id, docked, waiting)
  return owner, town, fi, true
end

local function near(train, at, reach)
  local cars = train.carriages
  for _, c in pairs({cars[1], cars[#cars]}) do
    local dx, dy = c.position.x - at.x, c.position.y - at.y
    if dx * dx + dy * dy <= reach * reach then return true end
  end
  return false
end

-- Once a second. Returns the companies whose balance changed, what there is to announce, and
-- (for the tests) how many trains had the track under them read.
function T.demurrage()
  local D = C.DEMURRAGE
  local changed, notices, seen = {}, {}, {}
  local standing = game.train_manager.get_trains{surface = game.surfaces[1], is_moving = false}
  local due, read = {}, 0
  for _, train in pairs(standing) do
    local owner, town, fi, fresh = way_of(train, train.id, due)
    if fresh then read = read + 1 end
    if owner or town then
      local front = train.carriages[1]
      if town then
        local st = storage.standing[train.id]
        if not st or st.town ~= town then
          st = {since = game.tick, town = town, payer = fi, at = front.position}
          storage.standing[train.id] = st
        end
        seen[train.id] = true
        -- Its company is told while there is still time to move it.
        local stood = game.tick - st.since
        if not st.told and stood >= D.shout and stood < D.tow then
          st.told = true
          notices[#notices + 1] = {kind = "town", payer = fi, town = town, entity = front, minutes = math.ceil((D.tow - stood) / 3600)}
        end
      end
      if owner then
        local st = storage.standing[train.id]
        if not st or st.owner ~= owner then
          st = {since = game.tick, owner = owner, payer = fi, at = front.position}
          storage.standing[train.id] = st
        end
        seen[train.id] = true
        local stood = game.tick - st.since
        -- A train left in manual, with no schedule, or sitting at a station is parked. One on a
        -- schedule that can't get on may have run dry, or had the track ahead of it taken up by
        -- the very company it would pay: its owner is warned and given time to fetch it.
        local state = train.state
        local lost = not train.manual_mode and state ~= defines.train_state.wait_station and state ~= defines.train_state.no_schedule
        local grace = lost and D.grace_lost or D.grace
        if lost and stood >= D.grace and stood < grace and not st.warned then
          st.warned = true
          notices[#notices + 1] = {kind = "warn", payer = fi, owner = owner, entity = front, minutes = math.ceil((grace - stood) / 3600)}
        end
        if stood >= grace then
          local due = E.round2(D.rate * #train.carriages)
          E.pay(fi, owner, due)
          changed[fi], changed[owner] = true, true
          if not st.told then
            st.told = true
            notices[#notices + 1] = {kind = "start", payer = fi, owner = owner, entity = front, rate = due}
          end
          if not st.shouted and stood >= D.shout then
            st.shouted = true
            notices[#notices + 1] = {kind = "long", payer = fi, owner = owner, entity = front, minutes = math.floor(stood / 3600)}
          end
        end
      end
    end
  end
  -- The trains whose answer is old enough to be read again take their turns: a few a second,
  -- more in a bigger game so that a round never takes much over WAY_ROUND seconds, and fewer
  -- in a second in which trains that had just stopped were read anyway (but always one, so
  -- that a busy line can't keep a parked train waiting for ever). What is read counts from
  -- the next second.
  local turns = math.max(1, math.max(WAY_TURNS, math.ceil(#standing / WAY_ROUND)) - read)
  for i = 1, math.min(turns, #due) do
    local train = due[i]
    local id = train.id
    read_way(train, id, storage.docked[id] ~= nil, train.state == defines.train_state.wait_signal)
    read = read + 1
  end
  -- A train that has gone is forgotten. One that is only shuffling about where it stood is
  -- not: rolling a few yards and back does not start the clock again.
  for id, st in pairs(storage.standing) do
    if not seen[id] then
      local train = game.train_manager.get_train_by_id(id)
      if not (train and train.valid and train.speed ~= 0 and st.at and near(train, st.at, D.shuffle)) then
        storage.standing[id] = nil
      end
    end
  end
  -- Forget trains that no longer exist.
  if math.floor(game.tick / 60) % 60 == 0 then   -- (this runs once a second, on a tick of its own)
    for _, list in pairs({storage.train_was, storage.train_merged, storage.parked}) do
      for id in pairs(list) do
        if not game.train_manager.get_train_by_id(id) then list[id] = nil end
      end
    end
  end
  return changed, notices, read
end

-- Towing ---------------------------------------------------------------------------------------

-- What has been towed for a company to a town, waiting to be collected there: a list of
-- {name, count, quality}, or nil when there is nothing.
function T.yard(force_index, town_id)
  local yards = storage.yards[force_index]
  local inv = yards and yards[town_id]
  if not (inv and inv.valid) then return nil end
  local list = inv.get_contents()
  if #list == 0 then return nil end
  table.sort(list, function(a, b)
    if a.name ~= b.name then return a.name < b.name end
    return a.quality < b.quality
  end)
  return list
end

-- The yard's inventory, made if need be, with at least `room` empty slots.
local function yard_inventory(force_index, town_id, room)
  storage.yards[force_index] = storage.yards[force_index] or {}
  local yards = storage.yards[force_index]
  local inv = yards[town_id]
  if not (inv and inv.valid) then
    inv = game.create_inventory(room)
    yards[town_id] = inv
  elseif inv.count_empty_stacks() < room then
    inv.resize(math.min(65535, #inv + room - inv.count_empty_stacks()))
  end
  return inv
end

-- Put something into a yard (for tests and for putting right a game by hand).
function T.yard_put(force_index, town_id, stack)
  return yard_inventory(force_index, town_id, 4).insert(stack)
end

local function drop_yard(force_index, town_id)
  local yards = storage.yards[force_index]
  local inv = yards and yards[town_id]
  if inv and inv.valid then inv.destroy() end
  if yards then
    yards[town_id] = nil
    if not next(yards) then storage.yards[force_index] = nil end
  end
end

-- Trains this company could tow now or later, and its own trains that are standing where they
-- could be towed. Each: {id, train, payer, owner or town, stood, wait, mine}; wait is the ticks
-- left before it can be towed, and nil if this company never can.
function T.standing_for(force_index)
  local list = {}
  for id, st in pairs(storage.standing) do
    local train = game.train_manager.get_train_by_id(id)
    local front = train and train.valid and train.carriages[1]
    if front then
      local payer = front.force.index
      local may = st.town ~= nil or st.owner == force_index
      if may or payer == force_index then
        local stood = game.tick - st.since
        list[#list + 1] = {id = id, train = train, payer = payer, owner = st.owner, town = st.town, stood = stood,
          wait = may and math.max(0, C.DEMURRAGE.tow - stood) or nil, mine = payer == force_index}
      end
    end
  end
  table.sort(list, function(a, b) return a.id < b.id end)
  return list
end

-- Tow a train that has stood too long. On a company's track only that company can; on a town's
-- track anyone can. Nothing is lost: the engine, cars and everything in them wait for their
-- owner in the yard of the nearest town, just as if their owner had picked them up.
-- Returns true and {payer, town, cars}, or false and why.
function T.tow(train_id, by)
  local st = storage.standing[train_id]
  local train = game.train_manager.get_train_by_id(train_id)
  if not (st and train and train.valid) or train.speed ~= 0 then return false, "tow-gone" end
  if not (st.town or st.owner == by) then return false, "tow-not-yours" end
  if game.tick - st.since < C.DEMURRAGE.tow then return false, "tow-too-soon" end
  local cars = train.carriages
  local front = cars[1]
  local fi = front.force.index
  -- The record is up to a second old: the train must still be where it was in the way.
  local owner, town = in_the_way(train, fi)
  if st.owner and owner ~= st.owner then return false, "tow-gone" end
  if st.town and not town then return false, "tow-gone" end
  local town_id = st.town or W.nearest_town(front.position)
  local n = 0
  for _, c in ipairs(cars) do
    if c.valid then
      local room = 8
      for i = 1, c.get_max_inventory_index() do
        local inv = c.get_inventory(i)
        if inv then room = room + #inv end
      end
      local yard = yard_inventory(fi, town_id, room)
      -- An engine keeps the water it had (none, if it ran dry), and a dry engine's fire goes with it.
      S.on_mined(c, yard)
      if not c.mine{inventory = yard, force = false, ignore_minable = true, raise_destroyed = true} then
        -- (Should not happen: there is room.) Rather than lose it, leave the rest of the train be.
        break
      end
      n = n + 1
    end
  end
  storage.standing[train_id] = nil
  if n == 0 then return false, "tow-gone" end
  local yard = storage.yards[fi][town_id]
  yard.sort_and_merge()
  return true, {payer = fi, town = town_id, cars = n}
end

-- Items that are all alike, and can be counted into an inventory. Anything else (an engine
-- with its paint, a blueprint, a part-used magazine) is moved as the thing it is.
local PLAIN = {item = true, capsule = true, ["rail-planner"] = true, module = true}

-- Hand over what is in a yard, as far as it fits in an inventory. Returns how many items moved.
function T.collect(force_index, town_id, dest)
  local yards = storage.yards[force_index]
  local yard = yards and yards[town_id]
  if not (yard and yard.valid) then return 0 end
  local moved = 0
  for i = 1, #yard do
    local stack = yard[i]
    if stack.valid_for_read then
      local had = stack.count
      if PLAIN[stack.prototype.type] and stack.health == 1 then
        local put = dest.insert{name = stack.name, count = had, quality = stack.quality.name}
        if put >= had then stack.clear() elseif put > 0 then stack.count = had - put end
        moved = moved + put
      else
        local empty = dest.find_empty_stack()
        if empty then
          empty.transfer_stack(stack)
          moved = moved + had - (stack.valid_for_read and stack.count or 0)
        end
      end
    end
  end
  if yard.is_empty() then drop_yard(force_index, town_id) end
  return moved
end

return T
