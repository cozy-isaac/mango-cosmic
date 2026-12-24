#!/usr/bin/env bash
# Move mode: floating windows fade, a fullscreen window becomes a tile, and every
# setting is accepted (headless).
set -euo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
mm=$here/test/mm
conf=$(mktemp "${TMPDIR:-/tmp}/mmextra.XXXXXX.conf")
sed "s/layout_name:cosmic_scroller/layout_name:cosmic_dwindle/" "$here/test/headless.conf" >"$conf"
# the documented settings, uncommented, with one changed value
grep -E '^#cosmic_move_mode_' "$here/packaging/mangowm-cosmic/cosmic.conf" | sed 's/^#//' >>"$conf"
echo "cosmic_move_mode_float_opacity=0.4" >>"$conf"
trap '"$here/test/headless.sh" stop; rm -f "$conf"' EXIT
fails=0
check() { if [ "$2" = "$3" ]; then echo "ok    $1: $2"; else echo "FAIL  $1: got '$2' want '$3'"; fails=$((fails+1)); fi; }
bin=${MANGO_BIN:-$here/build-layout/mango}
check "the documented settings are valid" "$("$bin" -p -c "$conf" >/dev/null 2>&1 && echo yes || echo no)" yes
bad=$conf.bad; { cat "$conf"; echo "cosmic_move_mode_mods=nonsense"; } >"$bad"
check "wrong keys are reported" "$("$bin" -p -c "$bad" 2>&1 | grep -c 'Invalid cosmic_move_mode_mods')" 1
rm -f "$bad"
"$here/test/headless.sh" start "$conf" >/dev/null
step() { "$mm" dispatch "$@" >/dev/null; sleep 0.5; }
mon() { "$mm" get all-monitors | jq -r ".monitors[]|select(.active)|.$1"; }
cl() { "$mm" get all-clients | jq -r ".clients[]|select(.id==$1)|.$2"; }
for _ in 1 2 3; do step spawn,xterm; sleep 1; done
step togglefloating
check "3 floats" "$(cl 3 is_floating)" true
step cosmic_move_mode,on
check "a focused floating window stays as it is" "$(cl 3 move_mode_fade)" 0
step cosmic_move_mode,off
step focusid client,2
check "2 is focused" "$(cl 2 is_focused)" true
step cosmic_move_mode,on
check "tiles for the tiled windows only" "$(mon move_mode_tiles)" 2
check "the floating window fades" "$(cl 3 move_mode_fade | cut -c1-4)" 0.60
check "the tiled ones do not" "$(cl 1 move_mode_fade) $(cl 2 move_mode_fade)" "0 0"
step cosmic_move,up
check "still faded after a move" "$(cl 3 move_mode_fade | cut -c1-4)" 0.60
step cosmic_move_mode,off
check "back to normal afterwards" "$(cl 3 move_mode_fade)" 0
step focusid client,3; step killclient; sleep 0.5

# ---- 1 is fullscreen, 2 is focused and moves: 1 gets a tile in its slot
step focusid client,1; step togglefullscreen
check "1 is fullscreen" "$(cl 1 is_fullscreen)" true
step focusid client,2
step cosmic_move_mode,hold; step cosmic_move,left; 
check "the fullscreen window became a tile" "$(mon move_mode) $(mon move_mode_tiles) $(cl 1 is_fullscreen)" "true 2 false"
step cosmic_move_mode,release
[ $fails = 0 ] && echo "ALL LIVE CHECKS PASSED" || { echo "$fails FAILED"; exit 1; }
