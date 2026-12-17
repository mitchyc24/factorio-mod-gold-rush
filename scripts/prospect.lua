-- Prospecting. What lies under a parcel of mineral land (scripts/deposit.lua) is known to a
-- company only once it has prospected the parcel: by having one of its people on the land for
-- C.PROSPECT.time, or by paying a town to send its surveyor, which is done at once. What one
-- company has found out is its own: the others must prospect for themselves.
--
-- Land can be bid for unprospected, by anyone who cares to gamble. But the ore of a parcel is
-- only found, and put in the ground to be dug, when the company that holds the deed has
-- prospected it (W.lay_deposit). Ore in the ground is there for all to see: from then on every
-- company knows what the parcel holds.
local C = require("scripts.config")
local E = require("scripts.economy")
local W = require("scripts.world")
local Dep = require("scripts.deposit")
local P = {}

function P.init()
  -- force index -> parcel id -> true once prospected, or the ticks spent on the land so far
  storage.surveys = storage.surveys or {}
  -- force index -> parcel id -> the line under the parcel's sign that only that company sees
  storage.survey_marks = storage.survey_marks or {}
end

-- What a company has prospected, and how far it has got with the rest. `make`: start its list
-- if it has none. (A game saved by a build from before prospecting has no lists at all until
-- the first second has gone by: see control.lua.)
local function surveys_of(force_index, make)
  local all = storage.surveys
  if not all then
    if not make then return nil end
    P.init()
    all = storage.surveys
  end
  local mine = all[force_index]
  if not mine and make then
    mine = {}
    all[force_index] = mine
  end
  return mine
end

-- Is this land with ore under it?
function P.mineral(parcel_id)
  local def = C.PARCEL_BY_ID[parcel_id]
  return def ~= nil and Dep.mineral(def)
end

-- Mineral land whose ore has not been found yet: nothing can be dug there until the company
-- that holds it prospects it.
function P.unfound(parcel_id)
  local p = storage.parcels[parcel_id]
  return p ~= nil and not p.open and not p.laid and P.mineral(parcel_id)
end

-- Does this company know what the parcel holds?
function P.known(force_index, parcel_id)
  local p = storage.parcels[parcel_id]
  if not p or not P.mineral(parcel_id) then return false end
  if p.laid then return true end
  local mine = surveys_of(force_index)
  return mine ~= nil and mine[parcel_id] == true
end

-- How far a company has got with prospecting a parcel on foot, from 0 to 1.
function P.progress(force_index, parcel_id)
  if P.known(force_index, parcel_id) then return 1 end
  local mine = surveys_of(force_index)
  local spent = mine and mine[parcel_id]
  if type(spent) ~= "number" then return 0 end
  return math.min(1, spent / C.PROSPECT.time[C.PARCEL_BY_ID[parcel_id].size])
end

-- What a town charges to prospect a parcel.
function P.fee(parcel_id)
  local def = C.PARCEL_BY_ID[parcel_id]
  return math.max(C.PROSPECT.min_fee, E.round2(def.price * C.PROSPECT.fee))
end

-- What the company knows the parcel to hold (Dep.assay), or nil if it has not prospected it.
-- nil too for land bought before 0.9.0, which holds the one ore it was sold for, and for land
-- found under older rules and since dug bare.
function P.assay(force_index, parcel_id)
  local p = storage.parcels[parcel_id]
  if not P.known(force_index, parcel_id) or p.old_ore then return nil end
  -- Ore in the ground: what was found when it was laid. Ore not yet found: what the deposit is.
  if p.laid then return p.assay end
  return Dep.assay(C.PARCEL_BY_ID[parcel_id])
end

-- An assay in a line: each ore's picture and its share of the deposit.
function P.assay_line(assay)
  local parts = {}
  for _, o in ipairs(assay.ores) do
    local share = 100 * o.share
    parts[#parts + 1] = "[item=" .. o.name .. "] " .. ((share < 1) and "<1" or tostring(math.floor(share + 0.5))) .. "%"
  end
  return table.concat(parts, "  ")
end

-- The line under a parcel's sign, seen by one company only: how far it has got, then what it found.
local function mark(force_index, parcel_id)
  local p = storage.parcels[parcel_id]
  storage.survey_marks = storage.survey_marks or {}
  local marks = storage.survey_marks[force_index] or {}
  storage.survey_marks[force_index] = marks
  local text
  local assay = P.assay(force_index, parcel_id)
  if assay then
    text = P.assay_line(assay)
  else
    text = {"gold-rush.prospect-mark", tostring(math.floor(100 * P.progress(force_index, parcel_id)))}
  end
  local line = marks[parcel_id]
  if line and line.valid then
    line.text = text
    return
  end
  local force = game.forces[force_index]
  if not (force and force.valid) then return end
  marks[parcel_id] = rendering.draw_text{
    surface = game.surfaces[p.surface_index], target = {p.centre.x, p.centre.y - p.half - 1.2},
    color = {r = 1, g = 0.9, b = 0.6}, scale = 1.5, alignment = "center", use_rich_text = true,
    forces = {force}, text = text,
  }
end

-- The ore of a parcel is found if the company that holds it has prospected it.
-- Returns true if it was put in the ground now.
local function find_ore(parcel_id)
  local p = storage.parcels[parcel_id]
  if not (p and p.owner) or p.laid then return false end
  local mine = surveys_of(p.owner)
  if not (mine and mine[parcel_id] == true) then return false end
  if not W.lay_deposit(parcel_id) then return false end
  -- Ore in the ground is there for all to see: a company that had got part of the way with
  -- prospecting the parcel has its line under the sign changed from how far it got to what is there.
  for force_index, marks in pairs(storage.survey_marks or {}) do
    if marks[parcel_id] then mark(force_index, parcel_id) end
  end
  return true
end

-- The company has prospected the parcel. Returns true if that found the ore of its own land.
local function finish(force_index, parcel_id)
  local mine = surveys_of(force_index, true)
  mine[parcel_id] = true
  local found = find_ore(parcel_id)
  mark(force_index, parcel_id)
  return found
end

-- One of the company's people has spent `ticks` on the parcel.
-- Returns "started" for the first of it, "done" when that finished the prospecting, and with
-- "done" whether the ore was found (the company holds the land); nil otherwise.
function P.stand(force_index, parcel_id, ticks)
  if not P.mineral(parcel_id) or P.known(force_index, parcel_id) then return nil end
  local p = storage.parcels[parcel_id]
  if not p or p.open then return nil end
  local mine = surveys_of(force_index, true)
  local before = mine[parcel_id] or 0
  local spent = before + ticks
  if spent >= C.PROSPECT.time[C.PARCEL_BY_ID[parcel_id].size] then
    return "done", finish(force_index, parcel_id)
  end
  mine[parcel_id] = spent
  mark(force_index, parcel_id)
  if before == 0 then return "started" end
  return nil
end

-- Pay a town to prospect a parcel. The fee goes into the town's treasury.
-- expected: the fee the company was shown. Returns true and whether the ore was found; or
-- false and why.
function P.buy(force_index, parcel_id, town_id, expected)
  local p, town = storage.parcels[parcel_id], storage.towns[town_id]
  if not (p and town) or p.open or not P.mineral(parcel_id) then return false, "no-parcel" end
  if P.known(force_index, parcel_id) then return false, "prospected" end
  local fee = P.fee(parcel_id)
  if expected and math.abs(fee - expected) > 0.005 then return false, "price-changed" end
  local a = E.account(force_index)
  if a.balance < fee then return false, "no-money" end
  a.balance = E.round2(a.balance - fee)
  town.treasury = E.round2(town.treasury + fee)
  return true, finish(force_index, parcel_id)
end

-- A deed has changed hands. If its new holder had prospected the parcel already, the ore is
-- found at once. Returns true if it was.
function P.granted(parcel_id) return find_ore(parcel_id) end

-- The mineral parcel a position lies on that this company has yet to prospect, if any.
local function unprospected_at(force_index, surface_index, position)
  for _, def in ipairs(C.PARCELS) do
    local p = storage.parcels[def.id]
    if p and not p.open and p.surface_index == surface_index and Dep.mineral(def)
      and math.abs(position.x - p.centre.x) <= p.half and math.abs(position.y - p.centre.y) <= p.half
      and not P.known(force_index, def.id) then
      return def.id
    end
  end
end

-- Once a second: every company with somebody on land it has yet to prospect gets a second's
-- worth of prospecting there. (Where a player stands, not where they are looking: the map and
-- a far-off view prospect nothing.) Two of a company's people on one parcel are no quicker than one.
-- Returns {force_index, parcel_id, result, found} for each beginning and each end.
function P.tick()
  local out, seen = {}, {}
  for _, player in pairs(game.connected_players) do
    local fi = storage.player_company and storage.player_company[player.index]
    if fi then
      local id = unprospected_at(fi, player.physical_surface_index, player.physical_position)
      if id and not seen[fi .. ":" .. id] then
        seen[fi .. ":" .. id] = true
        local result, found = P.stand(fi, id, 60)
        if result then out[#out + 1] = {force_index = fi, parcel_id = id, result = result, found = found} end
      end
    end
  end
  return out
end

return P
