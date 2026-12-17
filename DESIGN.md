# GoldRush — design document

A Factorio 2.1 mod (base game only, no Space Age). A Wild West rail-and-trade game: start in Sacramento
with a little cash and a horse and buggy, buy land and prospect it, lay track to towns, trade, and build wealth. Multiplayer from day one.

Status: design agreed, feasibility prototypes done (section 12). The solo core, companies, land,
steam, tolls, the North America map, deeds with tax and resale, bank loans, town stations, freight
depots (player stores), four classes of engine, growth purses and custom art are built and pass
the headless tests (section 13). The user has played an early build; nothing added since has been
seen in the graphical game.

## 1. Pillars

- **Rail and trade, not factories.** The player's work is routing track, running trains and reading
  markets. Production happens in NPC towns.
- **Gold is scarce and physical.** It trickles out of the ground and has to be hauled.
- **Deterministic.** No random events, no biters, no bandits. Prices move only because of player
  trades and each town's fixed production and consumption rates.
- **Multiplayer first.** Each player is their own force with their own land, track and money.
- **Grow the country, then count who got richest.** The economy is shared: a town that one
  company grows trades more with every company, any train may use any track, and anyone may buy
  at anyone's store. The score is still one company's net worth. Rules should reward building
  the shared economy (growth purses, tolls, stores) rather than blocking rivals.
- **Steam era.** No electricity. Coal and water run everything.

## 2. Player progression

1. **Prospector** — a little cash, a horse and buggy, a first small parcel bought and prospected,
   burner drills, a furnace.
2. **Hauler** — first line to the founding town; gold bars to the bank, coal and rails back.
3. **Merchant** — buy where a good is cheap, sell where it is dear.
4. **Rail baron** — more parcels, toll income, freight depots, bigger engines, the top of the
   leaderboard.

Gold veins are thin on purpose: the mine is seed capital, and trading is where wealth comes from.

## 3. Map

- **North America, one tile to the kilometre.** Coastlines, big lakes and major rivers come from
  Natural Earth 1:50m data (public domain), projected with an Albers equal-area conic. The map is
  about 7,000 × 7,100 tiles; San Francisco to New York is about 3,900. Mountain ranges are strewn
  with rocks. Rivers must be bridged with landfill.
- **Gold field** — the Mother Lode in the Sierra foothills, tile (0, 0). Before 0.9.0 starter
  claims were packed into the nearest free spots around it; small starter parcels lie round it now.
- **Towns** — 28 real cities at their real positions. Sacramento, 91 km west of the gold field, is
  the founding town: bank, land office, coal and supplies. A town's kind (boomtown, port, railroad
  town, mining camp, lumber camp, coal town, forge town, distillery town) sets what it makes and
  uses.
- **Parcels** — 100 in all. 71 are deposits at their real districts: gold (Comstock, Cripple
  Creek, Homestake, Klondike …), copper (Butte, Bingham, Bisbee, Keweenaw …), iron (Mesabi,
  Marquette, Red Mountain …), coal (Pittsburgh Seam, Pocahontas, Powder River, Illinois
  Basin …) and stone. 14 are stands of timber (Humboldt Redwoods, Olympic Peninsula, Saginaw Pineries,
  Penobscot, Piney Woods …), planted with 220, 540 or 1,107 trees around a clearing. The rest
  are bare ground to build on. Small, cheap parcels of every kind lie within about 150 km of
  the gold field; the big ones are far away.
- **What a deposit holds** (0.9.0, three ores since 0.9.2) — no ground holds one ore alone,
  and none holds them all. Every deposit is a disc of three ores out of stone, coal, copper,
  iron and gold: a main ore, a second with 10% to 40% of the tiles, and a trace of a third
  with under 10% (and at least a tile); the main ore has the rest, 50% to 90%. A parcel's
  kind is the ore its district is known for, and that is its main ore; the second and the
  third are drawn by lot. Gold is never the main ore. In gold country it is always the
  second, under one of the other four; anywhere else it is the trace at most, in about one
  deposit in three, and there a tile of it holds a tenth of what a tile holds in gold
  country. A deposit's tiles hold 75% to 135% of the usual amount for its size. What was
  found is kept with the parcel when its ore is put in the ground, so a later change to
  these rules alters only ground not yet found. Each ore lies thickest on its own side of
  the deposit. A drill digs ten from one tile under it and then turns to the next (measured
  headless), so what a drill brings up over time goes by the tiles it stands on, and where it
  is set decides its mix. The ore has to be sorted before it is smelted: every inserter can be
  told what to take.
- **Open range** — everything else. Anyone may lay rail across it.

The map is the same in every game: nothing about where things are is seeded or random. What
lies under each parcel is not: it goes by the game's map seed (scripts/deposit.lua), so the same
parcel is mixed differently, and is richer or poorer, from one game to the next.

## 4. Land

| Land | Who can build | What can be built |
|---|---|---|
| Your claim or parcel | You | Anything |
| Someone else's claim or parcel | Nobody else | — |
| Open range | Anyone | Rail infrastructure only: track, signals, stations, water towers, coal bunkers |
| Town land, its station loop and the ports on each side | Nobody | The station belongs to the town (section 7) |

- **Parcels** are sold by the land office. While only one company has a player in the game, a
  parcel is sold at its price, first come, first served.
- **Auctions** (0.9.0) — with two or more companies in the game, land office land goes by
  auction (scripts/auction.lua). Whoever wants a parcel opens the bidding with a bid of its
  price or more, which is announced to everyone, as is every bid after it. The bidding is open
  for 5 minutes. A bid must beat the standing one by 5%. A bid placed with less than a minute
  left puts the clock back to a minute, so nothing can be won by timing. The money bid is held
  from the moment of the bid, comes back when the bid is beaten (paying first anything the
  company has come to owe the others meanwhile), and is the price when it wins.
  The deed counts for what was paid: half of that to sell it back, and that much in net worth.
  Tax stays on the parcel's price. Deeds that companies sell each other are not auctioned.
- **Prospecting** (0.9.0) — nobody knows what a parcel of mineral land holds until it has been
  prospected (scripts/prospect.lua). A company prospects a parcel by having one of its people
  on the land for 2, 3 or 5 minutes, by the parcel's size, in one visit or several; where the
  player stands counts, not where they are looking. Or it pays a town's surveyor 10% of the
  parcel's price (at least $20) at a land office, and knows at once; the fee goes into the
  town's treasury. What a company finds out is its own: the land office shows each company the
  assays it has, and a line under the parcel's sign that only that company sees. Land can be
  bid for unprospected, by anyone who cares to gamble. But the ore is not in the ground until
  the company that holds the deed has prospected the parcel: then it is found, tile by tile as
  the deposit has it, under whatever has been built there. Ore in the ground is there for all to
  see, so from then on every company knows what the parcel holds, whoever comes to hold it. A
  game begun before 0.9.0 has its unsold mineral land surveyed afresh when it is loaded (the
  old ore is taken up); land already sold keeps the one ore it was sold with.
- **Land tax** — holding a deed costs 1% of its price every 10 minutes. Tax that can't be paid goes
  on the holder's bank loan.
- **Selling** — cleared land can be sold back to the land office for half of what the office was paid for it, or offered
  to the other companies at any asking price; it changes hands with whatever stands on it
  (trains excepted). A buyer pays the price they were shown, to the seller they were shown: if
  either has changed since, nothing is sold.
- **Land is kept until it is sold** (0.9.0) — a parcel that is worked out, felled, bare or never
  prospected stays its holder's, and stays taxed, until the holder sells it. A person is not
  something built, and nor is a buggy: the company's own players standing on a parcel, or its
  buggy left there, don't stop it being sold back, and the buggy stays its company's when the
  land is sold to another.
- **Trees belong to the land.** Trees on a claim or a parcel can be felled only by whoever holds
  it, and by nobody while a parcel is unsold: a tree anyone else fells by hand is put back and
  they get no wood. Trees on the open range are anyone's.
- **Goods belong to the land.** What lies on a claim or a parcel, and what rides on a company's
  conveyors, is the company's. The game lets anybody pick things up off the ground or off a
  belt, so what a rival picks up while standing on another company's land, or within reach of
  its conveyor from off it, is taken out of their pockets and put back where they stand. A
  rival's inserter takes nothing off a company's conveyor (measured headless).
- **Access corridor** — each unsold parcel keeps a protected strip so it can't be surrounded and
  made worthless before anyone buys it.
- **Track belongs to its builder.** Nobody else can remove it. Signals, stations, engines and
  cars can only be put on your own track: a rival's signal could stop a line dead, and a car left
  on it would block it. Trains still run over anyone's track, for the toll. A signal or station
  left standing beside no track of its owner's is taken down, and handed back to its owner at the
  trading post of the nearest town (as a towed train is), when another
  company lays track past it.
- **A train is one company's.** Cars of two companies that get coupled together are parted
  again at once, and the train that was coupled on to keeps its schedule and goes on running.
  A train of a train group goes back to its group; one that was in none leaves any group the
  coupling put it in before its schedule is put back, so a group's schedule, shared by all its
  trains, is never rewritten with another train's.
- **Couplings.** A train driven by hand up to an engine or car of its own company at 32 km/h or
  less couples on to it. The game will couple two cars whose centres are 8 tiles apart or less
  and then draws them to 7, and a train that strikes a car stops with them 5 apart, so the
  train is coupled before it touches (tested). Only the end that leads is tried, or an engine
  drawing away from a car it had just been parted from would take it up again. A train on a
  schedule never couples on: the game would leave it in manual. Faster than 32 km/h the train
  strikes the car, as in the base game. To part a train, the window of any engine or car lists
  the train from its front with a switch at every coupling. The train must be standing still:
  the game leaves both pieces in manual, and one set loose at speed would roll on with nobody
  driving it. A car of the company's standing close enough to couple is listed at its end of
  the train with the switch off, so a switch flipped by mistake can be flipped back.
- **Demurrage.** Nothing can stop a train being driven on to a rival's line and left there, so
  it is made to cost. A train that stands for more than 30 seconds on another company's track,
  or on its own track across another company's line, pays that company $0.25 a second for each
  engine and car until it moves; what it can't pay becomes a debt. Both companies are told, and
  after five minutes everyone is. A train waiting at a signal on someone's line is traffic and
  pays nothing, nor does one still trading at a store. A train on a schedule that can't get on
  (out of water, or with the track ahead of it gone) is not parked: its owner is warned after
  30 seconds and it pays only from five minutes, which is time to go and fetch it. Without
  that, a company could take up its own track under a rival's train and be paid for it. Where two lines cross or join, the one
  laid first has the right of way: a train on its own track is only in the way of a line that
  was there before that track.
- **Towing.** Demurrage makes a blocked line costly; towing clears it. A train that has stood
  for ten minutes on a company's track can be towed away by that company, and one that has stood
  that long on a town's track by anyone (ledger, Railroad tab, "Trains in the way"). Engines,
  cars, cargo and coal go to the yard of the nearest town, where their owner collects them at
  the trading post. Nothing is lost and nothing is charged for the tow: it is as if the owner
  had picked the train up, and what waits in a yard still counts towards net worth and loan
  security. A train at a town is timed even while it is trading, since a schedule could
  otherwise keep one there for ever; a train waiting at a signal is not. Its company is warned
  five minutes before a train at a town can be towed. The clock goes with the cars: uncoupling
  and coupling again, or rolling less than 40 tiles and stopping, does not start it afresh
  (for towing or for demurrage).
- **Station names are one company's.** Trains are sent by name, so a company's station can't take
  the name of a town or of another company's station.
- **Crossings are always allowed.** Any player may cross another player's track, and signal the
  crossing. Without this, a loop of track could fence off a town or a rival.

## 5. Money

- **Gold ore → gold bars** in a coal-fired furnace on the claim. The bank accepts only bars.
- **Gold-backed dollar.** The bank credits a dollar balance at a fixed peg per bar, and pays bars
  back out at the same peg. Trades, tolls, land, rent and player-to-player payments all use the
  balance.
- **Town treasuries.** Every town has a finite treasury. It grows when players buy from the town,
  shrinks when the town buys from players, and gets a small fixed income per minute. A town with an
  empty treasury cannot buy until someone buys from it.
- **Loans.** Banks lend up to $500 plus 75% of a company's land and property. Interest is 1.5%
  of what is owed every 10 minutes, taken from the balance. Interest that can't be met is added to
  the loan, with no ceiling, and the bank lends nothing more until a period's interest has been paid
  in full again. Repayment is at will.
- **Sinks** — coal, rails, rolling stock, dynamite, land, land tax, loan interest, station dues.
- **Fuel is coal, and wood where coal is short** (0.9.2). Wood burns at half the heat of coal
  (2MJ) in whatever stands still: the furnace, the drill, the inserter, the sawmill and the
  smithy. It is a fuel category of its own (`C.WOOD_FUEL`), so an engine's firebox will not
  take it: trains run on coal alone. Rocks yield only stone. Sacramento sells a little coal
  (8 a minute), enough to start; a small coal parcel costs $250.

## 6. Towns and prices

- Each town type (ranch, lumber camp, smelter town, fort, boomtown …) **produces** some goods and
  **consumes** others at fixed rates.
- Per good, the town holds a stock level with a target. Price is a pure function of stock:
  `price = base × (target / stock) ^ elasticity`, clamped to a floor and ceiling.
- Selling to the town raises stock and lowers the price. Buying does the reverse. Production and
  consumption pull stock back toward target over time.
- A **spread** between the town's buy and sell price prevents instant round-trip profit.
- The town pays for a unit as if it were already on its shelf, so buying one and selling it
  straight back always loses the spread, even where a town holds only two or three of something.
- Keeping a town supplied makes it **grow** in fixed steps: higher rates, larger stocks.
- **Growth purses.** When a town gains a level it pays a purse ($400, $800, $1,500, $2,500 for
  levels 2 to 5, times the town's size) to the companies that supplied it, split by the value of
  what each sold it in goods the town uses. Buying those goods back out reduces a company's
  share. The ledger shows each town's shortages, progress and chief supplier.
- No noise term anywhere. A player who knows a town's rates can predict its prices.

## 7. Stations, trading posts and stores

### Town stations

- Every town has **one station, built with the town**: a one-way loop of track round the town
  square with a single platform on the south side. Trains **keep to the right**, so they run
  counter-clockwise round the loop. It belongs to the town; nobody can build
  on it or remove it. (`scripts/station.lua`.)
- Each of the four sides of town has **two ports**, one near each end of it. A port is a **way in
  and a way out side by side**, four tiles apart, with the way in on the right as a train comes to
  the town. A company that joins its track to any one of the eight ports can get its trains in,
  round to the platform and out again by the same port; it can also come in by one and leave by
  another. (The four lines of the loop run straight on past its corners: each has a way in at one
  end and a way out at the other. Beside each of those eight ends a second track runs the other
  way and joins or leaves the loop by a curve of its own.)
- Each way in has a **waiting bay** long enough for a four-car train, and each way out has the
  same length of track between the loop and the edge of the station, so a train that has left
  the loop but can't yet get on to its company's line doesn't hold the town.
- The loop is one signal block, so **one train is inside at a time** and every other train waits
  in a bay. This is the game's own signalling, not a script.
- Where two towns stand too close for both to have every port (San Francisco and Sacramento),
  each does without the tracks that would cross the other's. Every side of every town still has
  at least one whole port.
- A game begun before version 0.7 had only four ways in and four short ways out, and its loops
  ran clockwise. When it is loaded, each missing piece of track is laid wherever nothing a
  company has built stands in its way and the land is nobody's; track already joined to the old
  rail ends stays joined. An admin can have the rest laid later with `/gr-ports`, once the ground
  is clear.
- So that track already joined to a town works as it did, such a game's stations **go on running
  clockwise, with trains keeping to the left**. Which way a station runs is a matter of signals
  alone: the rails are the same. `/gr-ports right` (or `left`) turns every station of a game
  round: the signals change sides, the platform's stop crosses the track, and every way in
  becomes a way out and the other way about.
- **Station dues**: a train pays the town for every second it is inside the loop ($0.20 to $0.40
  by kind of town). A train that has not traded for 5 seconds is sent on to its next stop, so
  nobody can sit on the platform waiting for a price. A train with nowhere else to go (one stop
  in its schedule, or in manual mode) stays, and keeps paying.
- Trains are scheduled to the town's name. Because the train window lists only a company's own
  stops, each company gets a **name board** at every town: a station of its own that nobody can
  see or touch, in the middle of the town where there is no track. (A stop beside the loop would
  add 2,000 tiles to the reckoned length of every route through the town.) A "Send this train
  to" list beside the train window also adds any town or store to a schedule.
- A company whose track joins a way out straight back to a way in with no signal between can
  jam the station. The mod looks for that every 30 seconds and tells the company; a train held
  inside the loop for a minute is reported to everyone.

### Trading

- A town's **trading post** window trades by hand with a player standing in the town.
- **Standing orders** are set in the same window, each with a price limit: "buy up to 200 coal at
  $4 or less", "sell lumber only at $12 or more". A company's trains trade on its orders whenever
  they stop at that town's platform. An order pauses when its limit is not met or the treasury is
  empty.
- **Orders for everywhere** are set on the ledger's Standing orders tab, one line for each good.
  One is followed at every town and store that deals in the good, wherever the company has no
  order of its own for it: a town's own order always comes first, and "Not here" on a town's
  line leaves the good alone there. They are for what is the same at every stop (coal for the
  tender, a floor price for selling), and for a good carried from where it is cheap to where it is dear: a
  line with both boxes ticked sells where the price meets its minimum and buys where the price is
  within its maximum ("buy dynamite at $30 or less, sell it at $45 or more"). At any one stop a
  train does not buy back what it has sold there, nor sell what it has bought there. At another company's store an order for
  everywhere needs its price limit like any other. The same tab shows the orders for any one
  town or store, to be set without going there.
- **The tender is fuel, not freight.** A train never sells out of its tender. A buy order for coal
  fills the tender first and then the boxcars up to the quantity asked for; with the quantity left
  empty it takes on fuel only.
- A number typed into a window takes effect when the typing stops (45 ticks), on Enter, on the
  next click, or when the window closes, so "150" is never in force as $1 and $15 on the way.
- The town does the loading and unloading, so no inserters are needed.

### Freight depots (player stores)

- A **freight depot** is a warehouse a company builds on its own land. With one of that company's
  train stops within 10 tiles it is a store that other companies' trains can call at, exactly as
  they call at a town, on their own standing orders. Other players can also trade there by hand.
- The owner writes a **price list** in a panel beside the depot's window: per good, a price to
  sell at, a price to buy at, and how much to buy up to. Goods are physical: the depot sells only
  what is in it and what it buys is put in it. Money moves straight between the two companies;
  nothing is on credit. A company cannot trade with its own depot.
- **A store's prices are its owner's to move at any moment**, by rewriting them or by shifting
  stock under a sliding price, so two rules protect the visitor. A standing order only runs at a
  store if it names its price limit. And a hand trade is only made at a price the window has
  shown: not one that has got worse since, nor one that got worse in the last two seconds. A
  batch of ten or a hundred is priced one at a time as a sliding price moves, so it also waits
  for two seconds after the owner sets a price sliding, stops it, or changes the "up to" amount
  it slides from: that changes what a batch costs even where the price of one is the same. A
  price of nothing counts as no price, and a sliding price never slides below a cent. A depot
  sold with its land starts again with an empty price list.
- **Sliding prices** (the owner's choice, per good): the two prices move with the depot's stock
  by the same curve the towns use. They are as listed when the depot holds the "up to" amount,
  rise as it empties (to at most 3 times) and fall as it fills (to no less than 0.4 times).
- Visiting trains pay the owner's toll on the way in like any other train.
- The ledger's Markets tab compares every town's and store's price for a good; the Stores tab
  lists every depot.
- **Circuit-driven prices are left for later.** The mod has no electricity, so combinators can't
  run; sliding prices cover the common case. If wanted, a depot could read a price from a
  constant combinator placed beside it, or the mod could add a clockwork (unpowered) combinator.

## 8. Trains

- **Coal** — the engine burns coal. A tender wagon behind it carries the supply and a script feeds
  the firebox from it. (The game's own auto-refuel does not do this; see section 12.)
- **Engine classes** — engines are bought, not designed, and each class is its own prototype
  (Factorio fixes power, speed and weight when the game loads):

  | Class | Role | Top speed | Power | Weight | Tank | Thirst | Coal | Base price | Sold in |
  |---|---|---|---|---|---|---|---|---|---|
  | Switcher 0-6-0 | First engine, short hauls | 0.65 | 320 kW | 1,300 | 300 | 1.0 | 1× | $300 | Towns with rail supplies |
  | American 4-4-0 | Express | 1.2 | 600 kW | 2,000 | 600 | 1.0 | 1× | $600 | Towns with rail supplies |
  | Consolidation 2-8-0 | Heavy freight | 0.8 | 1,100 kW | 3,200 | 800 | 1.5 | 1.1× | $1,100 | Railroad and forge towns |
  | Mastodon 4-8-0 | Mountain: strong and fast | 1.05 | 1,500 kW | 3,800 | 1,000 | 1.4 | 1.7× | $1,800 | Forge towns only |

  Speed is in tiles a tick; a train's top speed is the average of its engines' (cars have none of
  their own). Tank is in kilometres of travel at thirst 1. "Coal" is fuel burned for the same
  work. The forge towns are all far from the gold field, so the best engine has to be brought
  west.
- **Cars** — three, sold wherever rail supplies are:

  | Car | Slots | Weight | Price | For |
  |---|---|---|---|---|
  | Boxcar | 40 | 1,000 | $300 | Anything |
  | Ore car | 70 | 2,400 | $350 | Ore and coal in bulk; heavy and slow away |
  | Express car | 16 | 450 | $250 | Gold bars, tools, whiskey; light and quick |

  Measured from a standing start behind an American with three cars, after ten seconds: 121
  tiles with ore cars, 218 with express cars.
- **Paint** — every engine, tender and car has a paint layer and takes any colour from its own
  window. Each class has its own default colour.
- **Water** — each engine has a scripted water gauge that drains with distance travelled, at its
  class's thirst, and refills when the train stops beside a water tower. Each tender adds 1,800
  to the train's tanks, shared between its engines.
- **Water towers** — player-built along the line, fed by a pump on a lake or a well. Other players'
  trains can use them for a fee set by the owner, per unit of water taken; the owner's own engines
  drink free. The fee is set in a small panel beside the tower's own window. Like a toll, a cut
  is immediate and a raise waits five minutes, so a train that set off at one price isn't charged
  another; a map setting caps every fee. A rival sees the fee before filling (above the tower
  with Alt held, and in the panel beside a standing train's window) and is told what was paid as
  the water goes in. The fee goes with the tower if its land changes hands.
- **Running dry** — the script brakes the train to a stop where it is. It stays put, schedule
  intact, until watered. Picking an engine up and setting it down again doesn't fill it: the
  company's next engine of that class starts with the water the last one was picked up with. Coal
  drawn from a dry engine's fire comes back with it.
- **Water barrels** — every town sells them ($3). Thrown at a standing engine, a barrel pours
  100 into its tank and relights it at once, enough to limp to a tower. It works on your own
  engines anywhere, and on another company's only where that engine is in the way: on your
  track or a town's. (Otherwise a rival could send your stranded train limping on to their
  line, to run dry there and pay them demurrage.) A barrel that can't be used is handed back.
  This is the way out when a train runs dry inside a town, where no tower can be built;
  coupling on a second engine is the other.
- Fuel energy and water capacity are tuned so that refuelling and watering stops are part of route
  planning.

## 9. Light processing

Allowed on deeded land only. Processed goods sell for more, and three of them are things a
company would otherwise have to buy. Claims are cramped, so works compete for space with drills,
sidings and stockpiles. There is still no research and nothing is made by hand.

| Works | Price | Burns | Makes |
|---|---|---|---|
| Stone furnace | $40 | Coal or wood | Gold ore → bar; iron ore → plate; copper ore → plate |
| Logging camp (2×2) | $200 | Tools: one lasts 5 minutes | 20 wood every 30 seconds, felling one tree on its own parcel or claim each time |
| Sawmill (3×3) | $250 | Coal or wood | 2 wood → 1 lumber, 3 seconds (one sawmill keeps up with one camp) |
| Smithy (3×3) | $400 | Coal or wood | 2 iron plate + 1 lumber → 1 tools (20 s); or 1 iron plate + 1 lumber → 4 rails (6 s); or 1 iron plate + 1 lumber → 4 conveyor belts (6 s) |

- A logging camp stops, and says so, when no tree is left standing on the land it is on. A
  timber parcel is therefore worth 20 wood a tree: 4,400, 10,800 or 22,140 wood. A stand never
  has more camps at work than it has trees left, and a camp picked up just as a load comes
  out still costs its tree, so wood is never made from nothing.
- The chain closes on itself: an iron parcel, a timber parcel and coal make the tools that fell
  the timber and the rails the line is laid with. Tools are what a camp runs on, so they are no
  longer only a trade good.
- Camps and sawmills are sold in lumber towns and wherever mining supplies are; smithies in
  forge towns and wherever mining supplies are.
- **Conveyor belts** carry goods about a company's own land: from the drills to the furnaces,
  from the furnaces to the siding. A length costs $3 wherever mining supplies are sold, or a
  smithy makes four from an iron plate and a piece of lumber. It is the base game's transport
  belt at half the speed, 7.5 things a second, which is still 240 drills' worth of gold ore.
  There is one kind: nothing goes underground and nothing splits, so a conveyor can't cross track,
  and a claim has to be laid out round that. Like everything that is not railroad, it can be
  set down only on the company's own claim and parcels.
- Whiskey stays a trade good: there is no still, because there is no grain.

## 10. Multiplayer

- **Forces** — one force per player (later: companies with several members). Towns belong to a
  neutral NPC force.
- **Tolls** — the owner of track sets one posted rate per tile, the same for everyone, capped by a
  map setting. A rate change takes effect after a notice period. The owner cannot refuse a train.
- **Player stores** — freight depots (section 7).
- **Leaderboard** — ranks players by net worth: cash, deeds, track, rolling stock and buildings at
  base price, less debts and loans. Market prices are deliberately not used, so the score can't
  be inflated by pushing prices around. It also shows what each company has supplied to towns
  and won in purses.
- **Late joiners** start as everyone does (0.9.0): in Sacramento, with $250, a horse and buggy and
  no land. (Before 0.9.0 a newcomer was given a fresh claim in the gold field. A game begun
  then keeps the claims it has, and stakes no more.)
- **The ending** — a map setting, off by default, gives the game a goal: a net worth to reach
  (a fortune), the first train to run from a Pacific port to an Atlantic one on anybody's track
  (the last spike), or the richest company when the books close after a number of hours. The
  first company to meet it is announced to everyone with the final standings, in the chat and in
  a window, and the game goes on: the others can still play for second place. A goal set afresh
  (another kind, sum or number of hours) is a new race.
- **Other companies' goods are safe from inserters.** Measured headless: an inserter can't take
  from another company's wagon or chest. It can put things in.

## 11. Western feel

Custom sprites are drawn by the scripts in `art/` (see section 13). Cliff explosives become dynamite.
The player is a railroad baron: top hat, frock coat, cane and cigar. His waistcoat, hat band,
cravat, cuffs, collar and coat lining take the player's colour, so companies can be told apart.
He stands with a thumb in his waistcoat, runs with his coat tails flying, swings a pick to take
things up, and lies by his hat when a train runs him down. There are no guns, so he has no pictures
of his own for holding one.
Buildings are the bank, land office, general store, saloon, cabins, freight depot and water tower,
and the 38 that fill the towns (see Towns in section 13).
A possible later feature is the telegraph as a rule: prices of a town are visible only when you
are there, unless a telegraph line reaches it. (The poles are already there to look at.)

**Things to look at and listen to.** Everything in this part is scenery in the strict sense: it
cannot be collided with, picked up, bought, sold, hurt or used, it gives way to whatever a
company builds, and the game plays exactly as it did without it. The terrain and the trees the
map generator makes are not touched (wood is a trade good).

- *Light.* The game runs every pixel through a colour table and blends between tables as the day
  goes round. The day is dry and sunlit (olive greens, warm highlights, slightly faded), dusk is
  amber, the night is as dark as the base game's and a little more indigo, and dawn is rose.
- *The country.* Each chunk is dressed when it is made, by the part of the country it lies in
  (`Geo.region`, drawn by latitude and longitude): saguaro and prickly pear in the Sonoran
  desert, rock pillars in the canyon lands, sagebrush in the Great Basin, poppies and lupines in
  California, bunch grass and sunflowers on the plains, prickly pear and bluebonnets in Texas,
  and here and there bones, a dead tree or a wrecked wagon. What goes where depends on the place
  alone, so every game has the same cactus on the same spot. Desert plants only stand on dry
  ground and flowers mostly on grass, whatever ground the generator happened to put there.
  Nothing is put on a town, a claim or a parcel.
- *The towns.* Chimneys smoke. After dark the windows are lit and throw light on the street,
  street lamps come on in front of each row of buildings, and the lighthouse shows a light. A
  piano plays in the saloon, the sounder clicks in the telegraph office, and the church bell
  rings three strokes at noon.
- *The line.* A telegraph pole stands every 16 tiles beside the straight track a company lays
  on the map (not on another planet or a space platform, where a game with the expansion has any),
  strung with wire to the next; take up the rail and its pole goes with it. Engines chuff in
  time with their work, simmer when standing, and whistle as they pull out of a station.
- *Wildlife.* Herds of buffalo on the plains and wild horses in the West, with their young. A
  herd is brought onto open range just beyond the edge of a player's screen, grazes, runs from
  people and from moving trains, keeps away from towns and from anything a company has built,
  stands still while nobody is near enough to see it, and is taken away again when nobody is
  near. An animal collides with nothing but water: a
  person walks through a herd, a train runs through it, and anything can be built where one
  stands. A hawk circles now and then, tumbleweed rolls through dry country, and at night
  there are crickets and, far off, coyotes.
- *The works.* The track, the burner mining drill (a churn drill under a timber derrick with a
  small upright boiler), the stone furnace (brick, with an arched mouth and a chimney) and the
  wooden chest (a strapped crate) are redrawn. What each does is unchanged.
- *Signals and stops.* The rail signal is a semaphore: a timber mast whose red blade stands out
  level for stop, raised halfway for caution and straight up for clear, with a lamp beside it
  that shows the same colour, lit at night. The chain signal carries a distant signal's yellow
  fishtail blade, and its fourth state (blue) holds the blade at caution with a blue lamp. The
  train stop is a water-and-mail halt: a plank platform beside the track, an open shelter whose
  roof takes the stop's colour, a water barrel, a mail crane and two lanterns (lit, or red). Every
  rail signal and train stop in the game is drawn this way; what they do is unchanged. Signals on
  elevated rails keep the base game's pictures.

The main menu shows three Gold Rush scenes in place of the base game's factories: Virginia City at
midday with a train calling at its station, a freight crossing the prairie towards evening past a
herd of buffalo, and a short train at a water stop in the desert. Each is built by its own script
on an empty map from the mod's own buildings, trains and animals, and leaves out anything missing.

Two map settings switch the wildlife (with the hawks, tumbleweed and night sounds) and the
telegraph poles off, for anyone who would rather not have them.

## 12. Feasibility findings

Tested headlessly on Factorio 2.1.25 with only the base mod enabled. Harness: `tests/proto/run.sh`,
experiments in `tests/proto/mods/gr-proto/control.lua`.

| Question | Result |
|---|---|
| Can a train run on another force's rails? | Yes, with no special setup. Tested with the two forces as enemies (the default), cease-fire and friends: identical behaviour. |
| Can tolls be metered? | Yes. Sampling every 5 ticks, reading the force of the rail under the train's front (`train.front_end.rail.force`) and adding `abs(train.speed) × 5`, metered 82–85 tiles on a stretch of foreign track that is 84 tiles long. |
| Can another force's rail be crossed? | Yes. A second force's rail was placed across an existing line, and a signal beside it, with the manual build check passing. |
| Can a schedule target another force's stop? | Yes — the train drove to and waited at an enemy force's stop. So access to docks and stations must be enforced by the mod, not left to the engine. |
| Does an engine stop when its fuel is taken away? | Yes, but it coasts: from 0.52 tiles/tick it was still rolling after 77 tiles. |
| Can the script stop it sooner? | Yes. `train.speed` is writable in automatic mode. Reducing it by 0.006 per tick stopped the train in 79 ticks and 20 tiles. It stayed put for 300 ticks, and resumed its schedule once the fuel was put back. |
| Does 2.1's burner auto-refuel feed an engine from a coupled wagon? | No. Engines with 1 coal each and 200 coal in a cargo wagon between them ran out and stalled; the wagon still held 200. The tender needs a feed script. |
| Can the fuel be taken and restored exactly? | Yes. Clearing the burner inventory and `currently_burning`, then restoring both along with `remaining_burning_fuel`, gave back the exact partly-burned state. |

Not yet tested: player-driven building and mining across forces (the tests used script-created
entities), a tender feed script, and water tower refilling.

### Factorio 2.1 API notes

From the official 2.1 docs and changelog (stable is 2.1.25; `factorio_version` is `"2.1"`).

- **Nothing the design relies on broke between 2.0 and 2.1.** Trains, schedules, rail ends,
  burners, forces, `storage` and the build events have additions only.
- **The tender does not come for free.** 2.1 adds `BurnerEnergySource::auto_refuel`, but it only
  refills a burner from its own owner's inventory, not from a wagon coupled to a locomotive (tested).
- **Locomotives cannot burn a fluid.** The energy source is burner or void only (electric is added
  in experimental 2.1.26), so water has to stay a scripted gauge.
- **Writing `train.speed` carries a warning** in the docs: the train uses it for its own braking
  calculations. The scripted brake worked in the test, but only on a train with no fuel on a clear
  line; it needs testing near signals and stations.
- **Rolling stock cannot be disabled by script** (`disabled_by_script` is ignored for it), so taking
  the fuel away plus braking is the way to stop a dry engine.
- **Renames to remember when writing code:**
  - `entity.fluidbox` is gone; use `get_fluid`, `set_fluid`, `add_fluid`, `remove_fluid`.
  - Furnace inventories are `defines.inventory.crafter_input` / `crafter_output`.
  - `entity.active` and `entity.minable` are no longer writable; use `disabled_by_script` and
    `minable_flag`.
  - Items use `fuel_categories` (a list), recipes use `categories`.
  - Vehicles use `braking_force` and `friction_force`.
- **Scenery that costs nothing** (all tested headless unless it says otherwise):
  - Colour tables are 256 by 16 pixels, sixteen squares of red across and green down, one for
    each level of blue. `planet.surface_render_parameters.day_night_cycle_color_lookup` is a list
    of `{time, file}`; 0 is noon and the sun is down from 0.45 to 0.55.
  - `stateless_visualisation` works on any entity and is drawn only: an animation (chimney
    smoke) or a light with `minimum_darkness` (window light). A sprite layer with `draw_as_glow`
    is not darkened by the night.
  - A lamp takes a void energy source and then lights itself at dusk with nothing to feed it.
  - An electric pole has no direction: `direction` is ignored when one is created and cannot be
    set. Hence four pole prototypes. `auto_connect_up_to_n_wires = 0` stops poles wiring
    themselves; wires are added with `connect_to(..., defines.wire_origin.script)`.
  - An entity with an empty collision mask on the neutral force is in the way of nothing a
    player builds, but it is not removed either: the script clears it. Decoratives are cleared
    by the game from under track but not from under a chest.
  - A unit whose collision mask is one layer of the mod's own, put also on the tiles a person
    can't walk on, keeps out of water and collides with nothing else: it can be built over and
    is never struck by a train. `find_non_colliding_position` respects the layer; `create_entity`
    does not.
  - The `wander` command did not move a lone unit on the neutral force in twenty seconds. A
    compound `go_to_location` then `stop` does what is wanted, so grazing is scripted.
  - A mod's runtime settings can be written only by that mod.
- **Elevated rails** are not needed, but a player may have that mod enabled, so rail code should
  not assume every rail is at ground level.

## 13. Build order

1. **Solo core** — starting claim, gold, bars, bank, towns with live prices and treasuries,
   standing orders, goods bought with dollars. Done.
2. **Steam** — tender, water gauge, water towers. Done.
3. **Land** — claims enforced, parcels for sale, open-range build rules. Done.
4. **Multiplayer** — per-player forces, tolls, town stations, player stores, leaderboard. Done.
5. **Flavour** — western art and naming (buildings and rolling stock done), telegraph.

Per-force data and deterministic scripting are in place from step 1.

### What exists so far

- **Map** — section 3, built by `art/make_map.py` into `scripts/mapdata.lua` and applied chunk by
  chunk as the map generates (`scripts/geo.lua`, `world.lua`). Natural ore, lakes and biters are
  removed. Towns and parcels that fall in water or on top of each other are moved to the nearest
  clear ground.
- **Towns** — every town stands inside its station loop and is laid out to its own plan, made by
  `art/make_towns.py` from a seed that is the town's name and written to `scripts/townplans.lua`;
  `world.lua` only puts down what the plan says. A town is up to four streets of buildings
  facing south, with the trading post and a saloon on the main street, a railroad depot by the
  platform, a town pump, and freight and wagons in the street behind the depot. The nine bank
  towns have a bank and a land office. A town of size 1 has about 28 buildings, the largest about 40.
  Each kind of town has buildings of its own: boomtown, a grand hotel and an assay office; port,
  warehouses and a ship chandler (and a lighthouse at the four sea ports); railroad town, an engine
  house; mining camp, a mine head, tents and a miners' supply; lumber camp, a bunkhouse and lumber
  stacks; coal town, a tipple, coal heaps and a company store; forge town, an iron works and row
  houses; distillery town, a still house, a cooper and barrels. Los Angeles, Santa Fe, Monterrey
  and Mexico City are built of adobe round a mission church. Boomtowns, ports, railroad and forge
  towns are paved all over; the rest stand on bare earth with paved streets. A game begun under
  an older version has its towns rebuilt when it is loaded (`W.refit_towns`, `C.TOWN_PLAN`).
  A town that a later version adds to the map is built in such a game as it would have been at
  the start, with its station turned the way the game's others run, a name board for every
  company and a tag on every map (`W.add_missing_towns`). It is built only where nothing a
  company has built stands and no claim or parcel lies, since a town clears its ground; until
  then everyone is told it waits, and it is tried again whenever the game is loaded after a
  change of mods.
- **Companies** — every player gets their own force, $250, a horse and buggy and a spawn point in
  Sacramento, and no land: the first parcel is bought or bid for at the land office (0.9.0;
  `C.START`, `C.START_ITEMS`). A game begun before 0.9.0 keeps its 48×48 claims in the gold
  field. Companies are at cease-fire with each other.
- **Rules** — no research. The only recipes are the furnace's (gold ore → gold bar, iron ore →
  iron plate, copper ore → copper plate) and the works' (felling, lumber, tools, rails; section
  9), and none can be made by hand. Ore can be dug only by drills, never by hand.
- **Industry** — timber parcels, logging camps, sawmills and smithies as in section 9
  (`scripts/industry.lua`). A game begun on an older version is given the timber parcels
  wherever nothing has been built on the land, and any window left open in the save is shut.
- **Land** — anything on your own claim or parcel; nothing on someone else's, on an unsold parcel or
  in a town square; on the open range only track, signals, stations, rolling stock, water towers,
  pumps and pipes. A build that breaks the rule is handed back. Parcels are bought, handed back and
  offered for sale in the land office tab of any bank town's trading post; tax and resale work
  as in section 4, and land is its holder's until it is sold.
- **Money** — per-company balance; every bank trades gold bars at a fixed $50 both ways and lends as in section 5.
  A payment between companies that can't be met becomes a debt, settled from the debtor's next
  income, so money is never created. Debts never run in a ring: what two companies owe each
  other is set off, and if A owes B, B owes C and C owes A, the smallest of the three is struck
  off each.
- **Prices** — the formula in section 6, with a treasury per town and per-minute production,
  consumption and income.
- **Town growth** — a town kept stocked to 25% of target in everything it uses gains a level after
  20, 40, 60 and 90 supplied minutes; each level adds 25% to its rates, targets, income and
  treasury cap.
- **Trading** — by hand in the trading post window, or by train: a train stopped at a town's
  platform or a depot's station trades on its owner's standing orders, 40 items per order every
  20 ticks (`scripts/docks.lua`, `market.lua`).
- **Town stations, freight depots, growth purses** — as in sections 6 and 7 (`station.lua`,
  `depots.lua`, `economy.lua`).
- **Engine classes, cars, paint, water barrels** — as in section 8.
- **Towing and town yards** — as in section 4 (`scripts/trains.lua`).
- **Steam** — engines have a water tank (by class, plus 1,800 per tender shared between
  the train's engines). A dry engine's fire is drawn; a train with no wet engine brakes to a stop
  and waits. Engines stopped within 8 tiles of a water tower take on water, paying a fee for someone
  else's tower, and relight at half a tank. The firebox holds one stack of coal and is fed from the
  tender.
- **Water fees** — each tower has its own fee, set by its owner in a panel beside the tower's
  window. Default $0.02 a unit until set, capped by a map setting (default $0.10); a cut is
  immediate, a raise takes 5 minutes. Charged where the water is metered, once a second, through
  the same accounts as tolls; the fee is written above the tower (Alt) and shown beside a standing
  train's window. Raises waiting are settled on the ten-second job, which looks only at towers
  with one pending (`scripts/steam.lua`, the panel in `gui.lua`).
- **The ending** — section 10. A map setting (none, fortune, last spike, books close; none by
  default) with a sum ($100,000) or a number of hours (6) of its own. Checked on the ten-second
  job just after net worth is counted; the last spike is noticed as a train stops at a town,
  which the game already reports. Announced once, with the standings, and play goes on
  (`scripts/goal.lua`). The leaderboard and the guide say what the goal is.
- **Main menu** — section 11 (`prototypes/menu.lua`, and the scenes in `prototypes/menu_scenes.lua`,
  which the headless tests build too). The scenes need no save: each one's init
  script makes the chunks, lays the ground and puts everything down, looking up every name first.
- **Tolls** — metered every 5 ticks from the owner of the rail under the front of the train.
  Default $0.05 a tile, capped at $0.25; a cut is immediate, a raise takes 5 minutes.
- **Leaderboard** — cash less debts and loans, plus land at purchase price, plus track, rolling stock and
  buildings at base price, recomputed every 10 seconds. Cargo and gold held are not counted yet.
- **Windows** — a readout (balance, water gauge while riding, ledger button); the trading window
  for a town or a store (trade, standing orders, bank, land office); the price list beside your
  own depot; the water gauge, "Send this train to" list and couplings beside a train's window
  (the couplings beside a car's too); and the
  ledger (leaderboard, railroad and toll rate, markets, towns, stores, standing orders, how to play).
  A town's trading window opens on a card of the town (level, a bar to the next, population,
  treasury, what it is short of, chief supplier, your share and the next purse), and the
  leaderboard on a card of your own company. Help text is grey and the figures are only written
  when they change. The trading window and the ledger open where they were left, and the ledger
  on the tab last looked at (`storage.gui_where`, `storage.gui_ledger_tab`).
- **Town labels** — under a town's name is a badge with its level and its population, and its
  map tag has the level as its icon (a number signal) and the kind and population in its text.
  Both are drawn again only when the town grows (`W.town_grew`), and once for every town when a
  game from an older version loads (`W.relabel_towns`). Population is for show only
  (`C.POPULATION`, `E.population`): nothing in trade, growth or net worth reads it.
- **Art** — drawn from scratch by scripts in `art/`: `make_art.py` (general store, bank, saloon,
  land office, cabin, water tower, freight depot, logging camp, sawmill, smithy, gold ore, icons,
  thumbnail), `make_towns.py` (the towns' other buildings and their plans) and `train3d.py` (four engines, the tender, the boxcar, the ore car and the express
  car from 64 angles, each with a paint mask and a shadow) and `baron.py` (the player's character:
  standing, running and swinging a pick from 8 sides, running from 18 for the game's gun slot,
  and two ways of lying dead; it replaces every armour's pictures in `data-final-fixes.lua`).
  `make_scenery.py` draws what stands on the range (saguaro, prickly pear, rock pillars, dead
  trees, bones, wrecked wagons), what lies on it (sagebrush, grass, flowers, stones), the
  telegraph pole, the street lamp, chimney smoke, tumbleweed, and the redrawn drill, furnace and
  crate; `wildlife.py` the buffalo and horses (grazing and running, 16 ways, 8 pictures each)
  and the hawk; `make_luts.py` the four colour tables; `make_sound.py` every sound, synthesised
  (an original piano tune among them) and encoded with ffmpeg; and `make_rails.py` the track.
  The track is the one place the base game's art is used at all: each layer of each piece keeps
  the base game's outline, so that the pieces line up, and is filled with the script's own
  material. The stops at the ends of a line are drawn from nothing.
  `make_art.py` and `make_towns.py` also write, for each building, a picture of its lit windows
  alone (the game draws it unlit by the night), where its chimney smoke rises and where its
  light falls. `make_signals.py` draws the semaphore signals (16 ways, a picture for each state,
  with the lit lamp as a glow layer) and the train stop (4 ways) with `train3d.py`'s renderer;
  `prototypes/signals.lua` puts them in place of the base game's structure pictures in
  `data-final-fixes.lua`, keeping the rest of the base picture set (which picture each place on
  the track uses, the rail piece, the lights, the circuit connector).
  Shadows and paint masks are kept at half the size and drawn at twice the scale (a soft shadow
  or a colour laid over black loses nothing), and building shadows are cut to what they cover.
  `make_belts.py` draws the conveyor: a canvas belt with laced joints between timber stringers,
  as one sheet of the game's own belt layout (four ways, eight bends, a start and an end for
  each way, 16 pictures each), drawn in the belt's own measure and bent to each piece so that
  the joints of one tile run on into the next.
  The pipe is riveted sheet iron with bolted flanges on timber sleepers, with no glass window;
  where it goes underground it turns down into a timber-curbed hole; and the pump is a wind
  pump, a timber tower on a staging over the water whose wheel always faces the same wind
  (0.9.2, `art/make_pipes.py`, `prototypes/water.lua`). The pipe pictures keep the base game's
  names and sizes, so every prototype that draws a pipe or a pipe cap is redrawn by a change of
  file name. Buried pipe is of the period (cast-iron and bored-log mains); a buried conveyor is
  not, and there is none.
  The burner inserter, signals on elevated rails, elevated rails themselves and
  the character's reflection in water are still the base game's.
- **Scenery and wildlife** — section 11. `scripts/scenery.lua` dresses each chunk as it is
  shaped (and, for a game begun with an older version, the chunks it already has, six a second,
  putting nothing where anything stands), clears whatever of it is built over, keeps the
  telegraph in step with company track, lights the towns and rings the bell.
  `scripts/wildlife.lua` keeps the herds, the hawks and the tumbleweed and plays the sounds of
  the night. Its random numbers come from a counter in the save, so every player's game does
  the same. The prototypes are in `prototypes/` (`atmosphere.lua`: light and sound;
  `scenery.lua`; `redraw.lua`: track, drill, furnace, crate; `wildlife.lua`), the numbers in
  `C.SCENERY` and `C.WILDLIFE`, and the two map settings in `settings.lua`.
- **Code** — `scripts/config.lua` (all tuning numbers), `economy.lua`, `world.lua`, `station.lua`,
  `companies.lua`, `land.lua`, `geo.lua`, `mapdata.lua` (generated), `steam.lua`, `docks.lua`,
  `depots.lua`, `market.lua`, `trains.lua`, `industry.lua`, `gui.lua`, `scenery.lua`, `wildlife.lua`, `goal.lua`; remote interface `GoldRush`.
- **Documentation** — `python3 tools/make_docs.py` writes `docs/` from the mod itself: pages for
  the map, towns, market, trains, industry, the rules' figures, the art, the code and the
  changelog, a picture of every building, vehicle, icon and town plan, and a tuning editor
  (`docs/config-editor.html`) that shows `scripts/config.lua` and `data.lua` as a form and
  rewrites only the numbers changed. It also compares the figures quoted in this file, the
  pitch, the portal text and the game's guide with the mod (the list is in
  `tools/docs/sync.py`; a figure quoted somewhere new should be added to it) and `--fix`
  corrects stale ones. `--check` is the quick form of that, run at the end of the tests and
  before packaging. Nothing in `docs/` is loaded by the game or packaged.
- **Homepage** — the same run writes `site/`: the same pages for players, online at
  https://goldrush-factorio.netlify.app (the `homepage` in `info.json`). Its overview is a front
  page (what the mod is, how to start), and what only makes sense with this folder to hand is
  left out: the tests, the release steps, the list of cross-checks, the names of source files a
  figure comes from. The sentences that differ are in `tools/docs/pages.py` under `self.public`.
  `site/` is plain files. It is put online by deploying that folder, and nothing else, to the
  Netlify project `goldrush-factorio` (`npx netlify-cli deploy --dir site --prod --site
  907cf27a-6443-46b0-ac5c-80ce5f0b6bfc`, or the Netlify connector). Never deploy from the
  project's top folder: `.env` is there.
- **Testing aid** — `/gr-money <amount> [player]` adds money to a company (admins only).
- **Publishing** — the mod is on the Factorio mod portal as `GoldRush`
  (https://mods.factorio.com/mod/GoldRush), MIT licence. `tools/package.py` builds
  `dist/GoldRush_<version>.zip` with only what the game loads; `MODZIP=dist/... tests/core/run.sh`
  tests that zip; `tools/publish.py` uploads it with the key in `.env`. For a new release: raise
  the version in `info.json`, add an entry to `changelog.txt`, run `python3 tools/make_docs.py`,
  run both test suites, package (which refuses while the documentation is stale), test the zip,
  publish. A release does not carry the portal page's own text: `python3 tools/portal.py details`
  sends the homepage, the summary and the long description (`tools/portal-description.md`),
  `python3 tools/portal.py pictures` makes and uploads the gallery pictures, and
  `python3 tools/portal.py show` says what differs. After a release, deploy `site/` again too.
- **Tests** — `tests/core/run.sh 78100` runs 427 headless checks over about 22 game minutes.
  That includes a stand-in player that opens every window and uses every control, checked against
  the game's own API description, plus static checks of the locale file, the picture sizes and the documentation
  (see `tests/core/README.md`).
- **Speed** — the game is to hold 60 updates a second however many companies and trains it
  has, so nothing the scripts do every second may grow with the number of things standing
  still. Three rules keep it so. Only trains that are moving, or inside a town's station, are
  looked at every few ticks (water, tolls, dues); the game itself picks out the moving ones.
  What takes a search of the map to find out (whose way a standing train is in, the water
  towers beside a standing engine, which store a station serves) is found once and kept until
  the train moves or something of that kind is built, taken away or changes hands; each is
  looked for afresh every so often all the same, for the sake of scripts that build without
  raising an event, and the things kept take turns at that: the track under standing trains is
  read again four trains a second (more in a bigger game), and the second look for a town's
  track or a water tower comes up to nine seconds late, by the train's number, so that trains
  which stopped together never all look again on one tick. And each once-a-second job has a
  tick of the second to itself, with the players' windows taking turns, so no tick does a
  second's work at once; work over many things of one kind is shared out the same way, a few to
  a tick: the towns' stations are looked over for jams one town a tick, on two ticks of each
  second, so each town still every 30 seconds, and the herds are looked after one a tick, each
  every two seconds. A herd nobody is near enough to see stands still and is left alone, and the
  game does not keep the animals apart (the script gives each its own spot). A new chunk of map
  costs little: Nauvis's own map settings leave out ore, lakes and biters, so there is nothing to
  take away but now and then; the sea and the coast are cut from tables made once and used
  again; and what is left to clear is found in one search. The chimney smoke is part of the
  buildings' prototypes, so no script touches it and only what is on screen is drawn. A table in
  a window corrects the cells that have changed; it is put up again only when its rows change.
  `tests/perf/run.sh` times a busy game tick by tick (about 212 trains, towns trading, herds,
  camps, telegraph and a rider making new map) and fails when the slowest tick, the 99th
  percentile or the ticks over a sixtieth of a second go past their budgets; the time the
  game's own map generator takes is left out of the last (see `tests/perf/README.md`).

The game's lists (0.9.2, `prototypes/catalogue.lua`): every item that is part of the game (what
the towns trade, gold, stone, and what the open recipes use and make) carries the game's
"always-show" flag, because the game leaves an item out of its selection lists when the only
recipes that make it are locked, which with Space Age hid coal from an inserter's filter.
Everything else is hidden from the lists and from Factoriopedia: items, the entities they
place, fluids but water and steam, and the locked recipes. Blueprint and planner tools, the
country's own trees, rocks and cliffs, and tiles are left as they are.

Not built yet: circuit-driven store prices, the telegraph as a rule (section 11), a still
(whiskey is only traded), shared companies, townsfolk, and western inserters.

Known limits: a company can lay track
right up against another's rail end and so stop it being extended that way; nothing prevents it.
A towed train is handed back whole, so its owner can drive it on to the same line again; it
then pays demurrage for another ten minutes before it can be towed again. Towing is the same as
picking the cars up: a wagon's slot filters and the lump of coal burning in the firebox are not
kept. A train that shuttles more than 40 tiles back and forth along a rival's line never
"stands", and so is neither charged nor towed.

Not verified, because the headless game has no player and draws nothing: how any window looks,
the panels that sit beside the train and depot windows, opening a rival's depot with the open
key, whether the train window's own station list shows other companies' stops, the `/gr-money`
command, the map tags and the towns' level badges, mining another company's entities, throwing a water barrel (the pouring
is tested, the throw is not), and how the sprites and paint look in the game. That goes for all
of section 11's scenery too: the colour of the light, the lit windows and lamps, the smoke, the
animals' gaits, the hawk and the tumbleweed have only been seen as pictures put together
outside the game, and no sound has been heard at all (each was checked as a spectrogram). The
headless game does not open a sound file, so a sound the game cannot read would show only then.

## 14. Open tuning (numbers to settle in play)

Gold trickle rate and bar peg; town stock targets, elasticity and spread; treasury size and income;
station dues and how long an idle train may hold a platform; growth purses; engine prices, power,
tanks and thirst; toll cap and notice period; coal and water range per tender; parcel prices;
demurrage rate and grace; how long before a train can be towed; car sizes and weights; what a
barrel holds; wood per tree, a tool's life, and the smithy's recipes (rails made from bought
plate and lumber cost slightly more than rails bought, on purpose: the saving is in making your
own); how much of a deposit its second ore and its trace are, how often the trace is gold, and how
rich or poor a deposit can be; how long prospecting takes and what the surveyor charges; how long an auction runs, the
least raise, and the last-minute extension; how fast a drill digs.
