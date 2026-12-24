#!/usr/bin/env bash
# Remembered tab-stack shape on the real compositor code (headless):
# merge a selected group (stacks inside stay inner stacks), move tabs between
# groups, spawn rules, untab. usage: live-shape.sh [layout]
set -euo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
layout=${1:-cosmic_dwindle}
mm=$here/test/mm
conf=$(mktemp "${TMPDIR:-/tmp}/shape.XXXXXX.conf")
sed "s/layout_name:cosmic_scroller/layout_name:$layout/" "$here/test/headless.conf" >"$conf"
trap '"$here/test/headless.sh" stop; rm -f "$conf"' EXIT
"$here/test/headless.sh" start "$conf" >/dev/null

step() { "$mm" dispatch "$@" >/dev/null; sleep 0.5; }
fails=0
check() { if [ "$2" = "$3" ]; then echo "ok    $1: $2"; else echo "FAIL  $1: got '$2' want '$3'"; fails=$((fails+1)); fi; }
shape() { "$mm" get all-clients | jq -r '[.clients[]|select(.is_visible)]
	 | group_by(.x) | sort_by(.[0].x) | map(sort_by(.y)|map("\(.id)\(if .is_group then "*" else "" end)")|join("/")) | join(" | ")'; }
tabshape() { "$mm" get all-clients | jq -r '[.clients[]|select(.is_focused)][0].tab_shape // "none"'; }
foc() { "$mm" get all-clients | jq -r '[.clients[]|select(.is_focused)][0].id'; }
tiles() { "$mm" get all-clients | jq '[.clients[]|select(.is_visible)]|length'; }
tabs() { "$mm" get all-clients | jq '[.clients[]|select(.is_group)]|length'; }
goto() { for _ in 1 2 3 4 5 6; do [ "$(foc)" = "$1" ] && return; step focusdir,right; [ "$(foc)" = "$1" ] && return; done
	for _ in 1 2 3 4 5 6; do [ "$(foc)" = "$1" ] && return; step focusdir,left; done; }

echo "layout: $layout"
for _ in 1 2 3; do step spawn,xterm; sleep 1; done
[ "$layout" = cosmic_scroller ] && step cosmic_move,down
check "start: 1 | 2/3" "$(shape)" "1 | 2/3"

# --- merge the column 2/3 into a stack, then the whole tag around it ---
step cosmic_select_parent; step cosmic_toggle_stack
check "column became a stack (2 tabs, 2 tiles)" "$(tabs)/$(tiles)" "2/2"
step cosmic_select_parent
step cosmic_select_parent
check "two levels up from a tab: the whole tag" "$(mm=$mm; "$mm" get all-monitors | jq -r '.monitors[]|select(.active)|.group_selection_level')" 2
step cosmic_toggle_stack
check "merged: one tile, 3 tabs" "$(tiles)/$(tabs)" "1/3"
check "the shape remembers the inner stack" "$(tabshape)" "T(1,T(2,3))"

# --- moves follow adjacency (your second example, mirrored) ---
goto 3
step cosmic_move,left
check "3 left: stays at the front of its inner stack" "$(tabshape)" "T(1,T(3,2))"
step cosmic_move,left
check "3 left again: leaves the stack, which dissolves" "$(tabshape)" "T(3,1,2)"
step cosmic_move,right
check "3 right" "$(tabshape)" "T(1,3,2)"
step cosmic_move,left
check "back to the front" "$(tabshape)" "T(3,1,2)"

# --- untab restores the layout ---
step cosmic_toggle_stack
check "untab: three tiles again" "$(tiles)/$(tabs)" "3/0"
check "untab: the remembered row, in its current tab order (the column had dissolved)" "$(shape)" "3 | 1 | 2"
check "focus stays on the window we had" "$(foc)" 3

# --- a second run on a fresh instance: nothing moved, so untab gives the original back ---
"$here/test/headless.sh" start "$conf" >/dev/null
for _ in 1 2 3; do step spawn,xterm; sleep 1; done
[ "$layout" = cosmic_scroller ] && step cosmic_move,down
check "fresh start: 1 | 2/3" "$(shape)" "1 | 2/3"
step cosmic_select_parent; step cosmic_toggle_stack
step cosmic_select_parent; step cosmic_select_parent; step cosmic_toggle_stack
check "merged again" "$(tabshape)" "T(1,T(2,3))"
step cosmic_toggle_stack
check "untab: the inner stack is a stack again (2 tiles, 2 tabs)" "$(tiles)/$(tabs)" "2/2"
check "untab: a window beside the stack" "$(shape | sed 's/\*//g')" "1 | 3"
check "the inner stack remembers its own column" "$(tabshape)" "T(2,3)"
step cosmic_toggle_stack
check "untab the inner stack: the original layout" "$(shape)" "1 | 2/3"

# --- spawn rule: after the focused tab; one level up from the last tab of a stack ---
step cosmic_select_parent; step cosmic_toggle_stack
step cosmic_select_parent; step cosmic_select_parent; step cosmic_toggle_stack
check "merged for the spawn rule" "$(tabshape)" "T(1,T(2,3))"
goto 2
step spawn,xterm; sleep 1
check "spawn from a first inner tab: joins the inner stack" "$(tabshape)" "T(1,T(2,4,3))"
goto 3
step spawn,xterm; sleep 1
check "spawn from the last inner tab: one level up" "$(tabshape)" "T(1,T(2,4,3),5)"

# --- closing a window inside a shaped stack keeps the shape in step ---
step killclient; sleep 1
check "closing the newest window" "$(tabshape)" "T(1,T(2,4,3))"
step killclient; sleep 1
check "closing the focused tab" "$(tabshape)" "T(1,T(2,4))"
check "still one tile after closing" "$(tiles)" 1

# --- a plain stack (no remembered shape) inside a selection, your original case ---
"$here/test/headless.sh" start "$conf" >/dev/null
for _ in 1 2 3; do step spawn,xterm; sleep 1; done
[ "$layout" = cosmic_scroller ] && step cosmic_move,down
step groupjoin,up
check "a plain stack: 1 | stack of 2 and 3" "$(tiles)/$(tabs)/$(tabshape)" "2/2/none"
step cosmic_select_parent; step cosmic_select_parent; step cosmic_toggle_stack
check "merged: the stack becomes an inner stack (tab order 3,2 as joined)" "$(tabshape)" "T(1,T(3,2))"
step cosmic_toggle_stack
check "untab: back to a window beside a plain stack" "$(tiles)/$(tabs)/$(tabshape)" "2/2/none"

"$mm" get version >/dev/null || { echo "FAIL  compositor died"; fails=$((fails+1)); }
[ "$fails" -eq 0 ] && echo "ALL SHAPE CHECKS PASSED ($layout)" || { echo "$fails FAILED"; exit 1; }
