-- A company's own works. The sawmill and the smithy are plain crafting machines and need no
-- script. The logging camp is one too, but what it makes has to come from somewhere: for every
-- load of wood it turns out, a tree is felled on the land it stands on, and when no timber is
-- left standing there it stops.
local C = require("scripts.config")
local Land = require("scripts.land")
local I = {}

function I.init()
  storage.camps = storage.camps or {}   -- unit number -> {entity, done}
  for _, surf in pairs(game.surfaces) do
    for _, e in pairs(surf.find_entities_filtered{name = C.TIMBER.camp}) do I.register(e) end
  end
end

-- The land a camp works: the claim or parcel it stands on, while its own company holds it.
local function stand(entity)
  local area, owner = Land.holding_at(entity.position)
  if area and owner == entity.force.index then return area end
end

local function set_idle(rec, idle)
  if idle == (rec.idle == true) then return end
  local e = rec.entity
  rec.idle = idle or nil
  e.disabled_by_script = idle
  e.custom_status = idle and {diode = defines.entity_status_diode.red, label = {"gold-rush.no-timber"}} or nil
end

function I.register(entity)
  if entity and entity.valid and entity.name == C.TIMBER.camp and not storage.camps[entity.unit_number] then
    local rec = {entity = entity, done = entity.products_finished}
    storage.camps[entity.unit_number] = rec
    -- A camp set down where no timber stands is idle from the first: left until the camps are
    -- next looked over, it would have started on its tools.
    local area = stand(entity)
    if not area or entity.surface.count_entities_filtered{area = area, type = "tree", limit = 1} == 0 then set_idle(rec, true) end
  end
end

-- The tree on a stand nearest a camp. A stand holds a thousand trees and a camp fells the one
-- beside it, so the ground close by is looked over first, and further out only when it is bare.
local function nearest_tree(surf, area, pos)
  local x1, y1, x2, y2 = area[1][1], area[1][2], area[2][1], area[2][2]
  local far = math.max(pos.x - x1, x2 - pos.x, pos.y - y1, y2 - pos.y)   -- a square this big takes in the whole stand
  local r = 8
  while true do
    local whole = r >= far
    local box = whole and area
      or {{math.max(x1, pos.x - r), math.max(y1, pos.y - r)}, {math.min(x2, pos.x + r), math.min(y2, pos.y + r)}}
    local best, best_d
    for _, tree in pairs(surf.find_entities_filtered{area = box, type = "tree"}) do
      local p = tree.position
      local dx, dy = p.x - pos.x, p.y - pos.y
      local d = dx * dx + dy * dy
      if not best_d or d < best_d then best, best_d = tree, d end
    end
    -- A tree no further off than the square reaches is nearer than anything outside the square.
    if whole or (best and best_d <= r * r) then return best end
    r = r * 2
  end
end

-- Fell a tree for every load a camp has turned out since it was last looked at.
local function settle(rec)
  local e = rec.entity
  local loads = e.products_finished - rec.done
  rec.done = e.products_finished
  if loads <= 0 then return end
  local area = stand(e)
  if not area then return end
  for _ = 1, loads do
    local tree = nearest_tree(e.surface, area, e.position)
    if not tree then break end
    tree.destroy()
  end
end

-- A camp is picked up or destroyed: the trees for the wood in it come down first, or a camp
-- lifted just as a load came out would have made wood from nothing.
function I.removed(entity)
  if not (entity and entity.valid and entity.name == C.TIMBER.camp) then return end
  local rec = storage.camps[entity.unit_number]
  if rec then
    settle(rec)
    storage.camps[entity.unit_number] = nil
  end
end

-- Once a second. No more camps work a stand than it has trees left, the oldest first, so the
-- last tree can't be turned into several loads by camps that finish in the same second.
function I.update()
  local stands = {}   -- by the stand's corner: {trees, camps}
  local order = {}
  for un, rec in pairs(storage.camps) do
    local e = rec.entity
    if not e.valid then
      storage.camps[un] = nil
    else
      settle(rec)
      local area = stand(e)
      if not area then
        set_idle(rec, true)
      else
        local key = area[1][1] .. "," .. area[1][2]
        local s = stands[key]
        if not s then
          s = {area = area, surface = e.surface, camps = {}}
          stands[key] = s
          order[#order + 1] = key
        end
        s.camps[#s.camps + 1] = rec
      end
    end
  end
  table.sort(order)
  for _, key in ipairs(order) do
    local s = stands[key]
    table.sort(s.camps, function(a, b) return a.entity.unit_number < b.entity.unit_number end)
    local trees = s.surface.count_entities_filtered{area = s.area, type = "tree", limit = #s.camps}
    for i, rec in ipairs(s.camps) do set_idle(rec, i > trees) end
  end
end

-- How many trees stand on the land a camp works.
function I.timber(entity)
  local area = stand(entity)
  return area and entity.surface.count_entities_filtered{area = area, type = "tree"} or 0
end

return I
