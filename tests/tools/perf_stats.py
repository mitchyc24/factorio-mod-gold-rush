#!/usr/bin/env python3
"""Read the output of `factorio --benchmark ... --benchmark-verbose all`, say how long a tick
took (the whole update, and the part spent in mod scripts), and check it against a budget.

Usage: perf_stats.py <benchmark output> [first tick to count] [--worst MS] [--p99 MS] [--late N]

The game has 16.7 ms for a tick, and one long tick is a dropped frame however short the ticks
around it are, so the budgets are on the slow end, not on the mean:

  --worst MS   the slowest tick's script time (default 5 ms, under a third of a tick)
  --p99 MS     the script time that 99 ticks in 100 stay under (default 1 ms)
  --late N     how many ticks may take longer than a sixtieth of a second in all (default 0)

Exits with 1, saying which budget was broken, if any was; 2 if no ticks were found."""
import argparse
import sys

TICK_NS = 1e9 / 60


def read(path, first):
    header, rows = None, []
    for line in open(path, errors="replace"):
        line = line.strip().rstrip(",")
        if line.startswith("tick,"):
            header = line.split(",")
        elif header and line.startswith("t") and "," in line:
            parts = line.split(",")
            try:
                row = dict(zip(header[1:], (int(p) for p in parts[1:len(header)])))
                row["tick"] = int(parts[0][1:])
            except ValueError:
                continue
            rows.append(row)
    return [r for r in rows if r["tick"] >= first]


def percentile(sorted_ms, p):
    return sorted_ms[min(len(sorted_ms) - 1, int(len(sorted_ms) * p))]


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    ap.add_argument("path")
    ap.add_argument("first", nargs="?", type=int, default=0)
    ap.add_argument("--worst", type=float, default=5.0, help="budget for the slowest tick's script time, ms")
    ap.add_argument("--p99", type=float, default=1.0, help="budget for the 99th percentile of script time, ms")
    ap.add_argument("--late", type=int, default=0, help="ticks allowed over a sixtieth of a second, whole update")
    args = ap.parse_args(argv)

    rows = read(args.path, args.first)
    if not rows:
        print("perf: no timed ticks found in", args.path)
        return 2
    print(f"perf: {len(rows)} ticks from tick {rows[0]['tick']}")
    stats = {}
    for key in ("wholeUpdate", "scriptUpdate"):
        ms = sorted(r[key] / 1e6 for r in rows)
        n = len(ms)
        stats[key] = {"mean": sum(ms) / n, "median": ms[n // 2], "p99": percentile(ms, 0.99), "worst": ms[-1]}
        s = stats[key]
        print(f"  {key:13s} mean {s['mean']:7.3f} ms   median {s['median']:7.3f}   99th {s['p99']:7.3f}   worst {s['worst']:7.3f}")
    slowest = sorted(rows, key=lambda r: -r["scriptUpdate"])[:6]
    print("  slowest script ticks:", ", ".join(f"{r['tick']} ({r['scriptUpdate'] / 1e6:.2f} ms)" for r in slowest))
    late = [r["tick"] for r in rows if r["wholeUpdate"] > TICK_NS]
    print(f"  ticks that took longer than a sixtieth of a second: {len(late)}"
          + (f" (the first at {', '.join(str(t) for t in late[:6])})" if late else ""))

    broken = []
    script = stats["scriptUpdate"]
    if script["worst"] > args.worst:
        broken.append(f"the slowest tick spent {script['worst']:.2f} ms in scripts (budget {args.worst:g} ms)")
    if script["p99"] > args.p99:
        broken.append(f"99 ticks in 100 spent up to {script['p99']:.3f} ms in scripts (budget {args.p99:g} ms)")
    if len(late) > args.late:
        broken.append(f"{len(late)} ticks took longer than a sixtieth of a second (budget {args.late})")
    if broken:
        for b in broken:
            print("perf: OVER BUDGET:", b)
        return 1
    print(f"perf: within budget (slowest script tick {args.worst:g} ms, 99th percentile {args.p99:g} ms, {args.late} late ticks)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
