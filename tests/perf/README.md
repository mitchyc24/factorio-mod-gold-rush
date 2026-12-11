# Speed benchmark

The game should hold 60 updates a second however big it gets. A tick has 16.7 ms; whatever the
mod's scripts take comes out of that, and one long tick is a dropped frame however short the
ticks around it are. So what counts here is the slowest tick, not the average.

`run.sh [ticks]` links the mod and the `gr-perf` driver into an isolated Factorio write directory
(default `$TMPDIR/goldrush-perf`, override with `WORK=`), creates a map, and at tick 10 builds a
busy game on it: eight companies, each with twenty trains parked on sidings of its own (every
other engine short of water, with no tower near), five trains left standing on a neighbour's
track, three stores with stations, a train running up and down a line, two logging camps at work
on its claim and the telegraph along all its track (the rails are laid as a player lays them).
Four of the companies also run a train round a loop from a town's east face to its station,
selling gold and whiskey and buying rails there (the loop has no signal, so the town reports a
jam every thirty seconds, as it would in a real game). That is about 212 trains and 220 engines.
On the range east of the yards ten herds of buffalo and horses are kept (no player is near, so
the driver keeps them, as the tests do), one of them is frightened every four seconds, and there
are always hawks and tumbleweed about. From tick 600 somebody rides east from out in the Pacific
at a tile a tick, about the speed of a fast train, and the map is made around them (the chunks
within three of the rider), so the mod's work on each new chunk is timed too: sea, coast,
mountains and plains. Everything else the mod does on a timer runs as in any game: the towns'
trade every ten seconds, the jam checks, demurrage, the engines' water and coal, the meters, the
map tags of eight companies. Only the windows and the noon bell need players, and there are
none.

The game then runs with `--benchmark-verbose all` and `tests/tools/perf_stats.py` reads the time
of every tick from tick 600 on: the whole update and the part spent in scripts, as mean, median,
99th percentile and worst, the six slowest ticks, and how many ticks took longer than a sixtieth
of a second.

**It fails** (exits with 1, naming the budget) when the game goes over budget:

| Budget | Default | Override |
|---|---|---|
| the slowest tick's script time | 6 ms | `WORST=8 tests/perf/run.sh 9000` |
| the script time 99 ticks in 100 stay under | 2 ms | `P99=` |
| ticks whose update, apart from the game's map generator, took longer than 1/60 s | none | `LATE=` |

It also fails if the busy game was never built or a script error stopped it.

The defaults are about half as much again as 0.7.2 measures on the laptop it is developed on
(below). They can't be much closer: the same tick of the same game takes a millisecond or two
more in one run than in the next, so 0.7.1 and 0.7.2 as first written each showed a slowest tick
anywhere from 3.5 to 6.5 ms over a dozen runs. Compare builds on several runs, not on one. A
slower machine may need looser budgets.

Two things were tried as budgets and dropped. A 99th percentile of 1 ms can't be met with two
hundred trains: the engines' job and the demurrage job each take a little over 1 ms once a
second, and two ticks in sixty is more than one in a hundred. And every tick that runs over a
sixtieth of a second in this game does so in the game's own map generator, 20 to 50 ms over a
chunk as the rider makes new map (17 to 32 such ticks a run, with at most 0.4 ms of script in
any of them), so those ticks are counted and printed but only the rest of the update is held
to the budget.

```
tests/perf/run.sh 9000                      # this folder's mod; 9000 ticks takes in the half-minute rechecks
MOD=/path/to/an/older/checkout tests/perf/run.sh 9000   # the same game on another copy of the mod
```

The figures are for comparing one build with another on the same machine. Run it alone; another
Factorio running beside it makes every tick look slower.

## What 0.7.2 showed (2026-12-11, `run.sh 9000`, three or four runs of each, taken in turn)

| | script time, mean | 99th percentile | slowest tick | ticks late in the map generator |
|---|---|---|---|---|
| this game, 0.7.1 | 0.113 to 0.115 ms | 1.46 to 1.49 ms | 4.3, 4.6, 6.2 ms | 43, 57, 63 |
| this game, 0.7.2 | 0.110 to 0.115 ms | 1.34 to 1.38 ms | 3.2, 3.2, 4.0 ms | 17, 18, 32 |
| 0.7.1's game (208 parked trains), 0.7.1 | 0.071 to 0.072 ms | 1.35 to 1.44 ms | 3.5, 3.6, 4.6, 5.1 ms | none |
| 0.7.1's game, 0.7.2 | 0.071 to 0.073 ms | 1.35 to 1.43 ms | 3.0, 3.0, 3.4, 3.9 ms | none |

(0.7.1's game is `tests/perf` as it was in 0.7.1, run on both versions with `MOD=`.) The mean
is where it was: the towns' jams and the herds were never a large part of it. What 0.7.2 buys
is in the slow ticks and in new map, where about half as many ticks run late.

The slowest ticks of 0.7.1 were all in two once-a-second jobs, and came from things done for
many standing trains on the same tick:

- **Reading the track again under standing trains** (`way_of` in `scripts/trains.lua`). What is
  kept about a standing train was read afresh after half a minute and more, as each train came
  due: none in most seconds, six to sixteen in others. They now take turns at the end of the
  demurrage job, four a second (more in a bigger game), and fewer in a second in which trains
  that had just stopped were read anyway. Demurrage ticks over 3 ms: 14 and 16 in four runs
  before, 5 after.
- **Looking again for a town's track and for water towers** (`find_in_town`, `towers_near` in
  `scripts/steam.lua`). Both were done again ten seconds after the first look, so trains that
  stopped in the same second did it on the same tick for as long as they stood: here a tick of
  2.7 ms every ten seconds, with one of 5.9. The second look now comes up to nine seconds
  later, by the train's or engine's number. That tick takes 1.25 ms, the same as the seconds
  around it.

## What else changed in 0.7.2

- **Town jams** are looked for one town a tick, on two fixed ticks of each second, instead of
  all 28 towns on the ten-second tick (`station_jams` in `control.lua`, `W.find_jams_at`). Each
  town is still looked at every thirty seconds and the messages are the same.
- **Herds** are looked after one a tick, each every two seconds as before, instead of all on one
  tick; a herd nobody is near enough to see (`C.WILDLIFE.sight`) stands still and is left alone;
  and the game no longer keeps animals apart from one another every tick (`do_separation` off:
  the script already sends each animal to a spot of its own). An animal's picture still changes
  by putting another animal in its place, since a unit's pictures can't be changed while it
  stands. The herds could go past `max_herds` by one for every player but the first; now at
  most one herd is brought on at a time.
- **New chunks of map**: Nauvis's map settings switch off natural ore, lakes and biters from the
  start (`data-final-fixes.lua`), instead of the script switching them off once the game had
  begun; the sea and the coast are cut from tables made once and used again (a chunk of sea had
  meant 2,048 new tables, about 0.44 ms of Lua; now about 0.09 ms, measured with `lua5.4`
  against the map data); and what the map generator left that has to go is found in one
  search of the chunk instead of two.
- **Chimney smoke** was looked at and left as it is: it is part of each building's prototype
  (`stateless_visualisation`, `data.lua`), so no script runs it, nothing about it is updated,
  and the game draws only what is on screen.

## What it showed (2026-12-11, version 0.7.0 against 0.7.1, `run.sh 9000` for both)

| | script time, mean | slowest tick | ticks over 16.7 ms |
|---|---|---|---|
| 0.7.0 | 0.61 ms | 46 ms | 76 in 8,400 |
| 0.7.1 | 0.07 ms | 3.6 ms | none in 8,400 |

In 0.7.0 three things grew with the number of trains, parked or not: whose way each standing
train was in was worked out afresh every second from the track under every car (about 25 ms a
time here), water and tolls were metered every five ticks for every engine whether it moved or
not (1.5 ms a time), and every standing engine short of water searched for a tower every second
(2.7 ms). See `scripts/steam.lua` (`S.sample`, `S.service`) and `scripts/trains.lua` (`way_of`)
for what is kept now and when it is dropped.

## The windows

The headless game has no players, so this benchmark opens no windows. They were timed on a copy
of a save from a real multiplayer game, in which the players who were online stay connected: a
scratch mod opened the ledger for each of them on the Markets or Towns page and moved them a
tile every 20 ticks, as if walking. With four players, the slowest tick went from 6.9 ms (0.7.0)
to 1.9 ms: the tables now correct the cells that changed instead of being taken down and put up.
