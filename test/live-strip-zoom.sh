#!/usr/bin/env bash
# The zoomed-out strip of cosmic_scroller in move mode: only as far as needed, one
# setting for the keyboard and one for the mouse, and the pointer hits what it sees
# (headless, two displays).
set -euo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
mm=$here/test/mm
conf=$(mktemp "${TMPDIR:-/tmp}/mmzoom.XXXXXX.conf"); tmp=$(mktemp -d)
trap '"$here/test/headless.sh" stop; rm -rf "$conf" "$tmp"' EXIT
fails=0
check() { if [ "$2" = "$3" ]; then echo "ok    $1: $2"; else echo "FAIL  $1: got '$2' want '$3'"; fails=$((fails+1)); fi; }
run=$(sed -n 's/^run=//p' "$here/test/headless.sh"); run=$(eval echo "$run")
mouse() { echo "$*" >&"${MOUSE[1]}"; read -r _ <&"${MOUSE[0]}"; }
all() { "$mm" get all-clients | jq -c "$1"; }
cl() { all ".clients[]|select(.id==$1)"; }
mon() { "$mm" get all-monitors | jq -c ".monitors[]|select(.x==$X0)"; }
f() { mon | jq -r ".$1"; }
zoom() { f 'move_mode_zoom*1000|round'; }
step() { "$mm" dispatch "$@" >/dev/null; sleep 0.4; }
shape() { all '.' | jq -r '[.clients[]|select(.is_visible and (.is_floating|not))]|group_by(.x)|sort_by(.[0].x)|map(sort_by(.y)|map(.id|tostring)|join("/"))|join(" | ")'; }
# at ID FX FY: a point of a window as the zoomed view shows it, in percent
at() { local p; p=$(cl "$1" | jq -r "(.move_mode_screen // .)|\"\(.x + (.width*$2/100|floor)) \(.y + (.height*$3/100|floor))\""); mouse move $p; }
onscreen() { all "[.clients[]|select(.is_floating|not)|.move_mode_screen|select(.x>=$X0 and .x+.width<=$X0+1280)]|length"; }
where() { all '[.clients[]|[.id,.x,.y,.width,.height]]|sort'; }
shows() {
	local d; d=$(mon | jq -c '.move_mode_drop|{x,y,width,height}')
	all "[.clients[]|(if .id==$1 then $d else .move_mode_slot end) as \$s|[.id,\$s.x,\$s.y,\$s.width,\$s.height]]|sort"
}
land() { # NAME WINDOW ZONE SHAPE
	sleep 0.4; check "$1" "$(mon | jq -r '.move_mode_drop|"\(.target) \(.side) \(.group)"')" "$3"
	local want; want=$(shows "$2"); mouse up; sleep 0.5
	check "columns" "$(shape)" "$4"
	check "all windows are where the preview had them" "$(where)" "$want"
	check "view gone" "$(f move_mode)" false
}
shot() { env -i PATH="$PATH" XDG_RUNTIME_DIR="$run" WAYLAND_DISPLAY="$(basename "$sock")" grim -o "$1" -t ppm "$tmp/$2.ppm"; }
begin() { # KEYBOARD MOUSE
	cp "$here/test/headless.conf" "$conf"
	printf 'mousebind=NONE,btn_left,moveresize,curmove\ncosmic_move_mode_delay=0\ncosmic_move_mode_strip_zoom_keyboard=%s\ncosmic_move_mode_strip_zoom_mouse=%s\n' "$1" "$2" >>"$conf"
	OUTPUTS=2 "$here/test/headless.sh" start "$conf" >/dev/null
	sock=$(ls "$run"/wayland-* | grep -v lock | head -1)
	coproc MOUSE { python3 "$here/test/clients/mouse.py" "$sock" 2560 720; }
	mouse move 300 300
	for _ in 1 2; do step spawn,xterm; sleep 0.7; done
	mname=$(cl 1 | jq -r .monitor)
	X0=$("$mm" get all-monitors | jq ".monitors[]|select(.name==\"$mname\")|.x")
	other=$("$mm" get all-monitors | jq -r ".monitors[]|select(.name!=\"$mname\")|.name")
}

begin 0.5 0.5
step cosmic_move_mode,on
check "two columns fit: no zoom" "$(zoom)" 1000
step cosmic_move_mode,off
step spawn,xterm; sleep 0.7
step cosmic_move_mode,on
check "three do not: zoomed until they do" "$(mon | jq '.move_mode_zoom<1 and .move_mode_zoom>0.6') $(onscreen)" "true 3"
step cosmic_move,left
check "still all in view after a move" "$(shape) $(onscreen)" "1 | 3 | 2 3"
step cosmic_move,right; step cosmic_move_mode,off
for _ in 4 5; do step spawn,xterm; sleep 0.7; done
check "five columns" "$(shape)" "1 | 2 | 3 | 4 | 5"
command -v grim >/dev/null && shot "$other" before
step cosmic_move_mode,on
check "never smaller than the limit" "$(zoom)" 500
seen=""
for _ in 1 2 3 4; do
	step cosmic_move,left
	seen+=$(all ".clients[]|select(.is_focused)|.move_mode_screen|.x>=$X0 and .x+.width<=$X0+1280"),
done
check "the moving window stays in view" "$seen" "true,true,true,true,"
if command -v grim >/dev/null; then
	shot "$other" during
	check "nothing on the other display" "$(cmp -s "$tmp/before.ppm" "$tmp/during.ppm" && echo same || echo differs)" same
fi
step cosmic_move_mode,off
check "gone" "$(f move_mode) $(shape)" "false 5 | 1 | 2 | 3 | 4"

# ---- mouse; 5 is the first column and has the focus
at 5 50 50; mouse down; mouse move $((X0 + 600)) 300; sleep 0.3
check "zoomed while dragging" "$(zoom)" 500
at 2 15 50
land "the side of a lone column" 5 "2 left false" "1 | 5 | 2 | 3 | 4"
step focusdir,left
at 1 50 50; mouse down; mouse move $((X0 + 640)) 300; sleep 0.3
at 2 50 15
land "the top of a window" 1 "2 up false" "5 | 1/2 | 3 | 4"
# the far end is out of sight: rest at the side
for _ in 1 2 3; do step focusdir,left; done
at 5 50 50; mouse down; mouse move $((X0 + 700)) 300; mouse move $((X0 + 1272)) 300; sleep 2.5
check "resting at the side slides to the end" "$(cl 4 | jq ".move_mode_screen|.x>=$X0 and .x+.width<=$X0+1280")" true
land "behind the last column" 5 "null right true" "1/2 | 3 | 4 | 5"
# the border between two columns, as thick on screen as ever
at 5 50 50; mouse down; mouse move $((X0 + 500)) 300; sleep 0.3
p=$(cl 3 | jq '.move_mode_screen|.x+.width+12'); mouse move "$p" 300
land "between two columns" 5 "null between true" "1/2 | 3 | 5 | 4"
at 5 50 50; mouse down; mouse move $((X0 + 500)) 300; sleep 0.3; at 3 50 50; sleep 0.3
check "the middle is the tab zone" "$(mon | jq -r '.move_mode_drop|"\(.target) \(.side)"')" "3 tab"
mouse up; sleep 0.5
check "tabs" "$(all '[.clients[]|select(.is_group)|.id]|sort')" "[3,5]"

exec {MOUSE[1]}>&-; wait "$MOUSE_PID" 2>/dev/null || true; "$here/test/headless.sh" stop
begin 1 0.6 # only the mouse
for _ in 3 4 5; do step spawn,xterm; sleep 0.7; done
step cosmic_move_mode,on; check "keyboard zoom off" "$(zoom)" 1000; step cosmic_move_mode,off
at 5 50 50; mouse down; mouse move $((X0 + 600)) 300; sleep 0.3
check "mouse zoom has its own limit" "$(zoom)" 600
mouse up; sleep 0.4
[ $fails = 0 ] && echo "ALL LIVE CHECKS PASSED" || { echo "$fails FAILED"; exit 1; }
