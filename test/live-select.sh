#!/usr/bin/env bash
# Group selection (Super+[ / Super+]) on the real compositor code (headless).
# usage: live-select.sh [layout]
set -euo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
layout=${1:-cosmic_dwindle}
mm=$here/test/mm
conf=$(mktemp "${TMPDIR:-/tmp}/sel.XXXXXX.conf")
sed "s/layout_name:cosmic_scroller/layout_name:$layout/" "$here/test/headless.conf" >"$conf"
trap '"$here/test/headless.sh" stop; rm -f "$conf"' EXIT
"$here/test/headless.sh" start "$conf" >/dev/null

step() { "$mm" dispatch "$@" >/dev/null; sleep 0.5; }
fails=0
shape() { "$mm" get all-clients | jq -r '[.clients[]|select(.is_visible)]
	 | group_by(.x) | sort_by(.[0].x) | map(sort_by(.y)|map("\(.id)\(if .is_group then "*" else "" end)")|join("/")) | join(" | ")'; }
expect() { local got; got=$(shape)
	if [ "$got" = "$2" ]; then echo "ok    $1: $got"; else echo "FAIL  $1: got '$got' want '$2'"; fails=$((fails+1)); fi; }
mon() { "$mm" get all-monitors | jq -r '.monitors[]|select(.active)'; }
level() { mon | jq -r '.group_selection_level'; }
outline() { mon | jq -c '.group_outline // "none"'; }
check() { if [ "$2" = "$3" ]; then echo "ok    $1: $2"; else echo "FAIL  $1: got '$2' want '$3'"; fails=$((fails+1)); fi; }

echo "layout: $layout   (* = member of a tab stack)"
for _ in 1 2 3; do step spawn,xterm; sleep 1; done
# three windows: 1 | 2/3 (dwindle) or 1 | 2 | 3 (scroller); put 3 under 2 in both
[ "$layout" = cosmic_scroller ] && step cosmic_move,down
expect "start" "$( [ "$layout" = cosmic_scroller ] && echo '1 | 2/3' || echo '1 | 2/3' )"
check "no selection yet" "$(level)" 0

step cosmic_select_parent
check "parent selects the column (level 1)" "$(level)" 1
col=$(outline)
check "an outline is drawn" "$([ "$col" != '"none"' ] && echo yes || echo no)" yes
step cosmic_select_parent
check "parent again selects everything (level 2)" "$(level)" 2
all=$(outline)
check "the outline grew" "$([ "$all" != "$col" ] && echo yes || echo no)" yes
step cosmic_select_parent
check "no group above the root: stays at level 2" "$(level)" 2
step cosmic_select_child
check "child steps back (level 1)" "$(level)" 1
check "outline is the column again" "$(outline)" "$col"
step cosmic_select_child
check "child again clears the selection" "$(level)" 0
check "outline hidden" "$(outline)" '"none"'

# focus change clears the selection
step cosmic_select_parent; step focusdir,left
check "moving focus clears the selection" "$(level)" 0
step focusdir,right

# group move: the 2/3 column moves left past window 1
step cosmic_select_parent; step cosmic_move,left
expect "the selected group moved as one" "2/3 | 1"
check "selection follows the group" "$(level)" 1

# turning the selected group into a stack
step cosmic_toggle_stack
check "selection cleared after toggling" "$(level)" 0
vis=$("$mm" get all-clients | jq '[.clients[]|select(.is_visible)]|length')
grp=$("$mm" get all-clients | jq '[.clients[]|select(.is_group)]|length')
check "the group became one tab stack (2 visible tiles, 2 tabs)" "$vis/$grp" "2/2"

# --- from a tab: the first level is the tab stack itself ---
# (state now: [2,3] stack beside window 1)
step cosmic_select_parent
check "from a tab, level 1 is the stack" "$(level)" 1
box=$("$mm" get all-clients | jq -c '[.clients[]|select(.is_visible and .is_group)][0]|{x,y,width,height}')
ol=$(outline)
inside=$(jq -n --argjson o "$ol" --argjson b "$box" '($o.x<=$b.x and $o.y<=$b.y and $o.x+$o.width>=$b.x+$b.width and $o.y+$o.height>=$b.y+$b.height)')
check "the outline encloses the stack window (and its tab bar)" "$inside" true
check "the outline starts at the top of the slot, above the tab bar" "$([ "$(jq -n --argjson o "$ol" --argjson b "$box" '$o.y < $b.y')" = true ] && echo yes || echo no)" yes
step cosmic_select_parent
check "next level is the whole tag" "$(level)" 2
step cosmic_select_child
step cosmic_move,right
first_is_plain=$("$mm" get all-clients | jq -r '[.clients[]|select(.is_visible)]|sort_by(.x)|.[0].is_group')
tabs=$("$mm" get all-clients | jq '[.clients[]|select(.is_group)]|length')
check "moving the selected stack moves it as one (stack now on the right, 2 tabs)" "$first_is_plain/$tabs" "false/2"
check "selection stays on the stack" "$(level)" 1
step cosmic_toggle_stack
tabs=$("$mm" get all-clients | jq '[.clients[]|select(.is_group)]|length')
check "Super+T on a selected stack dissolves it" "$tabs" 0

"$mm" get version >/dev/null || { echo "FAIL  compositor died"; fails=$((fails+1)); }
[ "$fails" -eq 0 ] && echo "ALL SELECTION CHECKS PASSED ($layout)" || { echo "$fails FAILED"; exit 1; }
