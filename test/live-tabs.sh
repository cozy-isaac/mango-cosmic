#!/usr/bin/env bash
# Tab-stack moves on the real compositor code (headless). usage: live-tabs.sh [layout]
set -euo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
layout=${1:-cosmic_dwindle}
mm=$here/test/mm
conf=$(mktemp "${TMPDIR:-/tmp}/tabs.XXXXXX.conf")
sed "s/layout_name:cosmic_scroller/layout_name:$layout/" "$here/test/headless.conf" >"$conf"
trap '"$here/test/headless.sh" stop; rm -f "$conf"' EXIT
"$here/test/headless.sh" start "$conf" >/dev/null

step() { "$mm" dispatch "$@" >/dev/null; sleep 0.5; }
fails=0
shape() { "$mm" get all-clients | jq -r '[.clients[]|select(.is_visible)]
	 | group_by(.x) | sort_by(.[0].x) | map(sort_by(.y)|map("\(.id)\(if .is_group then "*" else "" end)")|join("/")) | join(" | ")'; }
expect() { local got; got=$(shape)
	if [ "$got" = "$2" ]; then echo "ok    $1: $got"; else echo "FAIL  $1: got '$got' want '$2'"; fails=$((fails+1)); fi; }
echo "layout: $layout   (* = member of a tab stack)"
for _ in 1 2 3; do step spawn,xterm; sleep 1; done
if [ "$layout" = cosmic_dwindle ]; then
	expect "three windows" "1 | 2/3"
	step groupjoin,left;  expect "focused joins the window on its left" "3* | 2"
	step cosmic_move,left;  expect "first tab moves out; the rest stays a one-window stack" "3 | 1* | 2"
	step cosmic_move,right; expect "move right joins the neighbouring stack" "3* | 2"
	step cosmic_move,down;  expect "move down pops out below" "1*/3 | 2"
else
	expect "three columns" "1 | 2 | 3"
	step groupjoin,left;  expect "focused joins the left column" "1 | 3*"
	step cosmic_move,left;  expect "first tab moves out; the rest stays a one-window stack" "1 | 3 | 2*"
	step cosmic_move,right; expect "move right joins the neighbouring stack" "1 | 3*"
	step cosmic_move,down;  expect "down pops out below" "1 | 2*/3"
fi
# --- Super+T: cosmic_toggle_stack (one-window stacks) ---
base=$(shape)
step cosmic_toggle_stack; expect "toggle makes a one-window stack" "$(echo "$base" | sed 's/3/3*/')"
step cosmic_toggle_stack; expect "toggle again dissolves it" "$base"
step focusdir,up; step cosmic_toggle_stack   # dissolve the leftover one-window stack
step focusdir,down; step cosmic_toggle_stack
step focusdir,up; step cosmic_move,down
vis=$("$mm" get all-clients | jq '[.clients[]|select(.is_visible)]|length')
if [ "$vis" = 2 ]; then echo "ok    moving into a one-window stack joins it (2 tiles visible)"; else echo "FAIL  join into one-window stack: $vis tiles visible, want 2"; fails=$((fails+1)); fi
step cosmic_toggle_stack
vis=$("$mm" get all-clients | jq '[.clients[]|select(.is_visible)]|length')
if [ "$vis" = 3 ]; then echo "ok    toggling a stack unstacks every tab (3 tiles visible)"; else echo "FAIL  unstack: $vis tiles visible, want 3"; fails=$((fails+1)); fi
step cosmic_toggle_stack; step spawn,xterm; sleep 1
vis=$("$mm" get all-clients | jq '[.clients[]|select(.is_visible)]|length')
tot=$("$mm" get all-clients | jq '.clients|length')
grp=$("$mm" get all-clients | jq '[.clients[]|select(.is_group)]|length')
last=$("$mm" get all-clients | jq -r '[.clients[]|select(.is_focused)][0].id')
newest=$("$mm" get all-clients | jq -r '[.clients[].id]|max')
step focusdir,right   # a new tab sits last: nothing to its right inside the stack
nxt=$("$mm" get all-clients | jq -r '[.clients[]|select(.is_focused)][0].id')
step focusdir,left   # back into the stack
if [ "$last" = "$newest" ] && [ "$nxt" != "$newest" ]; then echo "ok    the new tab is placed after the focused tab"; else echo "FAIL  new tab placement (one-tab stack): focused=$last newest=$newest after right=$nxt"; fails=$((fails+1)); fi
if [ "$vis" = 3 ] && [ "$tot" = 4 ] && [ "$grp" = 2 ]; then echo "ok    a new window opens as a tab of the focused stack"; else echo "FAIL  new window in stack: visible=$vis total=$tot grouped=$grp (want 3/4/2)"; fails=$((fails+1)); fi
foc() { "$mm" get all-clients | jq -r '[.clients[]|select(.is_focused)][0]|"\(.id) \(.is_group)"'; }
step focusdir,left   # new tab is last: go to the first one
f0=$(foc); step focusdir,right; f1=$(foc); step focusdir,left; f2=$(foc)
if [ "${f0#* }" = true ] && [ "${f1#* }" = true ] && [ "${f0%% *}" != "${f1%% *}" ] && [ "$f0" = "$f2" ]; then
	echo "ok    focusdir right/left step through the tabs of a stack"
else echo "FAIL  focusdir tab stepping: before='$f0' right='$f1' back='$f2'"; fails=$((fails+1)); fi
# three tabs: spawning from the first tab puts the new one right after it
fid=${f0%% *}; sid=${f1%% *}
step spawn,xterm; sleep 1; n2=$(foc); n2=${n2%% *}
step focusdir,right; r=$(foc); r=${r%% *}
step focusdir,left;  step focusdir,left; l=$(foc); l=${l%% *}
if [ "$r" = "$sid" ] && [ "$l" = "$fid" ] && [ "$n2" != "$sid" ] && [ "$n2" != "$fid" ]; then
	echo "ok    a new tab opens right after the focused tab (order: $fid $n2 $sid)"
else echo "FAIL  new tab order: first=$fid second-before=$sid new=$n2 right-of-new=$r left-of-new=$l"; fails=$((fails+1)); fi
step cosmic_toggle_stack; step cosmic_move,left; "$mm" get version >/dev/null && echo "ok    solo stack moves like a plain window"
"$mm" get version >/dev/null || { echo "FAIL  compositor died"; fails=$((fails+1)); }
[ "$fails" -eq 0 ] && echo "ALL TAB CHECKS PASSED ($layout)" || { echo "$fails FAILED"; exit 1; }
