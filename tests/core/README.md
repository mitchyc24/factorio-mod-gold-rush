# Core tests

`run.sh [ticks]` links the mod and the `gr-test` driver into an isolated Factorio write directory
(default `$TMPDIR/goldrush-core`, override with `WORK=`), with only the base mod enabled, creates a
map and runs it with `--benchmark`. Results land in `results.log`; a line starting `FAIL` is a
failed check. The last checks run at tick 78,000, so use `run.sh 78100` for the full set (about
two minutes). `run.sh 7000` covers everything except the slow land-tax, growth and purse checks
in about twenty seconds.

`DLC=1 run.sh ...` runs the same checks with Space Age, Quality, Elevated Rails and the recycler
enabled as well. The mod is designed for the base game, but that is how it loads when it is
simply switched on in a game that owns the expansion, so both ways are kept passing.

## What is checked

In the game (`mods/gr-test/control.lua`): the map (coastline, sea, mountains, towns on dry land,
parcels and their ore or timber, no stray ore, lakes or biters), companies and claims, the price model
(including that buying and selling straight back never pays), the bank, loans and interest,
debts (set-off between two companies, a ring of debts), land rules, parcel sales (at the price
shown), land tax, resale (the owner standing on the land), land kept and taxed though bare,
deposits (three ores in every one: the district's ore the main one, a second and a trace, each
within its share; gold second in gold country and no more than the trace elsewhere; no two
alike, nothing in the ground of unsold land; ore found under older rules kept as it lies), prospecting (time on the land in more than one visit, the surveyor's fee
and where it goes, what one company knows kept from the others, the ore found when the holder
has prospected and at once for a buyer who had, a game from before prospecting put right, a
drill on mixed ground digging more than one ore, slowly), auctions (no bid after the time is up, a beaten bidder's money paying what they owe, sold outright with one
company, the opening bid at the price or more, the 5% raise, a bidder's money held and given
back, the last-minute extension, the deed going for what was bid), tolls, running dry and watering, a water tower's fee
(the usual fee, set only by the owner, a cut at once and a raise after notice, the map setting's
cap, the owner's own engines drinking free), the ending (no goal, a fortune won once and again
when set afresh, the books closing, the last spike from ocean to ocean), the tender (never
sold as cargo, filled by a coal order), engine classes (weight, tank, thirst, top speed, paint,
water kept when an engine is picked up), where rolling stock, signals and stations may be put,
a rival's car or engine coupled on (parted, schedule kept, a train of a train group left in its group with the group's schedule), demurrage (on a
line, across a line, on a spur joined to a line with no signal, right of way, what is kept about standing trains read again a few a second), stray signals, station names and name boards (one in every town, beside no track), towns
(a landmark of its kind in each, nothing standing on anything else, an older game's towns
rebuilt, a town added to a running game, but not on top of a company's track), claims keeping clear of
built land but not of ghosts, town stations (track, signals, one train at
a time, dues, jams), trains trading at a town and at a rival's freight depot, depot price lists
(sliding prices, no free goods, reset on change of owner, orders needing a limit), the
leaderboard, town growth and purses; industry (who may fell a parcel's timber, a logging camp
felling a tree a load and wearing out its tools, a camp with no tools or no trees, the sawmill
and smithy, a felled parcel returning to the range, parcels added to a running game); the cars
(sizes, weights, a race between ore cars and express cars); water barrels (a dry engine relit, a
full tank, no engine); towing (too soon, not yours, the yard at the nearest town, collecting
in parts, a train left on a town's track); and the scenery and wildlife (each part of the
country where it is on the map and growing its own plants, nothing scattered over a town, a
claim or a parcel, nothing of it in the way of a building, cleared when built over; a telegraph
pole every 16 tiles beside straight track, wired from end to end, shared by two tracks side by
side, gone with its rail, none on a town's track, none on another surface, the map setting; street lamps in every town;
an older save dressed, strung and lit once; the redrawn drill, furnace, chest, track, signals
and train stop unchanged in what they do; a herd that blocks no building and no track, cannot be hurt, runs
from what frightens it, settles again and is taken away when nobody is near; the hawk and the
tumbleweed). The map generator's ground differs from game to game, so the plants are checked on
ground the test lays itself.

The windows (`mods/gr-test/guitest.lua`, `guimock.lua`): the headless game has no player and no
screen, so the mod's window code is run against a stand-in player. `control.lua` in the mod loads
`guitest.lua` into its own Lua state when `gr-test` is enabled, so the real code runs on the real
game state. The stand-in accepts only what the Factorio API description says a GUI element
accepts (element types, `add` parameters, attributes for that type of element, style attributes,
sprite paths) and raises an error for anything else, as the game would. The test opens every
town's trading window on every tab, trades by hand, sets orders, uses the bank and land office,
the depot price list, a rival's depot, the fee beside a water tower (anchored to a window the game has), the final standings, the train panel (a train group set there is on record when it shuts) and every ledger tab, collects a towed
train from a town's yard, tows one from the ledger, and presses every control once. It also checks that a typed number waits until the typing stops, that an absurd
number is ignored, that a store's price which has got worse can't be traded on until it has
been shown a while, nor a batch while a change to how the price slides is new, and that a deed is never sold at a price or by a seller the window didn't
show. It cannot tell how a window looks.

- `mods/gr-test/guispec.lua` is generated from the game's `doc-html/runtime-api.json` by
  `tests/tools/make_guispec.py`. Regenerate it after a Factorio update.

After the run (`tests/tools/`):

- `check_locale.py` — every `gold-rush.*` key the code names, and every key the windows showed,
  has text with enough parameters; every `gr-` prototype has a name.
- `check_sprites.py` — every picture a prototype points at exists and is at least as big as the
  prototype says, every character, animal and signal sheet holds a row of frames for each direction,
  every track sheet is exactly the size of the base game's sheet it stands in for, every colour
  table is 256 by 16, every sound file named is there, and every icon is 64 pixels square. The headless game never loads a picture,
  so without this a wrong size would only show as an error in the real game.
- `tools/make_docs.py --check` — the pages in `docs/` were made from the mod as it is now, every
  figure quoted in `DESIGN.md`, the pitch, the portal text and the game's guide agrees with the
  mod, and `changelog.txt` is in the game's format. If it fails, run `python3 tools/make_docs.py`
  (with `--fix` to correct the stale figures) and look at what changed.
