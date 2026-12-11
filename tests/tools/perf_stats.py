#!/usr/bin/env python3
"""Read the output of `factorio --benchmark ... --benchmark-verbose all` and say how long a tick
took: the whole update, and the part spent in mod scripts.

Usage: perf_stats.py <benchmark output> [first tick to count]"""
import sys


def main():
    path = sys.argv[1]
    first = int(sys.argv[2]) if len(sys.argv) > 2 else 0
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
    rows = [r for r in rows if r["tick"] >= first]
    if not rows:
        print("perf: no timed ticks found in", path)
        return 1
    print(f"perf: {len(rows)} ticks from tick {rows[0]['tick']}")
    for key in ("wholeUpdate", "scriptUpdate"):
        ms = sorted(r[key] / 1e6 for r in rows)
        n = len(ms)
        print(f"  {key:13s} mean {sum(ms) / n:7.3f} ms   median {ms[n // 2]:7.3f}   99th {ms[int(n * 0.99)]:7.3f}   worst {ms[-1]:7.3f}")
    worst = sorted(rows, key=lambda r: -r["scriptUpdate"])[:6]
    print("  slowest script ticks:", ", ".join(f"{r['tick']} ({r['scriptUpdate'] / 1e6:.2f} ms)" for r in worst))
    late = sum(1 for r in rows if r["wholeUpdate"] > 1e9 / 60)
    print(f"  ticks that took longer than a sixtieth of a second: {late}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
