# Speed benchmark

The game should hold 60 updates a second however big it gets. A tick has 16.7 ms; whatever the
mod's scripts take comes out of that, and one long tick is a dropped frame however short the
ticks around it are. So what counts here is the slowest tick, not the average.

`run.sh [ticks]` links the mod and the `gr-perf` driver into an isolated Factorio write directory
(default `$TMPDIR/goldrush-perf`, override with `WORK=`), creates a map, and at tick 10 builds a
busy game on it: eight companies, each with twenty trains parked on sidings of its own (every
other engine short of water, with no tower near), five trains left standing on a neighbour's
track, three stores with stations, and a train running up and down a line. That is 208 trains
and 216 engines. It then runs with `--benchmark-verbose all` and `tests/tools/perf_stats.py`
reads the time of every tick from tick 600 on: the whole update and the part spent in scripts,
as mean, median, 99th percentile and worst, the six slowest ticks, and how many ticks took
longer than a sixtieth of a second.

```
tests/perf/run.sh 9000                      # this folder's mod; 9000 ticks takes in the half-minute rechecks
MOD=/path/to/an/older/checkout tests/perf/run.sh 9000   # the same game on another copy of the mod
```

Nothing is checked and nothing fails: the figures are for comparing one build with another on
the same machine. Run it alone; another Factorio running beside it makes every tick look slower.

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
