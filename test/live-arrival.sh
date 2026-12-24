#!/usr/bin/env bash
# Two headless outputs: a window moved from the left output to the right one must
# arrive at the left edge of the destination's top-level group (not stacked with
# whatever window is there). usage: live-arrival.sh [cosmic_dwindle|cosmic_scroller]
set -euo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
layout=${1:-cosmic_dwindle}
mm=$here/test/mm
conf=$(mktemp "${TMPDIR:-/tmp}/arrival.XXXXXX.conf")
sed "s/layout_name:cosmic_scroller/layout_name:$layout/" "$here/test/headless.conf" >"$conf"
trap '"$here/test/headless.sh" stop; rm -f "$conf"' EXIT
OUTPUTS=2 "$here/test/headless.sh" start "$conf" >/dev/null

step() { "$mm" dispatch "$@" >/dev/null; sleep 0.5; }
mons=$("$mm" get all-monitors | jq -r '[.monitors[]]|sort_by(.x)|map(.name)|join(" ")')
read -r left right <<<"$mons"
echo "layout: $layout   outputs: $left (left)  $right (right)"

step focusmon,"$right"
for _ in 1 2 3; do step spawn,xterm; sleep 1; done
step focusmon,"$left"
step spawn,xterm; sleep 1
d=$("$mm" get all-clients | jq -r --arg m "$left" '[.clients[]|select(.monitor==$m)][0].id')
before=$("$mm" get all-clients | jq -r --arg m "$right" '[.clients[]|select(.monitor==$m)|.id]|sort|map(tostring)|join(" ")')
echo "right output before: $before   moving $d across"
step cosmic_move,right
sleep 0.5
"$mm" get all-clients | jq -r --arg m "$right" --argjson d "$d" '
  [.clients[]|select(.monitor==$m)] as $w
  | ($w|map(.height)|max) as $h
  | ($w|map(select(.id==$d))[0]) as $me
  | "arrived: id \($me.id) at x=\($me.x) \($me.width)x\($me.height); right output now: "
    + ($w|sort_by(.x,.y)|map("\(.id)(\(.x),\(.y) \(.width)x\(.height))")|join("  "))
  , (if ($w|map(.x)|min) == $me.x and $me.height >= ($h - 2) then "OK: leftmost and full height (not stacked)"
     else "FAIL: not at the left edge at full height" end)'
