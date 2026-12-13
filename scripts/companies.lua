-- Each player runs their own company: a force with its own money, land, track and trains.
local C = require("scripts.config")
local E = require("scripts.economy")
local W = require("scripts.world")
local F = {}

function F.init()
  storage.companies = storage.companies or {}          -- force index -> {name, claim (the slot of its claim, if it was given one)}
  storage.player_company = storage.player_company or {} -- player index -> force index
end

function F.is_company(force_index) return storage.companies[force_index] ~= nil end

function F.name(force_index)
  local c = storage.companies[force_index]
  return c and c.name or "?"
end

-- A name for a new company's force that no force has yet. (Forces were once numbered by the
-- claims staked, and a company now has none.)
local function force_name()
  local n = table_size(storage.companies) + 1
  while game.forces["gr-company-" .. n] do n = n + 1 end
  return "gr-company-" .. n
end

-- Where a new company starts: in the street before the founding town's trading post, within
-- reach of its bank and land office. The gold field, if that town is not on the map.
function F.home()
  local town = storage.towns and storage.towns[C.START.town]
  if town and town.position then
    return {x = town.position.x + 3, y = town.position.y + 5}, game.surfaces[town.surface_index]
  end
  return storage.origin, game.surfaces[1]
end

-- Create a company. It starts in the founding town with C.START.cash and no land.
-- claim: stake it a claim in the gold field as well and start it there with nothing, as every
-- company was before 0.9.0. No player's company is made that way now; the tests and the speed
-- benchmark still do it, because games begun before 0.9.0 have claims and their rules still hold.
function F.create(display_name, claim)
  local force = game.create_force(force_name())
  -- Companies compete with money, not guns.
  for _, other in pairs(game.forces) do
    if other.index ~= force.index then
      force.set_cease_fire(other, true)
      other.set_cease_fire(force, true)
    end
  end
  local company = {name = display_name}
  if claim then
    local staked = W.build_claim(force)
    local surf = game.surfaces[1]
    force.set_spawn_position(staked.centre, surf)
    local r = C.CLAIM_HALF + 40
    force.chart(surf, {{staked.centre.x - r, staked.centre.y - r}, {staked.centre.x + r, staked.centre.y + r}})
    company.claim = staked.slot
  else
    local home, surf = F.home()
    force.set_spawn_position(home, surf)
  end
  W.reveal_map(force)
  W.add_company_stops(force)
  storage.companies[force.index] = company
  local a = E.account(force.index)
  if not claim then a.balance = E.round2(C.START.cash) end
  storage.networth = storage.networth or {}
  storage.networth[force.index] = F.net_worth(force.index)   -- on the leaderboard from the start
  return force
end

-- Factorio allows 64 forces in all, the game's own three (player, enemy, neutral) among them.
-- Every company is a force, so a game has room for 61.
F.MAX_FORCES = 64

-- Whether another company can be made.
function F.room() return #game.forces < F.MAX_FORCES end

-- Give a player their company, making it if need be. When the game has no room for another
-- company, the player watches as a spectator and nil is returned: on the game's own force they
-- would be bound by none of the rules of the land.
function F.join(player)
  if storage.player_company[player.index] then return game.forces[storage.player_company[player.index]] end
  if not F.room() then
    if player.character then player.character.destroy() end
    player.set_controller{type = defines.controllers.spectator}
    player.print({"gold-rush.no-company-room", tostring(F.MAX_FORCES - 3)})
    return nil
  end
  local force = F.create(player.name)
  storage.player_company[player.index] = force.index
  player.force = force
  local home, surf = F.home()
  player.teleport(surf.find_non_colliding_position("character", home, 10, 0.5) or home, surf)
  F.tip(player)
  return force
end

-- What a newcomer is told: what they have, and that the bank will lend them their seed money.
function F.tip_text()
  local def = C.TOWN_BY_ID[C.START.town]
  return {"gold-rush.start-tip", string.format("%.2f", C.START.cash), def and def.name or "?",
    tostring(C.LOAN.base_limit), tostring(C.LOAN.rate * 100), tostring(C.LOAN.period / 3600)}
end
function F.tip(player) player.print(F.tip_text()) end

-- Net worth: cash less debts, plus land and railroad property at fixed prices. Market prices
-- are deliberately not used, so the score can't be inflated by pushing prices around.
local ASSET_NAMES = {"rail-signal", "rail-chain-signal", "train-stop", "locomotive", "gr-switcher", "gr-consolidation",
  "gr-mastodon", "cargo-wagon", "gr-tender", "gr-ore-car", "gr-express-car",
  "gr-logging-camp", "gr-sawmill", "gr-smithy",
  "gr-water-tower", "gr-depot", "burner-mining-drill", "stone-furnace", "burner-inserter", "wooden-chest", "offshore-pump",
  "transport-belt",
  "pipe", "pipe-to-ground", "gr-buggy"}

-- Every kind of track there is, by name. The same in every game with the same mods, so it is
-- worked out once and kept here and not in the save.
local rail_names
local function rails()
  if not rail_names then
    rail_names = {}
    for name in pairs(prototypes.get_entity_filtered{{filter = "type", type = C.RAIL_TYPES}}) do
      rail_names[#rail_names + 1] = name
    end
  end
  return rail_names
end

-- What a company owns is asked of the game, which keeps a running count of every force's
-- entities (LuaForce.get_entity_count). It must never be counted on the map: a count with no
-- area reads every chunk there is, 24 times over for each company, and on a continent that
-- has been travelled that stopped the game for seconds at a time.
function F.net_worth(force_index)
  local force = game.forces[force_index]
  local a = E.account(force_index)
  local track = 0
  for _, name in ipairs(rails()) do track = track + force.get_entity_count(name) end
  local property = track * C.GOODS["rail"]
  for _, name in ipairs(ASSET_NAMES) do
    property = property + force.get_entity_count(name) * C.GOODS[name]
  end
  -- Stock that was towed and waits in a town's yard is still the company's.
  for _, yard in pairs(storage.yards and storage.yards[force_index] or {}) do
    if type(yard) ~= "table" and yard.valid then
      for _, name in ipairs(ASSET_NAMES) do
        local n = yard.get_item_count(name)
        if n > 0 then property = property + n * C.GOODS[name] end
      end
    end
  end
  -- (Money standing in a bid for land is still the company's until the bid wins.)
  local cash = E.round2(a.balance + (a.held or 0) - E.total_debt(force_index) - a.loan)
  return {cash = cash, land = a.deeds, property = property, total = E.round2(cash + a.deeds + property)}
end

function F.update_net_worth()
  storage.networth = {}
  for fi in pairs(storage.companies) do
    if game.forces[fi] then storage.networth[fi] = F.net_worth(fi) end
  end
end

-- Companies ranked richest first.
function F.ranking()
  local list = {}
  for fi, nw in pairs(storage.networth or {}) do list[#list + 1] = {force_index = fi, name = F.name(fi), worth = nw} end
  table.sort(list, function(x, y)
    if x.worth.total ~= y.worth.total then return x.worth.total > y.worth.total end
    return x.force_index < y.force_index
  end)
  return list
end

return F
