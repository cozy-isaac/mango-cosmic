#!/usr/bin/env bash
# Dragging with the mouse between two displays, onto an empty one, and with move
# mode switched off (headless).
set -euo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
mm=$here/test/mm
conf=$(mktemp "${TMPDIR:-/tmp}/mmdrag2.XXXXXX.conf")
trap '"$here/test/headless.sh" stop; rm -f "$conf"' EXIT
fails=0
check() { if [ "$2" = "$3" ]; then echo "ok    $1: $2"; else echo "FAIL  $1: got '$2' want '$3'"; fails=$((fails+1)); fi; }
run=$(sed -n 's/^run=//p' "$here/test/headless.sh"); run=$(eval echo "$run")
cl() { "$mm" get all-clients | jq -c ".clients[]|select(.id==$1)"; }
box() { cl "$1" | jq -c '{x,y,width,height}'; }
drops() { "$mm" get all-monitors | jq -c '[.monitors[]|select(.move_mode_drop)|.move_mode_drop]|first'; }
mouse() { echo "$*" >&"${MOUSE[1]}"; read -r _ <&"${MOUSE[0]}"; }
at() { local p; p=$(cl "$1" | jq -r "\"\(.x + (.width*$2/100|floor)) \(.y + (.height*$3/100|floor))\""); mouse move $p; }
begin() { # move mode on or off
	sed "s/layout_name:cosmic_scroller/layout_name:cosmic_dwindle/" "$here/test/headless.conf" >"$conf"
	printf 'mousebind=NONE,btn_left,moveresize,curmove\ncosmic_move_mode_enable=%s\n' "$1" >>"$conf"
	OUTPUTS=2 "$here/test/headless.sh" start "$conf" >/dev/null
	sock=$(ls "$run"/wayland-* | grep -v lock | head -1)
	coproc MOUSE { python3 "$here/test/clients/mouse.py" "$sock" 2560 720; }
	mouse move 300 300
	for _ in 1 2; do "$mm" dispatch spawn,xterm >/dev/null; sleep 0.9; done
}
check_all() {
	x0=$(cl 1 | jq '.x/1280|floor'); other=$(( (1 - x0) * 1280 ))
	at 2 50 50; mouse down; mouse move $((other + 640)) 360; sleep 0.3
	want=$(drops)
	mouse up; sleep 0.5
	check "dropped on the empty display, tiled ($1)" "$(cl 2 | jq -c "[.is_floating,.x,.width]")" "[false,$((other + 8)),1264]"
	[ "$1" = off ] || check "as previewed" "$(box 2)" "$(jq -c '{x,y,width,height}' <<<"$want")"
	at 2 50 50; mouse down; at 1 25 50; sleep 0.3; want=$(drops); mouse up; sleep 0.5
	check "back beside 1, on its left ($1)" "$(cl 2 | jq -c "[.is_floating,.x,.width]")" "[false,$((x0 * 1280 + 8)),628]"
	[ "$1" = off ] || check "as previewed" "$(box 2)" "$(jq -c '{x,y,width,height}' <<<"$want")"
	at 2 50 50; mouse down; at 1 50 50; sleep 0.2; mouse up; sleep 0.5
	check "the middle makes tabs ($1)" "$(cl 1 | jq .is_group) $(cl 2 | jq .is_group)" "true true"
	check "view gone ($1)" "$("$mm" get all-monitors | jq '[.monitors[]|select(.move_mode)]|length')" 0
}
begin 1; check_all on
exec {MOUSE[1]}>&-; wait "$MOUSE_PID" 2>/dev/null || true; "$here/test/headless.sh" stop
begin 0; check_all off
[ $fails = 0 ] && echo "ALL LIVE CHECKS PASSED" || { echo "$fails FAILED"; exit 1; }
