#!/usr/bin/env bash
# cosmic_scroller_literal=1: the strip follows COSMIC literally, so moving a column
# past a neighbour in a strip of 3 forks them into a pair sharing one column slot
# (the default list-like strip swaps instead; see live-scroller.sh).
set -euo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
mm=$here/test/mm
conf=$(mktemp "${TMPDIR:-/tmp}/literal.XXXXXX.conf")
{ cat "$here/test/headless.conf"; echo "cosmic_scroller_literal=1"; } >"$conf"
trap '"$here/test/headless.sh" stop; rm -f "$conf"' EXIT
"$here/test/headless.sh" start "$conf" >/dev/null
for _ in 1 2 3; do "$mm" dispatch spawn,xterm >/dev/null; sleep 1.3; done
w0=$("$mm" get focusing-client | jq -r .width)
"$mm" dispatch cosmic_move,left >/dev/null; sleep 0.5
w1=$("$mm" get focusing-client | jq -r .width)
if [ "$w1" -lt $((w0 * 2 / 3)) ]; then
	echo "ok    literal: moving left forks into a shared slot (width $w0 -> $w1)"
else
	echo "FAIL  literal: width $w0 -> $w1 (expected about half)"; exit 1
fi
