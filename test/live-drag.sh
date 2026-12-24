#!/usr/bin/env bash
# Dragging tiled windows with a (virtual) mouse in cosmic_dwindle: move mode shows,
# the preview is where the window lands, the middle makes tabs (headless).
set -euo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
mm=$here/test/mm
conf=$(mktemp "${TMPDIR:-/tmp}/mmdrag.XXXXXX.conf")
sed "s/layout_name:cosmic_scroller/layout_name:cosmic_dwindle/" "$here/test/headless.conf" >"$conf"
echo "mousebind=NONE,btn_left,moveresize,curmove" >>"$conf"
trap '"$here/test/headless.sh" stop; rm -f "$conf"' EXIT
fails=0
check() { if [ "$2" = "$3" ]; then echo "ok    $1: $2"; else echo "FAIL  $1: got '$2' want '$3'"; fails=$((fails+1)); fi; }
"$here/test/headless.sh" start "$conf" >/dev/null
run=$(sed -n 's/^run=//p' "$here/test/headless.sh"); run=$(eval echo "$run")
sock=$(ls "$run"/wayland-* | grep -v lock | head -1)
mon() { "$mm" get all-monitors | jq -c '.monitors[]|select(.active)'; }
f() { mon | jq -r ".$1"; }
cl() { "$mm" get all-clients | jq -c ".clients[]|select(.id==$1)"; }
W=$(f width); H=$(f height)
coproc MOUSE { python3 "$here/test/clients/mouse.py" "$sock" "$W" "$H"; }
mouse() { echo "$*" >&"${MOUSE[1]}"; read -r _ <&"${MOUSE[0]}"; }
# at ID FX FY: go to a point of a window, in percent of its size
at() { local p; p=$(cl "$1" | jq -r "\"\(.x + (.width*$2/100|floor)) \(.y + (.height*$3/100|floor))\""); mouse move $p; }
grab() { at "$1" 50 50; mouse down; sleep 0.1; }
box() { cl "$1" | jq -c '{x,y,width,height}'; }
drop() { mon | jq -c '.move_mode_drop|{x,y,width,height}'; }
side() { mon | jq -r '.move_mode_drop|"\(.target) \(.side) \(.label)"'; }
# after every drop: no window, shown or hidden in a tab, keeps the drop highlight
letgo() {
	mouse up; sleep 0.5
	local left; left=$("$mm" get all-clients | jq -c '[.clients[]|select(.drop_area)|.id]')
	[ "$left" = "[]" ] || check "no drop highlight left (line ${BASH_LINENO[0]})" "$left" "[]"
}
for _ in 1 2 3; do "$mm" dispatch spawn,xterm >/dev/null; sleep 0.9; done

grab 3
check "pressing alone shows nothing" "$(f move_mode)" false
at 1 75 50; sleep 0.3
check "dragging shows move mode" "$(f move_mode) $(f move_mode_tiles)" "true 2"
check "no group outlines, no accent on others" "$(mon | jq '.move_mode_outlines|length') $(f move_mode_accents)" "0 0"
for e in "25 50 left" "75 50 right" "50 20 up" "50 80 down"; do
	set -- $e; at 1 "$1" "$2"; sleep 0.15
	check "near the edge" "$(side)" "1 $3 false"
done
at 1 50 50; sleep 0.15
check "the middle is the tab zone, with its label" "$(side)" "1 tab true"
at 1 75 50; sleep 0.15
want=$(drop)
letgo
check "it landed where the preview was" "$(box 3)" "$want"
check "tiled again, view gone" "$(cl 3 | jq .is_floating) $(f move_mode)" "false false"
check "1 kept its left half" "$(cl 1 | jq -c "[.x,.width]")" "[8,310]"

for e in "25 50" "50 20" "50 80"; do
	set -- $e
	grab 2; at 3 "$1" "$2"; sleep 0.15; want=$(drop); letgo
	check "landed on the preview ($e)" "$(box 2)" "$want"
done

# ---- whole groups: beside them, and between their windows
all() { "$mm" get all-clients | jq -c '[.clients[]|[.id,.x,.y,.width,.height]]|sort'; }
# what the preview shows: the tiles of the others and the slot for window $1
shows() {
	local d; d=$(drop)
	"$mm" get all-clients | jq -c --argjson d "$d" "[.clients[]|(if .id==$1 then \$d else .move_mode_slot end) as \$s|[.id,\$s.x,\$s.y,\$s.width,\$s.height]]|sort"
}
# zone NAME WINDOW X Y WANT: drag there in screen coordinates
zone() {
	grab "$2"
	local x=$3 # gap: between the two windows that are left
	[ "$x" != gap ] || x=$("$mm" get all-clients | jq "[.clients[]|select(.is_floating|not)|.x]|max-4")
	mouse move "$x" "$4"; sleep 0.4
	check "$1" "$(mon | jq -r '.move_mode_drop|"\(.side) \(.group)"')" "$5 true"
	want=$(shows "$2"); letgo
	check "all windows are where the preview had them" "$(all)" "$want"
}
zone "left edge of the display" 2 2 400 left
check "full height, an equal share" "$(box 2 | jq -c '[.x,.height,.width]')" "[8,704,$(cl 2 | jq .width)]"
zone "top edge" 2 640 2 up
check "above everything" "$(box 2)" '{"x":8,"y":8,"width":1264,"height":348}'
zone "bottom edge" 2 640 718 down
zone "right edge" 2 1278 300 right
zone "between the two others" 2 gap 300 between
check "in the middle, all equal" "$("$mm" get all-clients | jq -c '[.clients[]|.width]|(max-min)<4')" true
grab 2; mouse move 160 360; sleep 0.3; mouse move 2 300
check "just passing over a group's zone changes nothing" "$(mon | jq -r .move_mode_drop.group)" false
sleep 0.4
check "resting there does, without moving" "$(mon | jq -r .move_mode_drop.group)" true
mouse move 60 300; sleep 0.3
check "it holds on a little further in" "$(mon | jq -r .move_mode_drop.group)" true
letgo

# ---- into tabs, then as a whole
grab 3; at 1 50 50; sleep 0.15; letgo
check "dropped in the middle: a tab group" "$(cl 3 | jq .is_group) $(cl 1 | jq .is_group)" "true true"
check "the dropped one is shown" "$(cl 3 | jq .is_focused)" true
check "view gone" "$(f move_mode)" false
grab 2; at 3 50 50; sleep 0.15
check "over a tab group" "$(side)" "3 tab true"
letgo
check "three tabs" "$("$mm" get all-clients | jq '[.clients[]|select(.is_group)]|length')" 3
"$mm" dispatch spawn,xterm >/dev/null; sleep 0.9 # joins the group
"$mm" dispatch cosmic_toggle_stack >/dev/null; sleep 0.4
check "four tiles again" "$("$mm" get all-clients | jq '[.clients[]|select(.is_group)]|length')" 0

# ---- a tab group onto a window's edge, then into its tabs
grab 4; at 3 50 50; letgo
shown() { "$mm" get all-clients | jq '.clients[]|select(.is_group and .is_group_focus)|.id'; }
grab "$(shown)"; at 1 75 50; sleep 0.15; want=$(drop | jq '.width'); letgo
check "a dragged tab group stays one" "$(cl 3 | jq .is_group) $(cl 4 | jq .is_group) $(cl "$(shown)" | jq .width)" "true true $want"
grab "$(shown)"; at 1 50 50; sleep 0.15; letgo
check "all of it joins" "$("$mm" get all-clients | jq '[.clients[]|select(.is_group)]|length')" 3
check "nothing left floating" "$("$mm" get all-clients | jq '[.clients[]|select(.is_floating)]|length')" 0

# ---- a window that quits while it is dragged, or under the pointer
"$mm" dispatch cosmic_toggle_stack >/dev/null; sleep 0.4
grab 2; at 3 50 50; sleep 0.15
"$mm" dispatch killclient,force client,3 >/dev/null 2>&1 || true
"$mm" dispatch killclient client,3 >/dev/null 2>&1 || true
sleep 0.5; at 1 20 50; letgo
check "alive, view gone" "$(f move_mode)" false
[ $fails = 0 ] && echo "ALL LIVE CHECKS PASSED" || { echo "$fails FAILED"; exit 1; }
