#!/usr/bin/env bash
# A selected group moved past the edge of its output goes to the next output as
# one piece (shape kept), at the near edge. usage: live-select-monitor.sh [layout]
set -euo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
layout=${1:-cosmic_dwindle}
mm=$here/test/mm
conf=$(mktemp "${TMPDIR:-/tmp}/selmon.XXXXXX.conf")
sed "s/layout_name:cosmic_scroller/layout_name:$layout/" "$here/test/headless.conf" >"$conf"
trap '"$here/test/headless.sh" stop; rm -f "$conf"' EXIT
OUTPUTS=2 "$here/test/headless.sh" start "$conf" >/dev/null

step() { "$mm" dispatch "$@" >/dev/null; sleep 0.5; }
fails=0
check() { if [ "$2" = "$3" ]; then echo "ok    $1: $2"; else echo "FAIL  $1: got '$2' want '$3'"; fails=$((fails+1)); fi; }
read -r left right <<<"$("$mm" get all-monitors | jq -r '[.monitors[]]|sort_by(.x)|map(.name)|join(" ")')"
onmon() { "$mm" get all-clients | jq -r --arg m "$1" '[.clients[]|select(.monitor==$m and .is_visible)]|length'; }
mon() { "$mm" get all-monitors | jq -r --arg m "$1" '.monitors[]|select(.name==$m)'; }
echo "layout: $layout   outputs: $left (left)  $right (right)"

# right output: one window (4); left output: 1 | 2/3
step focusmon,"$right"; step spawn,xterm; sleep 1
old=$("$mm" get all-clients | jq -r --arg m "$right" '[.clients[]|select(.monitor==$m)][0].id')
step focusmon,"$left"
for _ in 1 2 3; do step spawn,xterm; sleep 1; done
[ "$layout" = cosmic_scroller ] && step cosmic_move,down
check "before: left has 3 tiles" "$(onmon "$left")" 3
check "before: right has 1 tile" "$(onmon "$right")" 1

step cosmic_select_parent       # the 2/3 column
check "column selected" "$(mon "$left" | jq -r .group_selection_level)" 1
step cosmic_move,right          # it is on the right edge of the left output
check "left output keeps 1 tile" "$(onmon "$left")" 1
check "right output now has 3 tiles" "$(onmon "$right")" 3
cols=$("$mm" get all-clients | jq -r --arg m "$right" '[.clients[]|select(.monitor==$m and .is_visible)]|group_by(.x)|map(length)|sort|join(",")')
check "the moved column kept its shape (a column of 2 beside the old window)" "$cols" "1,2"
leftmost=$("$mm" get all-clients | jq -r --arg m "$right" '[.clients[]|select(.monitor==$m and .is_visible)]|sort_by(.x)|.[0].id')
check "the group arrived at the near (left) edge" "$([ "$leftmost" != "$old" ] && echo yes || echo no)" yes
check "selection followed to the right output" "$(mon "$right" | jq -r .group_selection_level)" 1
check "none left on the old output" "$(mon "$left" | jq -r .group_selection_level)" 0

# and the whole tag (everything on the right output) back to the left
step cosmic_select_parent
lvl=$(mon "$right" | jq -r .group_selection_level)
step cosmic_select_parent
step cosmic_move,left
check "moving the whole tag across empties the right output" "$(onmon "$right")" 0
check "all 4 windows are on the left output" "$(onmon "$left")" 4
# --- a selected tab stack carries all its tabs across ---
OUTPUTS=2 "$here/test/headless.sh" start "$conf" >/dev/null
read -r left right <<<"$("$mm" get all-monitors | jq -r '[.monitors[]]|sort_by(.x)|map(.name)|join(" ")')"
step focusmon,"$left"; step spawn,xterm; sleep 1; step spawn,xterm; sleep 1
step groupjoin,left                  # the two windows become one tab stack
check "one stack on the left output" "$(onmon "$left")/$("$mm" get all-clients | jq '[.clients[]|select(.is_group)]|length')" "1/2"
step cosmic_select_parent            # level 1 = the stack itself
step cosmic_move,right
check "the stack left the left output" "$(onmon "$left")" 0
check "the stack arrived on the right output" "$(onmon "$right")" 1
step cosmic_toggle_stack             # unstack on the right output
check "both tabs are on the right output (2 tiles after unstacking)" "$(onmon "$right")" 2
"$mm" get version >/dev/null || { echo "FAIL  compositor died"; fails=$((fails+1)); }
[ "$fails" -eq 0 ] && echo "ALL SELECTION-MONITOR CHECKS PASSED ($layout)" || { echo "$fails FAILED"; exit 1; }
