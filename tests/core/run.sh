#!/usr/bin/env bash
# Headless test of the GoldRush mod (base game only).
# Usage: tests/core/run.sh [ticks]   (default 9000)
# DLC=1 also enables Space Age, Quality, Elevated Rails and the recycler, which is how the mod
# is loaded when it is simply switched on in a game that owns them.
# Uses an isolated write directory so the real ~/.factorio is never touched.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$HERE/../.." && pwd)"
FACTORIO="${FACTORIO:-$HOME/.local/share/Steam/steamapps/common/Factorio}"
WORK="${WORK:-${TMPDIR:-/tmp}/goldrush-core}"
TICKS="${1:-9000}"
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
DLC_ON=false
[ "${DLC:-0}" = "1" ] && DLC_ON=true
cat > "$WORK/mods/mod-list.json" <<JSON
{"mods":[{"name":"base","enabled":true},{"name":"space-age","enabled":$DLC_ON},{"name":"quality","enabled":$DLC_ON},{"name":"elevated-rails","enabled":$DLC_ON},{"name":"recycler","enabled":$DLC_ON},{"name":"GoldRush","enabled":true},{"name":"gr-test","enabled":true}]}
JSON
# MODZIP=dist/GoldRush_x.y.z.zip tests the packaged mod (tools/package.py) instead of this folder.
if [ -n "${MODZIP:-}" ]; then cp "$MODZIP" "$WORK/mods/"; else ln -sfn "$ROOT" "$WORK/mods/GoldRush"; fi
ln -sfn "$HERE/mods/gr-test" "$WORK/mods/gr-test"
"$FACTORIO/bin/x64/factorio" -c "$WORK/config/config.ini" --mod-directory "$WORK/mods" --create "$WORK/saves/t.zip" --disable-audio > "$WORK/create.out" 2>&1 || { grep -iE "error|failed" "$WORK/create.out" | head -20; exit 1; }
"$FACTORIO/bin/x64/factorio" -c "$WORK/config/config.ini" --mod-directory "$WORK/mods" --benchmark "$WORK/saves/t.zip" --benchmark-ticks "$TICKS" --disable-audio > "$WORK/bench.out" 2>&1 || true
grep -E "rror|Performed" "$WORK/bench.out" || true
grep "GRT" "$WORK/factorio-current.log" | sed 's/.*GRT //' > "$WORK/results.log"
python3 "$ROOT/tests/tools/check_locale.py" "$WORK/results.log"
python3 "$ROOT/tests/tools/check_sprites.py" "$WORK/results.log"
# The documentation in docs/ and the figures quoted in DESIGN.md, the pitch and the portal text.
python3 "$ROOT/tools/make_docs.py" --check "$WORK/results.log" || true
echo "results: $WORK/results.log ($(wc -l < "$WORK/results.log") lines, $(grep -c '^FAIL' "$WORK/results.log" || true) failures)"
