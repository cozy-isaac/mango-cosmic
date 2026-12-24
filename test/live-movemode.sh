#!/usr/bin/env bash
# Move mode: starts with the first move of a hold, tiles per window, follows moves,
# off in a tab group and back out of it, tab bars, group selection (headless).
# cosmic_move_mode,hold / release stand in for Super+Shift (there is no keyboard).
set -euo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
mm=$here/test/mm
conf=$(mktemp "${TMPDIR:-/tmp}/mmode.XXXXXX.conf")
sed "s/layout_name:cosmic_scroller/layout_name:cosmic_dwindle/" "$here/test/headless.conf" >"$conf"
echo "cosmic_move_mode_delay=300" >>"$conf"
trap '"$here/test/headless.sh" stop; rm -f "$conf"' EXIT
"$here/test/headless.sh" start "$conf" >/dev/null
step() { "$mm" dispatch "$@" >/dev/null; sleep 0.5; }
fails=0
mon() { "$mm" get all-monitors | jq -r '.monitors[]|select(.active)'; }
check() { if [ "$2" = "$3" ]; then echo "ok    $1: $2"; else echo "FAIL  $1: got '$2' want '$3'"; fails=$((fails+1)); fi; }
for _ in 1 2 3; do step spawn,xterm; sleep 1; done
check "off by default" "$(mon | jq -r '.move_mode')" false
step cosmic_move_mode,on
check "on" "$(mon | jq -r '.move_mode')" true
check "one tile per window" "$(mon | jq -r '.move_mode_tiles')" 3
# outlines: windows open as R(1,C(2,3)) and 3 is focused. Moving right would
# turn the column C(2,3) into a row, so the whole column is outlined; up swaps,
# left/down make a group of everyone.
check "one outline" "$(mon | jq -r '.move_mode_outlines|length')" 1
want=$("$mm" get all-clients | jq -c '[.clients[]|select(.id==2 or .id==3)] | {x:(map(.x)|min), y:(map(.y)|min), width:((map(.x+.width)|max)-(map(.x)|min)), height:((map(.y+.height)|max)-(map(.y)|min))}')
check "outline = the whole column" "$(mon | jq -c '.move_mode_outlines[0]')" "$want"
step cosmic_move,right
check "still on after a move" "$(mon | jq -r '.move_mode')" true
check "tiles rebuilt" "$(mon | jq -r '.move_mode_tiles')" 3
step cosmic_move_mode,off
check "off again" "$(mon | jq -r '.move_mode')" false
check "no tiles left" "$(mon | jq -r '.move_mode_tiles')" 0
# closing a window while the mode is up drops its tile and nothing dangles
step cosmic_move_mode,on
step killclient
sleep 1
check "a closed window loses its tile" "$(mon | jq -r '.move_mode_tiles')" 2
step cosmic_move,left
step cosmic_move_mode,toggle
check "toggle turns it off" "$(mon | jq -r '.move_mode')" false
step cosmic_toggle_stack
step cosmic_move_mode,on
check "stays off while in a tab group" "$(mon | jq -r '.move_mode')" false
step cosmic_move_mode,off
# ---- the first real move of a hold starts it. Now: 1 and 2, one of them a
# one-window tab stack (T), focused.
step cosmic_toggle_stack
step spawn,xterm; sleep 1
f() { mon | jq -r ".$1"; }
step cosmic_move_mode,hold
check "holding the keys alone does nothing" "$(f move_mode)" false
step cosmic_move,down
check "the first move starts it" "$(f move_mode)" true
step cosmic_move,left
check "still on after the next move" "$(f move_mode)" true
check "one accent (the window)" "$(f move_mode_accents)" 1
step cosmic_move_mode,release
check "off after letting go" "$(f move_mode)" false
step cosmic_move,right
check "a move without the keys does not start it" "$(f move_mode)" false
step cosmic_move_mode,hold
check "a new hold waits for its own move" "$(f move_mode)" false
step cosmic_move_mode,release

# ---- quick taps do not flash it; the arrow must be up, or a second move come
q() { "$mm" dispatch "$@" >/dev/null; }
seen=no; watch() { for _ in $(seq "$1"); do [ "$(f move_mode)" = true ] && seen=yes; sleep 0.02; done; }
q cosmic_move_mode,hold; q cosmic_move_mode,keydown; q cosmic_move,up
q cosmic_move_mode,keyup; watch 2; q cosmic_move_mode,release; watch 20
check "a quick tap never shows it" "$seen" no
q cosmic_move_mode,hold; q cosmic_move_mode,keydown; step cosmic_move,left
check "not while the arrow is still down" "$(f move_mode)" false
q cosmic_move_mode,keyup
check "nor at the moment it comes up" "$(f move_mode)" false
sleep 0.5
check "but after the delay, keys still held" "$(f move_mode)" true
step cosmic_move_mode,release
q cosmic_move_mode,hold; q cosmic_move_mode,keydown; q cosmic_move,down; q cosmic_move,up
check "(the window is not in a tab group)" "$("$mm" get focusing-client | jq -r .is_group)" false
check "a second move shows it at once" "$(f move_mode)" true
q cosmic_move_mode,keyup; step cosmic_move_mode,release

# ---- into a tab group and out again, in one hold
tabbed() { "$mm" get focusing-client | jq -r '.is_group'; }
step focusdir,left; step focusdir,left; step focusdir,left
step cosmic_toggle_stack            # the leftmost window is a one-window stack
step focusdir,right
step cosmic_move_mode,hold
seen_in=no; seen_out=no
for d in left left left left; do
	step cosmic_move,$d
	if [ "$(tabbed)" = true ]; then
		seen_in=yes; check "off inside the tab group" "$(f move_mode)" false
	elif [ $seen_in = yes ]; then
		seen_out=yes; check "back on once the window left it" "$(f move_mode)" true
		check "the tab bar is on the shrunken window" "$([ "$(f move_mode_tabs)" -ge 1 ] && echo yes)" yes
		break
	fi
done
check "went in and out" "$seen_in $seen_out" "yes yes"
step cosmic_move_mode,release
check "off" "$(f move_mode)" false

# ---- a selected group: one tile, one accent, no per-window accent
step cosmic_select_parent
check "a group is selected" "$([ "$(f group_selection_level)" -ge 1 ] && echo yes)" yes
step cosmic_move_mode,on
check "the group has one tile, as large as its outline" "$(mon | jq -c .move_mode_group)" "$(mon | jq -c .group_outline)"
check "one accent (the group)" "$(f move_mode_accents)" 1
check "no preview outlines for one window of it" "$(mon | jq '.move_mode_outlines|length')" 0
step cosmic_select_child
check "selection gone: no group tile" "$(mon | jq -c .move_mode_group)" null
check "one accent (the window again)" "$(f move_mode_accents)" 1
step cosmic_move_mode,off

# ---- a selected tab group: outlined like any window on the move, tabs included
step cosmic_toggle_stack
[ "$(tabbed)" = true ] || step cosmic_toggle_stack
check "a tab group" "$(tabbed)" true
step cosmic_select_parent
check "the tab group is selected" "$([ "$(f group_selection_level)" -ge 1 ] && echo yes)" yes
step cosmic_move_mode,on
check "no accent on its tile" "$(mon | jq -c "[.move_mode_group,.group_outline]")" "[null,null]"
check "one accent" "$(f move_mode_accents)" 1
# within the slot (the window plus its tab bar) on every side
inside() {
	local c; c=$("$mm" get focusing-client | jq -c '{x,y,width,height}')
	mon | jq --argjson c "$c" '.move_mode_accent_box as $a | $a.x > $c.x and $a.x+$a.width < $c.x+$c.width and $a.y < $c.y+$c.height/4 and $a.y+$a.height < $c.y+$c.height'
}
check "it is around the shrunken window, within the tile" "$(inside)" true
for d in left right up down; do step cosmic_move,$d; [ "$(f move_mode)" = true ] && check "still so after moving $d" "$(inside) $(f move_mode_accents)" "true 1"; done
step cosmic_move_mode,off
check "its normal outline is back" "$(mon | jq ".group_outline != null")" true
check "still selected afterwards" "$([ "$(f group_selection_level)" -ge 1 ] && echo yes)" yes
[ $fails = 0 ] && echo "ALL LIVE CHECKS PASSED" || { echo "$fails FAILED"; exit 1; }
