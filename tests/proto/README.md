# Feasibility prototypes

`run.sh [ticks]` creates an isolated Factorio write directory (default `$TMPDIR/goldrush-proto`,
override with `WORK=`), links the `gr-proto` mod into it with only the base mod enabled, creates a
save and runs it with `--benchmark`. Results land in `results.log` in the work directory.

Experiments in `mods/gr-proto/control.lua`:

- **S1–S3** — a train crossing a stretch of another force's rails, with the forces as enemies,
  cease-fire and friends. Meters distance per rail owner (the toll mechanism).
- **S4** — a schedule that targets another force's train stop.
- **S5** — one force laying a rail and a signal across another force's line.
- **S6** — water gauge: take an engine's fuel away, watch it coast, give it back.
- **S7** — the same with a scripted brake.

Findings are recorded in `DESIGN.md`, section 12.
