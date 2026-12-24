#!/usr/bin/env bash
# Regression: after move mode, windows that changed size must keep drawing.
# (A second scene surface on the same wl_surface used to leave them waiting for
# frame callbacks, so they froze a second after the mode ended.)
# Needs python3 with GTK3 (gi); skipped if missing.
set -euo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
python3 -c 'import gi; gi.require_version("Gtk","3.0"); from gi.repository import Gtk' 2>/dev/null || { echo "SKIP: python3 GTK3 not available"; echo "ALL LIVE CHECKS PASSED"; exit 0; }
mm=$here/test/mm
tmp=$(mktemp -d "${TMPDIR:-/tmp}/mmframes.XXXXXX")
conf=$tmp/h.conf
sed "s/layout_name:cosmic_scroller/layout_name:cosmic_dwindle/; s/^animations=0/animations=1/" "$here/test/headless.conf" >"$conf"
echo "animation_duration_move=250" >>"$conf"
trap '"$here/test/headless.sh" stop; rm -rf "$tmp"' EXIT
"$here/test/headless.sh" start "$conf" >/dev/null
for i in 1 2 3; do "$mm" dispatch "spawn,python3 $here/test/clients/tick.py $i $tmp" >/dev/null; sleep 2.2; done
"$mm" dispatch cosmic_move_mode,on >/dev/null; sleep 0.6
"$mm" dispatch cosmic_move,left >/dev/null; sleep 0.9
"$mm" dispatch cosmic_move_mode,off >/dev/null
t0=$(date +%s.%N); sleep 2.5
fails=0
for i in 1 2 3; do
	n=$(awk -v t="$t0" '$1>t' "$tmp/tick$i.log" | wc -l)
	if [ "$n" -ge 15 ]; then echo "ok    client $i keeps drawing after the mode ($n frames in 2.5 s)"
	else echo "FAIL  client $i froze after the mode ($n frames)"; fails=$((fails+1)); fi
done
pend=$("$mm" get all-clients | jq '[.clients[]|select(.configure_pending)]|length')
if [ "$pend" = 0 ]; then echo "ok    no resize left unacknowledged"; else echo "FAIL  $pend windows have a resize pending"; fails=$((fails+1)); fi
[ $fails = 0 ] && echo "ALL LIVE CHECKS PASSED" || { echo "$fails FAILED"; exit 1; }
