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
| the slowest tick's script time | 5 ms | `WORST=8 tests/perf/run.sh 9000` |
| the script time 99 ticks in 100 stay under | 1 ms | `P99=` |
| ticks whose whole update took longer than 1/60 s | none | `LATE=` |

It also fails if the busy game was never built or a script error stopped it. A slow machine
may need a looser `WORST`; the 99th percentile and the late ticks are what matter most.

```
tests/perf/run.sh 9000                      # this folder's mod; 9000 ticks takes in the half-minute rechecks
MOD=/path/to/an/older/checkout tests/perf/run.sh 9000   # the same game on another copy of the mod
```

The figures are for comparing one build with another on the same machine. Run it alone; another
Factorio running beside it makes every tick look slower.

## What changed in 0.7.2 (not yet timed: there was no game to run it on)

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
