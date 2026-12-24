#!/usr/bin/env bash
# Drives the REAL compositor code (headless, isolated) through cosmic_scroller
# scenarios with real xterm windows and prints the resulting columns.
# Needs: build-layout/mango, xterm, jq. Touches nothing outside test/headless.sh's
# private runtime dir.
set -euo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
mm=$here/test/mm
trap '"$here/test/headless.sh" stop' EXIT
"$here/test/headless.sh" start "${1:-$here/test/headless.conf}" >/dev/null

fails=0
# columns left to right: "id(x,y WxH)" grouped by x
cols() {
	"$mm" get all-clients | jq -r '[.clients[]|select(.is_visible)]
	  | sort_by(.x,.y) | map("\(.id)(\(.x),\(.y) \(.width)x\(.height))") | join("  ")'
}
shape() { # "1 | 3/2 | 4" style: columns separated by |, stacked windows by /
	"$mm" get all-clients | jq -r '[.clients[]|select(.is_visible)]
	  | group_by(.x) | sort_by(.[0].x) | map(sort_by(.y)|map(.id|tostring)|join("/")) | join(" | ")'
}
step() { "$mm" dispatch "$@" >/dev/null; sleep 0.4; }
expect() { # name want
	local got; got=$(shape)
	if [ "$got" = "$2" ]; then echo "ok    $1: $got"; else echo "FAIL  $1: got '$got' want '$2'"; fails=$((fails+1)); fi
}

for _ in 1 2 3; do step spawn,xterm; sleep 1; done
ids=($("$mm" get all-clients | jq -r '[.clients[].id]|sort|.[]')); a=${ids[0]} b=${ids[1]} c=${ids[2]}
echo "windows: $a $b $c (focus on $c)"
echo "layout:  $("$mm" get all-monitors | jq -r '.monitors[0].layout_symbol')"
expect "three columns" "$a | $b | $c"

step cosmic_move,left
expect "move left swaps with the neighbour" "$a | $c | $b"

step cosmic_move,up
expect "up stacks onto the left column" "$c/$a | $b"

step cosmic_move,right
expect "right expels it into its own column" "$a | $c | $b"

step cosmic_move,right
expect "right again swaps" "$a | $b | $c"

before=$("$mm" get all-clients | jq -r --argjson id "$c" '.clients[]|select(.id==$id)|.width')
step switch_proportion_preset
after=$("$mm" get all-clients | jq -r --argjson id "$c" '.clients[]|select(.id==$id)|.width')
if [ "$after" -gt "$before" ]; then echo "ok    width preset widens the column: $before -> $after"; else echo "FAIL  width preset: $before -> $after"; fails=$((fails+1)); fi


# focus follows the strip: moving focus left scrolls the focused column into view
step focusdir,left
fid=$("$mm" get focusing-client | jq -r .id)
fx=$("$mm" get focusing-client | jq -r '.x') ; fw=$("$mm" get focusing-client | jq -r '.width')
mw=$("$mm" get all-monitors | jq -r '.monitors[0].width')
if [ "$fid" = "$b" ] && [ "$fx" -ge 0 ] && [ $((fx + fw)) -le "$mw" ]; then echo "ok    focusdir,left focuses $fid and scrolls it into view (x=$fx w=$fw)"; else echo "FAIL  focusdir left: focus=$fid x=$fx w=$fw"; fails=$((fails+1)); fi

# keyboard resize widens the focused column
w0=$("$mm" get focusing-client | jq -r .width); step resizewin,+80,+0; w1=$("$mm" get focusing-client | jq -r .width)
if [ "$w1" -gt "$w0" ]; then echo "ok    resizewin widens the column: $w0 -> $w1"; else echo "FAIL  resizewin: $w0 -> $w1"; fails=$((fails+1)); fi

# fullscreen round trip keeps the compositor and layout intact
step togglefullscreen; sleep 0.3; step togglefullscreen
"$mm" get version >/dev/null && expect "fullscreen round trip keeps the columns" "$a | $b | $c" || { echo "FAIL  compositor died"; fails=$((fails+1)); }

# switching layouts back and forth keeps every window
step setlayout,cosmic_dwindle; n1=$("$mm" get all-clients | jq '[.clients[]|select(.is_visible)]|length')
step setlayout,scroller;       n2=$("$mm" get all-clients | jq '[.clients[]|select(.is_visible)]|length')
step setlayout,cosmic_scroller; n3=$("$mm" get all-clients | jq '[.clients[]|select(.is_visible)]|length')
if [ "$n1$n2$n3" = "333" ]; then echo "ok    layout switching keeps all 3 windows (CD, S, CS)"; else echo "FAIL  layout switching: $n1 $n2 $n3"; fails=$((fails+1)); fi
step killclient; sleep 0.5
nk=$("$mm" get all-clients | jq '[.clients[]|select(.is_visible)]|length')
[ "$nk" = 2 ] && echo "ok    closing a window re-lays the strip out (2 left)" || { echo "FAIL  after killclient: $nk visible"; fails=$((fails+1)); }

echo; echo "final: $(cols)"
[ "$fails" -eq 0 ] && echo "ALL LIVE CHECKS PASSED" || { echo "$fails FAILED"; exit 1; }
