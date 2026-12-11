-- All tuning numbers live here.
local C = {}

C.GOLD_BAR = "gr-gold-bar"
C.GOLD_PEG = 50            -- dollars per gold bar, both ways, at the bank

C.ELASTICITY = 0.6         -- how sharply price reacts to stock
C.SPREAD = 0.10            -- gap between what a town pays and what it charges
C.PRICE_FLOOR = 0.4        -- price limits, as a multiple of base price
C.PRICE_CEILING = 3.0
C.STOCK_CAP = 2.0          -- produced goods pile up to this multiple of target
C.ECONOMY_INTERVAL = 600   -- ticks between production/consumption steps

C.DOCK_INTERVAL = 20       -- ticks between transfers for a train at a platform
C.DOCK_BATCH = 40          -- items moved per order per transfer
C.REACH = 12               -- how close a player must stand to trade by hand
C.EDIT_DELAY = 45          -- a typed price or limit takes effect this many ticks after the last keystroke

C.CLAIM_HALF = 24          -- a starting claim is a square this far from its centre
C.CLAIM_SPACING = 64       -- the least distance between neighbouring claims in the gold field
C.MOUNTAIN_ROCKS = 4       -- rocks scattered per mountain quarter-chunk
C.VEIN = {x = 6, y = -5, w = 3, h = 10, amount = 400}
C.TOWN_PAD = 19            -- the town's buildings stand within this distance of its centre
C.TOWN_PLAN = 2            -- which set of town plans (scripts/townplans.lua) this is; older saves are rebuilt to it
C.TOWN_HALF = 29.5         -- town limits: nothing may be built this close to the centre
C.STATION_PLAN = 2         -- which layout of station this is (scripts/station.lua); older saves are given what they lack

-- The station loop around every town (see scripts/station.lua).
C.STATION = {
  side = 9,                -- half the length of the straight on each side of the loop
  half = 22,               -- the sides run this far from the town centre
  tip = 3,                 -- rails on the short end of each line beyond the crossing, in a game begun before the lines ran on to the edge
  bay = 28,                -- length of the waiting bay on each way in: room for a four-car train
  lane = 4,                -- tiles between the two tracks of a port
  platform = 2,            -- the platform's stop is this far past the middle of the south side, the way the trains run
  clear = 4,               -- claims and parcels keep this far from the ground the ports stand on
  idle = 300,              -- a train with no business for this many ticks is sent on its way
  stuck = 3600,            -- a train held at a signal inside the loop for this long is reported
  check = 1800,            -- ticks between checks for track that would jam a town
}

-- Freight depots: a company's own store, on its own land (see scripts/depots.lua).
C.DEPOT = {
  name = "gr-depot",
  reach = 10,              -- a depot is served by its company's nearest station within this distance
  slots = 48,
  max_price = 100000,
  settle = 120,            -- ticks a price that has got worse must be on show before a visitor can trade on it by hand
}

-- Coupling. A train driven by hand slowly up to an engine or car of its own company couples on.
C.COUPLE = {
  speed = 0.15,            -- the fastest a train may be moving and still couple, in tiles per tick (0.15 is 32 km/h)
}

-- A train standing on another company's track, or across it, pays that company.
C.DEMURRAGE = {
  grace = 30 * 60,         -- ticks a train left in manual, or done at a station, may stand before it is charged
  grace_lost = 5 * 3600,   -- the same for a train on a schedule that can't get on: time to go and fetch it
  rate = 0.25,             -- dollars a second for each engine and car
  shout = 5 * 3600,        -- everyone is told about a train that has stood this long
  tow = 10 * 3600,         -- a train that has stood this long can be towed away
  shuffle = 40,            -- a train that moves less than this far from where it stood is still standing there
}

C.SAMPLE = 5               -- ticks between train samples (water use and toll metering)

-- The classes of engine. tank: the water an engine carries; thirst: how much of it a tile of
-- travel uses. Speed, pull, weight and coal burned are set on the prototypes in data.lua.
C.ENGINES = {
  ["gr-switcher"] = {tank = 300, thirst = 1.0},
  ["locomotive"] = {tank = 600, thirst = 1.0},
  ["gr-consolidation"] = {tank = 800, thirst = 1.5},
  ["gr-mastodon"] = {tank = 1000, thirst = 1.4},
}

-- Steam. Water is measured in tiles of travel for an engine of thirst 1.
C.WATER = {
  loco = 600,              -- the tank of an engine of no known class
  per_tender = 1800,       -- extra capacity from each tender in the train, shared between its engines
  per_tile = 1,            -- water used per tile travelled
  tower_radius = 8,        -- how close an engine must stop to a water tower
  fill = 200,              -- water taken on per second while stopped at a tower
  fee = 0.02,              -- dollars per unit of water taken from someone else's tower, until its owner sets another
  notice = 5 * 3600,       -- a tower's fee is raised only after this many ticks; a cut is immediate
  relight = 0.5,           -- a dry engine relights once its tank is this full
  barrel = 100,            -- water in one barrel poured in by hand
  barrel_reach = 3,        -- how close to an engine a barrel must land
  brake = 0.006,           -- how hard a dry train brakes, in tiles per tick per tick
}
C.TENDER_FEED_BELOW = 10   -- the firebox is topped up from the tender when it holds fewer coal than this
C.TENDER_FEED_BATCH = 20

-- Tolls, in dollars per tile of someone else's track.
C.TOLL = {default = 0.05, cap = 0.25, notice = 5 * 3600}

-- Town growth. A town is supplied when every good it uses is stocked to this share of target.
C.GROWTH = {
  supplied = 0.25,
  minutes = {20, 40, 60, 90},   -- supplied minutes needed to reach levels 2, 3, 4, 5
  per_level = 0.25,             -- each level adds this share to rates, targets, income and treasury cap
  -- What a town pays out when it reaches each level, shared among the companies that supplied
  -- it. Multiplied by the town's size.
  purse = {[2] = 400, [3] = 800, [4] = 1500, [5] = 2500},
}

-- How many people live in a town, for show only: on its map label and in its windows. Nothing in
-- the economy reads it. It goes up with the town's size and its level, and only when the town
-- grows, so the labels that show it are only redrawn then.
C.POPULATION = {
  base = 400,                        -- a level 1 town of size 1
  levels = {1, 1.8, 3, 4.5, 6.5},    -- times the base, by level
  round = 50,
}

C.NETWORTH_INTERVAL = 600

-- The ending: what a game is played for, if the map settings give it a goal (scripts/goal.lua).
-- For the last spike, a train has to call at a port on one ocean and then at a port on the
-- other, by any track.
C.GOAL = {
  pacific = {"vancouver", "seattle", "portland", "san-francisco", "los-angeles"},
  atlantic = {"montreal", "new-york"},
  standings = 10,          -- companies listed in the announcement in the chat (the window lists them all)
}

-- Parcels ------------------------------------------------------------------------------------
-- Deposits sit where they really are. Small, cheap ones lie within reach of the gold field; the
-- great ones are far off. size: 1 small, 2 medium, 3 large.
C.PARCEL_SIZES = {
  {half = 12, radius = 4, amount = 300, vein = {3, 8, 500}},
  {half = 18, radius = 7, amount = 700, vein = {5, 12, 1200}},
  {half = 26, radius = 11, amount = 1500, vein = {7, 16, 2500}},
}
C.PARCEL_RESOURCE = {gold = "gr-gold-ore", coal = "coal", iron = "iron-ore", copper = "copper-ore"}

-- Timber parcels are stands of trees. A logging camp on the parcel fells them; nobody else can.
C.TIMBER = {
  spacing = 1.5,           -- tiles between the trees planted on a timber parcel
  yard = 5,                -- a clearing this far each way from the middle, to build in
  trees = {"tree-01", "tree-02", "tree-04", "tree-05"},
  camp = "gr-logging-camp",
}
C.PARCEL_TOWN_GAP = 90     -- parcels are nudged at least this far from a town

local function parcel(id, name, kind, size, price, lat, lon)
  return {id = id, name = name, kind = kind, size = size, price = price, lat = lat, lon = lon, half = C.PARCEL_SIZES[size].half}
end
C.PARCELS = {
  -- Within reach of the gold field
  parcel("ione", "Ione", "coal", 1, 250, 38.35, -120.93),
  parcel("black-diamond", "Black Diamond", "coal", 1, 300, 37.95, -121.86),
  parcel("copperopolis", "Copperopolis", "copper", 1, 400, 37.98, -120.64),
  parcel("sierra-iron", "Sierra Iron", "iron", 1, 350, 39.60, -120.60),
  parcel("grass-valley", "Grass Valley", "gold", 2, 3000, 39.22, -121.06),
  parcel("iron-mountain", "Iron Mountain", "iron", 2, 1200, 40.67, -122.53),
  parcel("bodie", "Bodie", "gold", 2, 3500, 38.21, -119.01),
  parcel("comstock", "Comstock Lode", "gold", 3, 12000, 39.31, -119.65),
  -- Gold
  parcel("carlin", "Carlin Trend", "gold", 3, 12000, 40.90, -116.30),
  parcel("oatman", "Oatman", "gold", 1, 900, 35.03, -114.38),
  parcel("cripple-creek", "Cripple Creek", "gold", 3, 14000, 38.75, -105.18),
  parcel("homestake", "Homestake", "gold", 3, 14000, 44.35, -103.75),
  parcel("cariboo", "Cariboo", "gold", 2, 4000, 53.07, -121.52),
  parcel("juneau", "Juneau", "gold", 2, 4500, 58.30, -134.40),
  parcel("klondike", "Klondike", "gold", 3, 18000, 63.90, -139.30),
  parcel("fairbanks", "Fairbanks", "gold", 2, 5000, 64.84, -147.72),
  parcel("nome", "Nome", "gold", 2, 5000, 64.50, -165.40),
  parcel("yellowknife", "Yellowknife", "gold", 2, 5000, 62.45, -114.37),
  parcel("timmins", "Porcupine", "gold", 3, 15000, 48.47, -81.33),
  parcel("dahlonega", "Dahlonega", "gold", 1, 1000, 34.53, -83.98),
  parcel("guanajuato", "Guanajuato", "gold", 2, 4500, 21.02, -101.26),
  -- Copper
  parcel("butte", "Butte", "copper", 3, 7000, 46.00, -112.53),
  parcel("bingham", "Bingham Canyon", "copper", 3, 7000, 40.52, -112.15),
  parcel("bisbee", "Bisbee", "copper", 3, 6500, 31.45, -109.93),
  parcel("morenci", "Morenci", "copper", 2, 2500, 33.08, -109.36),
  parcel("santa-rita", "Santa Rita", "copper", 2, 2500, 32.80, -108.07),
  parcel("cananea", "Cananea", "copper", 2, 2500, 30.98, -110.30),
  parcel("keweenaw", "Keweenaw", "copper", 2, 2800, 47.20, -88.45),
  parcel("sudbury", "Sudbury", "copper", 3, 7000, 46.50, -81.00),
  parcel("ducktown", "Ducktown", "copper", 1, 600, 35.03, -84.38),
  parcel("kennecott", "Kennecott", "copper", 2, 3000, 61.49, -142.89),
  -- Iron
  parcel("mesabi", "Mesabi Range", "iron", 3, 6000, 47.50, -92.60),
  parcel("marquette", "Marquette Range", "iron", 2, 2200, 46.50, -87.60),
  parcel("red-mountain", "Red Mountain", "iron", 2, 2200, 33.45, -86.95),
  parcel("cornwall", "Cornwall", "iron", 1, 500, 40.27, -76.40),
  parcel("mineville", "Mineville", "iron", 1, 500, 44.09, -73.52),
  parcel("missouri-iron", "Iron Mountain, Missouri", "iron", 1, 500, 37.70, -90.63),
  parcel("iron-springs", "Iron Springs", "iron", 1, 450, 37.72, -113.20),
  parcel("eagle-mountain", "Eagle Mountain", "iron", 2, 2000, 33.86, -115.50),
  parcel("hartville", "Hartville", "iron", 1, 450, 42.33, -104.72),
  parcel("cerro-de-mercado", "Cerro de Mercado", "iron", 2, 2000, 24.05, -104.65),
  parcel("wabush", "Wabush", "iron", 3, 6000, 52.90, -66.90),
  -- Coal
  parcel("coos-bay", "Coos Bay", "coal", 1, 350, 43.37, -124.20),
  parcel("roslyn", "Roslyn", "coal", 1, 350, 47.22, -120.99),
  parcel("nanaimo", "Nanaimo", "coal", 2, 1500, 49.17, -123.94),
  parcel("carbon-county", "Carbon County", "coal", 2, 1500, 39.60, -110.80),
  parcel("rock-springs", "Rock Springs", "coal", 2, 1500, 41.59, -109.20),
  parcel("gallup", "Gallup", "coal", 1, 350, 35.53, -108.74),
  parcel("raton", "Raton", "coal", 2, 1500, 36.90, -104.44),
  parcel("trinidad", "Trinidad", "coal", 1, 400, 37.17, -104.90),
  parcel("powder-river", "Powder River", "coal", 3, 5000, 44.30, -105.50),
  parcel("crowsnest", "Crowsnest Pass", "coal", 2, 1500, 49.60, -114.50),
  parcel("drumheller", "Drumheller", "coal", 1, 350, 51.46, -112.70),
  parcel("mcalester", "McAlester", "coal", 1, 400, 34.93, -95.77),
  parcel("illinois-basin", "Illinois Basin", "coal", 3, 5000, 38.00, -88.90),
  parcel("warrior", "Warrior Field", "coal", 2, 1600, 33.60, -87.40),
  parcel("pocahontas", "Pocahontas", "coal", 3, 5500, 37.30, -81.30),
  parcel("pittsburgh-seam", "Pittsburgh Seam", "coal", 3, 5500, 40.00, -79.90),
  parcel("anthracite", "Anthracite Fields", "coal", 2, 1800, 40.80, -76.20),
  parcel("cape-breton", "Cape Breton", "coal", 2, 1500, 46.20, -60.10),
  parcel("sabinas", "Sabinas", "coal", 2, 1500, 27.85, -101.12),
  parcel("healy", "Healy", "coal", 1, 350, 63.86, -148.97),
  -- Timber
  parcel("truckee", "Truckee Pines", "timber", 1, 250, 39.33, -120.18),
  parcel("calaveras", "Calaveras Grove", "timber", 1, 300, 38.28, -120.30),
  parcel("humboldt", "Humboldt Redwoods", "timber", 3, 2800, 40.35, -123.80),
  parcel("olympic", "Olympic Forest", "timber", 3, 2800, 47.60, -123.50),
  parcel("coeur-dalene", "Coeur d'Alene", "timber", 2, 1000, 47.68, -116.50),
  parcel("bitterroot", "Bitterroot", "timber", 2, 1000, 46.30, -114.20),
  parcel("mogollon", "Mogollon Rim", "timber", 1, 300, 34.90, -111.50),
  parcel("chippewa", "Chippewa Valley", "timber", 2, 1000, 44.90, -91.40),
  parcel("saginaw", "Saginaw Pinery", "timber", 3, 2600, 43.60, -84.20),
  parcel("piney-woods", "Piney Woods", "timber", 2, 1000, 31.30, -94.70),
  parcel("altamaha", "Altamaha Pine", "timber", 1, 350, 31.90, -82.30),
  parcel("adirondack", "Adirondacks", "timber", 1, 350, 43.90, -74.60),
  parcel("penobscot", "Penobscot", "timber", 3, 2600, 45.20, -68.90),
  parcel("sierra-madre", "Sierra Madre", "timber", 2, 1000, 26.00, -106.50),
}
C.PARCEL_BY_ID = {}
for _, p in ipairs(C.PARCELS) do C.PARCEL_BY_ID[p.id] = p end

-- Holding land costs a little, for as long as you hold it.
C.DEED = {
  tax_rate = 0.01,          -- share of the purchase price, charged every tax period
  tax_period = 10 * 3600,
  sell_back = 0.5,          -- share of the price the land office pays to take a deed back
  max_asking = 1e9,         -- the most a company may ask another for a deed
}

-- The bank lends against what a company owns, as long as the interest is being met.
C.LOAN = {
  rate = 0.015,             -- interest per period, on what is owed
  period = 10 * 3600,
  base_limit = 1000,        -- what any company can borrow
  collateral = 0.75,        -- plus this share of its land and property
}

-- What may be built on the open range: rail infrastructure and the plumbing for water towers.
C.RANGE_TYPES = {
  ["straight-rail"] = true, ["half-diagonal-rail"] = true, ["curved-rail-a"] = true, ["curved-rail-b"] = true,
  ["rail-signal"] = true, ["rail-chain-signal"] = true, ["train-stop"] = true,
  ["locomotive"] = true, ["cargo-wagon"] = true, ["fluid-wagon"] = true,
  ["pipe"] = true, ["pipe-to-ground"] = true, ["offshore-pump"] = true,
}
C.RANGE_NAMES = {["gr-water-tower"] = true}
C.RAIL_TYPES = {"straight-rail", "half-diagonal-rail", "curved-rail-a", "curved-rail-b"}

C.START_ITEMS = {
  ["burner-mining-drill"] = 4,
  ["stone-furnace"] = 2,
  ["wooden-chest"] = 2,
  ["coal"] = 100,
}

-- Base prices in dollars.
C.GOODS = {
  ["rail"] = 2,
  ["rail-signal"] = 10,
  ["rail-chain-signal"] = 12,
  ["train-stop"] = 40,
  ["gr-switcher"] = 300,
  ["locomotive"] = 600,
  ["gr-consolidation"] = 1100,
  ["gr-mastodon"] = 1800,
  ["cargo-wagon"] = 300,
  ["gr-tender"] = 150,
  ["gr-ore-car"] = 350,
  ["gr-express-car"] = 250,
  ["gr-water-barrel"] = 3,
  ["gr-logging-camp"] = 200,
  ["gr-sawmill"] = 250,
  ["gr-smithy"] = 400,
  ["gr-water-tower"] = 120,
  ["gr-depot"] = 150,
  ["offshore-pump"] = 30,
  ["pipe"] = 2,
  ["pipe-to-ground"] = 8,
  ["burner-mining-drill"] = 80,
  ["stone-furnace"] = 40,
  ["transport-belt"] = 3,
  ["burner-inserter"] = 25,
  ["wooden-chest"] = 8,
  ["cliff-explosives"] = 30,
  ["landfill"] = 5,
  ["coal"] = 1.5,
  ["wood"] = 1,
  ["gr-lumber"] = 4,
  ["iron-ore"] = 2,
  ["copper-ore"] = 2.5,
  ["iron-plate"] = 5,
  ["copper-plate"] = 6,
  ["stone-brick"] = 3,
  ["gr-tools"] = 20,
  ["gr-whiskey"] = 15,
}

-- Display order in the trading post window.
C.GOODS_ORDER = {
  "coal", "wood", "gr-lumber", "iron-ore", "copper-ore", "iron-plate", "copper-plate", "stone-brick", "gr-tools", "gr-whiskey",
  "rail", "rail-signal", "rail-chain-signal", "train-stop", "gr-switcher", "locomotive", "gr-consolidation", "gr-mastodon", "gr-tender", "cargo-wagon",
  "gr-ore-car", "gr-express-car",
  "gr-water-tower", "gr-water-barrel", "gr-depot", "offshore-pump", "pipe", "pipe-to-ground",
  "burner-mining-drill", "stone-furnace", "gr-logging-camp", "gr-sawmill", "gr-smithy",
  "transport-belt", "burner-inserter", "wooden-chest", "cliff-explosives", "landfill",
}

-- What a freight depot can deal in: gold, and everything the towns trade.
C.STORE_ITEMS = {"gr-gold-ore", C.GOLD_BAR}
for _, item in ipairs(C.GOODS_ORDER) do C.STORE_ITEMS[#C.STORE_ITEMS + 1] = item end
C.STORE_ITEM_SET = {}
for _, item in ipairs(C.STORE_ITEMS) do C.STORE_ITEM_SET[item] = true end

-- Towns ------------------------------------------------------------------------------------
-- Every town is a real place, set by latitude and longitude. Its kind decides what it makes and
-- uses; its size scales stocks, rates, treasury and income. dues is what a train pays for every
-- second it spends inside the town's station loop. For each good: target stock and rate
-- per minute (positive = the town makes it, negative = the town uses it up).

local RAIL_SUPPLIES = {
  ["rail"] = {400, 40}, ["rail-signal"] = {40, 2}, ["rail-chain-signal"] = {40, 2}, ["train-stop"] = {12, 0.5},
  ["gr-switcher"] = {4, 0.1}, ["locomotive"] = {4, 0.1}, ["cargo-wagon"] = {8, 0.2}, ["gr-tender"] = {6, 0.2}, ["gr-water-tower"] = {6, 0.2},
  ["gr-ore-car"] = {6, 0.15}, ["gr-express-car"] = {6, 0.15},
  ["gr-depot"] = {4, 0.1},
  ["offshore-pump"] = {6, 0.2}, ["pipe"] = {200, 10}, ["pipe-to-ground"] = {40, 2},
}
local MINING_SUPPLIES = {
  ["burner-mining-drill"] = {10, 0.3}, ["stone-furnace"] = {10, 0.3}, ["burner-inserter"] = {30, 1},
  ["wooden-chest"] = {30, 1}, ["cliff-explosives"] = {40, 2}, ["landfill"] = {200, 10},
  ["transport-belt"] = {200, 10},
  ["gr-logging-camp"] = {4, 0.1}, ["gr-sawmill"] = {4, 0.1}, ["gr-smithy"] = {3, 0.05},
}
local function with(...)
  local out = {}
  for _, t in ipairs({...}) do for k, v in pairs(t) do out[k] = v end end
  return out
end

C.KINDS = {
  boomtown = {
    label = "Boomtown", treasury = 3000, cap = 8000, income = 100, dues = 0.20,
    -- A little coal comes up the river; enough to get started, dear once you lean on it.
    goods = with(RAIL_SUPPLIES, MINING_SUPPLIES, {
      ["coal"] = {150, 8}, ["gr-lumber"] = {150, -8}, ["iron-plate"] = {150, -8}, ["copper-plate"] = {100, -5},
      ["gr-tools"] = {40, -2}, ["gr-whiskey"] = {60, -4},
    }),
  },
  port = {
    label = "Port", treasury = 6000, cap = 15000, income = 200, dues = 0.40,
    goods = with(RAIL_SUPPLIES, MINING_SUPPLIES, {
      ["coal"] = {400, -20}, ["gr-lumber"] = {300, -15}, ["iron-plate"] = {300, -15}, ["copper-plate"] = {200, -10},
      ["gr-whiskey"] = {100, -6}, ["wood"] = {200, -8},
    }),
  },
  rail = {
    label = "Railroad town", treasury = 2500, cap = 7000, income = 90, dues = 0.30,
    -- Railroad towns have locomotive shops: the freight engine is sold here.
    goods = with(RAIL_SUPPLIES, {
      ["gr-consolidation"] = {3, 0.05},
      ["coal"] = {300, -14}, ["iron-plate"] = {200, -10}, ["gr-lumber"] = {200, -10}, ["gr-whiskey"] = {50, -3},
    }),
  },
  camp = {
    label = "Mining camp", treasury = 3000, cap = 10000, income = 160, dues = 0.30,
    goods = {
      ["gr-tools"] = {40, -3}, ["gr-whiskey"] = {60, -5}, ["gr-lumber"] = {120, -8}, ["coal"] = {150, -8},
      ["cliff-explosives"] = {40, -2},
    },
  },
  lumber = {
    label = "Lumber camp", treasury = 1500, cap = 5000, income = 45, dues = 0.25,
    goods = {
      ["wood"] = {400, 30}, ["gr-lumber"] = {300, 20},
      ["gr-logging-camp"] = {4, 0.1}, ["gr-sawmill"] = {4, 0.1},
      ["gr-tools"] = {30, -2}, ["gr-whiskey"] = {40, -3}, ["coal"] = {100, -4},
    },
  },
  coal = {
    label = "Coal town", treasury = 1500, cap = 5000, income = 60, dues = 0.25,
    goods = {
      ["coal"] = {600, 40},
      ["gr-lumber"] = {120, -8}, ["gr-tools"] = {30, -2}, ["gr-whiskey"] = {40, -3},
    },
  },
  forge = {
    label = "Forge town", treasury = 2500, cap = 7000, income = 110, dues = 0.35,
    -- The great works are in the forge towns: the only place the mountain engine is built.
    goods = {
      ["gr-consolidation"] = {3, 0.05}, ["gr-mastodon"] = {2, 0.03}, ["gr-smithy"] = {3, 0.05},
      ["gr-tools"] = {60, 4}, ["stone-brick"] = {200, 10},
      ["coal"] = {300, -16}, ["iron-ore"] = {200, -10}, ["copper-ore"] = {120, -6}, ["iron-plate"] = {200, -12},
      ["copper-plate"] = {120, -6}, ["wood"] = {200, -10}, ["gr-whiskey"] = {40, -3},
    },
  },
  distillery = {
    label = "Distillery town", treasury = 1500, cap = 5000, income = 50, dues = 0.25,
    goods = {
      ["gr-whiskey"] = {120, 8},
      ["coal"] = {150, -6}, ["gr-lumber"] = {100, -5}, ["stone-brick"] = {100, -5}, ["copper-plate"] = {60, -3},
    },
  },
}

-- Every town has a pump in the square: water by the barrel, for an engine that has run dry.
for _, kind in pairs(C.KINDS) do kind.goods["gr-water-barrel"] = {40, 4} end

C.TOWNS = {
  -- The far west
  {id = "sacramento", name = "Sacramento", kind = "boomtown", lat = 38.58, lon = -121.49, bank = true, land_office = true},
  {id = "san-francisco", name = "San Francisco", kind = "port", lat = 37.77, lon = -122.42, bank = true},
  {id = "virginia-city", name = "Virginia City", kind = "camp", lat = 39.31, lon = -119.65},
  {id = "los-angeles", name = "Los Angeles", kind = "distillery", lat = 34.05, lon = -118.24},
  {id = "portland", name = "Portland", kind = "lumber", lat = 45.52, lon = -122.68},
  {id = "seattle", name = "Seattle", kind = "lumber", lat = 47.61, lon = -122.33, size = 1.5},
  {id = "vancouver", name = "Vancouver", kind = "lumber", lat = 49.28, lon = -123.12},
  {id = "dawson", name = "Dawson City", kind = "camp", lat = 64.06, lon = -139.43, size = 1.5},
  -- The mountain west
  {id = "salt-lake-city", name = "Salt Lake City", kind = "rail", lat = 40.76, lon = -111.89},
  {id = "helena", name = "Helena", kind = "camp", lat = 46.59, lon = -112.04},
  {id = "denver", name = "Denver", kind = "boomtown", lat = 39.74, lon = -104.99, bank = true, size = 1.5},
  {id = "cheyenne", name = "Cheyenne", kind = "rail", lat = 41.14, lon = -104.82},
  {id = "santa-fe", name = "Santa Fe", kind = "distillery", lat = 35.69, lon = -105.94},
  {id = "deadwood", name = "Deadwood", kind = "camp", lat = 44.38, lon = -103.73},
  -- The plains and the Mississippi
  {id = "omaha", name = "Omaha", kind = "rail", lat = 41.26, lon = -95.94, size = 1.5},
  {id = "kansas-city", name = "Kansas City", kind = "distillery", lat = 39.10, lon = -94.58},
  {id = "st-louis", name = "St. Louis", kind = "port", lat = 38.63, lon = -90.20, bank = true},
  {id = "new-orleans", name = "New Orleans", kind = "port", lat = 29.95, lon = -90.07, bank = true},
  {id = "duluth", name = "Duluth", kind = "lumber", lat = 46.79, lon = -92.10},
  -- The east
  {id = "chicago", name = "Chicago", kind = "forge", lat = 41.88, lon = -87.63, bank = true, size = 2},
  {id = "louisville", name = "Louisville", kind = "distillery", lat = 38.25, lon = -85.76, size = 1.5},
  {id = "birmingham", name = "Birmingham", kind = "forge", lat = 33.52, lon = -86.81},
  {id = "pittsburgh", name = "Pittsburgh", kind = "forge", lat = 40.44, lon = -80.00, size = 2},
  {id = "scranton", name = "Scranton", kind = "coal", lat = 41.41, lon = -75.66},
  {id = "new-york", name = "New York", kind = "port", lat = 40.71, lon = -74.01, bank = true, size = 2},
  {id = "montreal", name = "Montreal", kind = "port", lat = 45.50, lon = -73.57, bank = true},
  -- Mexico
  {id = "monterrey", name = "Monterrey", kind = "forge", lat = 25.67, lon = -100.31},
  {id = "mexico-city", name = "Mexico City", kind = "port", lat = 19.43, lon = -99.13, bank = true},
}

C.TOWN_BY_ID = {}
for _, t in ipairs(C.TOWNS) do
  local kind, size = C.KINDS[t.kind], t.size or 1
  t.kind_label = kind.label
  t.treasury = kind.treasury * size
  t.treasury_cap = kind.cap * size
  t.income = kind.income * size
  t.dues = kind.dues          -- dollars a second while a train is inside the town's loop
  t.goods = {}
  for item, g in pairs(kind.goods) do t.goods[item] = {target = g[1] * size, rate = g[2] * size} end
  C.TOWN_BY_ID[t.id] = t
end

-- Scenery and wildlife: things to look at. None of it can be collided with, picked up, bought
-- or sold, and none of it changes what a company can do (scripts/scenery.lua, scripts/wildlife.lua).
C.SCENERY = {
  -- What grows in each part of the country (Geo.region): {name, how many to a chunk, ground}.
  -- Ground: "dry" (sand, desert, dirt), "green" (grass) or nil for either.
  dress = {
    sonora = {{"gr-saguaro", 1.3, "dry"}, {"gr-prickly-pear", 1.2, "dry"}, {"gr-sagebrush", 5, "dry"}, {"gr-stones", 3},
      {"gr-snag", 0.25, "dry"}, {"gr-skull", 0.08, "dry"}, {"gr-grass-tuft", 2}},
    canyon = {{"gr-hoodoo", 0.4, "dry"}, {"gr-sagebrush", 6, "dry"}, {"gr-stones", 5}, {"gr-prickly-pear", 0.4, "dry"},
      {"gr-snag", 0.3, "dry"}, {"gr-skull", 0.06, "dry"}, {"gr-grass-tuft", 3}},
    basin = {{"gr-sagebrush", 11, "dry"}, {"gr-stones", 3}, {"gr-grass-tuft", 4}, {"gr-snag", 0.35, "dry"}, {"gr-skull", 0.06, "dry"},
      {"gr-wildflowers", 1.5, "green"}},
    california = {{"gr-poppies", 5}, {"gr-lupines", 3}, {"gr-grass-tuft", 8}, {"gr-sagebrush", 2, "dry"}, {"gr-stones", 2}, {"gr-snag", 0.15}},
    northwest = {{"gr-grass-tuft", 7}, {"gr-wildflowers", 3, "green"}, {"gr-lupines", 2, "green"}, {"gr-stones", 3}, {"gr-snag", 0.5}},
    plains = {{"gr-grass-tuft", 14}, {"gr-sunflowers", 3}, {"gr-wildflowers", 2, "green"}, {"gr-stones", 1.5}, {"gr-skull", 0.14},
      {"gr-sagebrush", 2, "dry"}},
    texas = {{"gr-prickly-pear", 1.0, "dry"}, {"gr-lupines", 4}, {"gr-grass-tuft", 9}, {"gr-sagebrush", 4, "dry"}, {"gr-stones", 2},
      {"gr-skull", 0.1}},
    east = {{"gr-grass-tuft", 9}, {"gr-wildflowers", 5, "green"}, {"gr-stones", 1.5}},
  },
  wreck = 0.02,              -- wrecked wagons to a chunk, anywhere west of the Missouri
  -- how many pictures each standing thing has (art/make_scenery.py)
  variations = {["gr-saguaro"] = 4, ["gr-prickly-pear"] = 3, ["gr-snag"] = 3, ["gr-hoodoo"] = 4, ["gr-skull"] = 4, ["gr-wagon-wreck"] = 2},
  catch_up = 6,              -- chunks of an older save dressed each second
  pole_every = 16,           -- tiles between telegraph poles along straight track
  pole_aside = 2.3,          -- tiles from the middle of the track to its poles
  pole_clear = 7,            -- no pole within this many tiles of another (two tracks side by side share a line)
  pole_reach = 27,           -- how far a wire is strung to the next pole
  -- street lamps: for each row of a town, how far south of the town's middle they stand, and where along it
  lamps = {{-12.5, {-14, -5, 4, 13}}, {-4.5, {-9.5, 0, 9.5}}, {3.5, {-14, -5, 4, 13}}, {11.5, {-9.5, 0, 9.5}}},
  lamp_row = {5, 1},         -- a row is lit if at least two buildings stand between this far and this far north of its lamps
  bell_reach = 60,           -- the noon bell is rung only if somebody is this near the church
}
C.WILDLIFE = {
  check = 120,               -- ticks between looks at each herd (a multiple of 10: the herds take turns, control.lua)
  herds_per_player = 2,      -- herds kept within sight of each player on open range
  max_herds = 10,
  spawn_min = 48, spawn_max = 72,   -- a new herd appears this far from the player: beyond the edge of the screen
  despawn = 200,             -- and is taken away when nobody is within this
  sight = 110,               -- a herd nobody is this near stands still: nobody can see it, even zoomed right out
  town_gap = 70,             -- herds keep this far from a town
  works_gap = 24,            -- and this far from anything a company has built
  scare = 9,                 -- a person this near sends a herd running
  train_scare = 16,          -- so does a moving train this near
  flee = 34,                 -- how far it runs
  calm = 600,                -- ticks before it settles again
  spread = 7,                -- how far from the middle of the herd its animals graze
  -- {grown animal, its young, fewest and most grown, most young}
  kinds = {
    buffalo = {adults = {"gr-buffalo"}, young = "gr-buffalo-calf", min = 5, max = 10, max_young = 3},
    horse = {adults = {"gr-wild-horse", "gr-wild-horse-dun"}, young = "gr-foal", min = 4, max = 7, max_young = 2},
  },
  -- which animals live in which part of the country (Geo.region)
  range = {plains = {"buffalo", "buffalo", "horse"}, texas = {"buffalo", "horse"}, basin = {"horse"}, california = {"horse"},
    canyon = {"horse"}, northwest = {"horse", "buffalo"}, sonora = {"horse"}},
  hawk_every = 2400,         -- ticks, about, between hawks appearing over a player
  weed_every = 900,          -- ticks, about, between tumbleweeds near a player in dry country
  weed_regions = {sonora = true, canyon = true, basin = true, texas = true, plains = true},
  coyote_every = 5400,       -- ticks, about, between coyotes heard at night
}

return C
