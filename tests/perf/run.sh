#!/usr/bin/env bash
# Speed benchmark for the GoldRush mod: a busy game, timed tick by tick.
# Usage: tests/perf/run.sh [ticks]   (default 1800)
# MOD=<folder> times another copy of the mod (an older checkout, say) on the same game.
# Fails (exit 1) when the game goes over budget: WORST (ms, the slowest tick's script time),
# P99 (ms, the 99th percentile of script time) and LATE (ticks over a sixtieth of a second)
# override tests/tools/perf_stats.py's defaults.
# Uses an isolated write directory so the real ~/.factorio is never touched.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$HERE/../.." && pwd)"
MOD="${MOD:-$ROOT}"
FACTORIO="${FACTORIO:-$HOME/.local/share/Steam/steamapps/common/Factorio}"
WORK="${WORK:-${TMPDIR:-/tmp}/goldrush-perf}"
TICKS="${1:-1800}"
rm -rf "$WORK"
mkdir -p "$WORK/config" "$WORK/mods" "$WORK/saves"
cat > "$WORK/config/config.ini" <<CFG
[path]
read-data=$FACTORIO/data
write-data=$WORK
[other]
check-updates=false
enable-crash-log-uploading=false
CFG
cat > "$WORK/mods/mod-list.json" <<JSON
{"mods":[{"name":"base","enabled":true},{"name":"space-age","enabled":false},{"name":"quality","enabled":false},{"name":"elevated-rails","enabled":false},{"name":"recycler","enabled":false},{"name":"GoldRush","enabled":true},{"name":"gr-perf","enabled":true}]}
JSON
ln -sfn "$MOD" "$WORK/mods/GoldRush"
ln -sfn "$HERE/mods/gr-perf" "$WORK/mods/gr-perf"
"$FACTORIO/bin/x64/factorio" -c "$WORK/config/config.ini" --mod-directory "$WORK/mods" --create "$WORK/saves/p.zip" --disable-audio > "$WORK/create.out" 2>&1 || { grep -iE "error|failed" "$WORK/create.out" | head -20; exit 1; }
"$FACTORIO/bin/x64/factorio" -c "$WORK/config/config.ini" --mod-directory "$WORK/mods" --benchmark "$WORK/saves/p.zip" --benchmark-ticks "$TICKS" --benchmark-verbose all --disable-audio > "$WORK/bench.out" 2>&1 || true
grep -E "rror|GRP" "$WORK/bench.out" "$WORK/factorio-current.log" | sed 's/^[^:]*:[ 0-9.]*//' | sort -u || true
# A game that was never built, or a script error, would time an empty map: that is a failure.
if ! grep -q "GRP built" "$WORK/factorio-current.log"; then echo "perf: the busy game was not built"; exit 1; fi
if grep -qE "Error.*(GoldRush|gr-perf)" "$WORK/factorio-current.log" "$WORK/bench.out"; then echo "perf: a script error stopped the game"; exit 1; fi
BUDGET=()
if [ -n "${WORST:-}" ]; then BUDGET+=(--worst "$WORST"); fi
if [ -n "${P99:-}" ]; then BUDGET+=(--p99 "$P99"); fi
if [ -n "${LATE:-}" ]; then BUDGET+=(--late "$LATE"); fi
# The game is built at tick 10 and the trains take a moment to settle: count from tick 600.
python3 "$ROOT/tests/tools/perf_stats.py" "$WORK/bench.out" 600 ${BUDGET[@]+"${BUDGET[@]}"}
