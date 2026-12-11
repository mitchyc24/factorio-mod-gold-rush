-- The ending. A game can be given a goal in the map settings; with none it goes on for ever and
-- the leaderboard is the only score. Whichever goal it is, the first company to meet it is
-- announced to everyone with the standings, and the game goes on afterwards: the country is
-- still there to be built, and the other companies can go on playing for second place.
--
--   fortune      the first company whose net worth reaches the sum in the settings
--   last-spike   the first company to run one of its trains from a port on one ocean to a port
--                on the other (C.GOAL): coast to coast, on anybody's track
--   books-close  the richest company when the game has run the hours in the settings
--
-- Net worth is what the leaderboard counts (scripts/companies.lua), worked out every ten
-- seconds already; the goal is looked at then too, and nothing here runs more often. The last
-- spike is noticed as a train stops at a town, which the game reports as it happens.
local C = require("scripts.config")
local F = require("scripts.companies")
local Goal = {}

-- Which ocean each port is on.
local COAST = {}
for _, id in ipairs(C.GOAL.pacific) do COAST[id] = "pacific" end
for _, id in ipairs(C.GOAL.atlantic) do COAST[id] = "atlantic" end
Goal.COAST = COAST

function Goal.init()
  storage.goal = storage.goal or {}
  -- train id -> {train, force_index, coast, town}: the ocean a train last called at
  storage.goal.runs = storage.goal.runs or {}
end

local function setting(name)
  local s = settings.global[name]
  return s and s.value
end

-- The goal set now, as {kind, target}, or nil for none.
function Goal.current()
  local kind = setting("gr-goal")
  if kind == "fortune" then return {kind = kind, target = setting("gr-goal-fortune")} end
  if kind == "books-close" then return {kind = kind, target = setting("gr-goal-hours")} end
  if kind == "last-spike" then return {kind = kind} end
  return nil
end

local function same(a, b) return a ~= nil and b ~= nil and a.kind == b.kind and a.target == b.target end

-- The win, if the goal set now has been won. A goal set afresh (another kind, or another sum
-- or number of hours) is a new race, and can be won again.
function Goal.won()
  local w = storage.goal.won
  if w and same(w.goal, Goal.current()) then return w end
  return nil
end

-- When the books close, in ticks from the start of the game.
function Goal.closing_tick(goal)
  return math.floor(goal.target * 60 * 3600)
end

-- A train has stopped at a town's platform. A train that has called at a port on one ocean
-- and stops at a port on the other has crossed the continent: it must be the same train all
-- the way (one parted, coupled on to, towed or set down afresh is a new train to the game).
function Goal.arrived(train, town_id)
  local coast = COAST[town_id]
  if not coast then return end
  local goal = Goal.current()
  if not (goal and goal.kind == "last-spike") or Goal.won() or storage.goal.spike then return end
  local head = train.front_stock
  local fi = head and head.force.index
  if not (fi and F.is_company(fi)) then return end
  local runs = storage.goal.runs
  local run = runs[train.id]
  if run and run.force_index == fi and run.coast ~= coast then
    storage.goal.spike = {force_index = fi, from = run.town, to = town_id, tick = game.tick}
    runs[train.id] = nil
  else
    runs[train.id] = {train = train, force_index = fi, coast = coast, town = town_id}
  end
end

function Goal.on_train_changed_state(e)
  local train = e.train
  if train.state ~= defines.train_state.wait_station then return end
  if setting("gr-goal") ~= "last-spike" then return end
  local stop = train.station
  local town_id = stop and stop.valid and storage.stop_town and storage.stop_town[stop.unit_number]
  if town_id then Goal.arrived(train, town_id) end
end

-- The standings as they are now, richest first.
local function standings()
  local out = {}
  for i, entry in ipairs(F.ranking()) do
    local w = entry.worth
    out[i] = {rank = i, force_index = entry.force_index, name = entry.name, total = w.total, cash = w.cash, land = w.land,
      property = w.property}
  end
  return out
end

-- Every ten seconds, just after net worth is counted. Returns the win to announce, once.
function Goal.check()
  local runs = storage.goal.runs
  for id, run in pairs(runs) do
    if not run.train.valid then runs[id] = nil end
  end
  local goal = Goal.current()
  if not goal or Goal.won() then return nil end
  local list = standings()
  local winner, from, to
  if goal.kind == "fortune" then
    if list[1] and list[1].total >= goal.target then winner = list[1].force_index end
  elseif goal.kind == "books-close" then
    if list[1] and game.tick >= Goal.closing_tick(goal) then winner = list[1].force_index end
  elseif goal.kind == "last-spike" then
    local spike = storage.goal.spike
    if spike and F.is_company(spike.force_index) then winner, from, to = spike.force_index, spike.from, spike.to end
  end
  storage.goal.spike = nil
  if not winner then return nil end
  local won = {goal = goal, force_index = winner, name = F.name(winner), tick = game.tick, from = from, to = to, standings = list}
  storage.goal.won = won
  return won
end

-- Forget every win and every train's run (for the tests, and for an admin starting over).
function Goal.reset()
  storage.goal = {runs = {}}
end

return Goal
