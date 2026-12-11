#!/usr/bin/env bash
# Headless run of the GoldRush feasibility experiments (base game only, no Space Age).
# Usage: tests/proto/run.sh [ticks]   (default 6000)
# Uses an isolated write directory so the real ~/.factorio is never touched.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
FACTORIO="${FACTORIO:-$HOME/.local/share/Steam/steamapps/common/Factorio}"
WORK="${WORK:-${TMPDIR:-/tmp}/goldrush-proto}"
TICKS="${1:-6000}"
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
cat > "$WORK/mods/mod-list.json" <<'JSON'
{"mods":[{"name":"base","enabled":true},{"name":"space-age","enabled":false},{"name":"quality","enabled":false},{"name":"elevated-rails","enabled":false},{"name":"gr-proto","enabled":true}]}
JSON
ln -sfn "$HERE/mods/gr-proto" "$WORK/mods/gr-proto"
"$FACTORIO/bin/x64/factorio" -c "$WORK/config/config.ini" --mod-directory "$WORK/mods" --create "$WORK/saves/t.zip" --disable-audio > "$WORK/create.out" 2>&1
"$FACTORIO/bin/x64/factorio" -c "$WORK/config/config.ini" --mod-directory "$WORK/mods" --benchmark "$WORK/saves/t.zip" --benchmark-ticks "$TICKS" --disable-audio > "$WORK/bench.out" 2>&1 || true
grep -E "rror|Performed" "$WORK/bench.out" || true
grep "GRP" "$WORK/factorio-current.log" | sed 's/.*GRP //' > "$WORK/results.log"
echo "results: $WORK/results.log ($(wc -l < "$WORK/results.log") lines)"
