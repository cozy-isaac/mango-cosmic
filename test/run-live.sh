#!/usr/bin/env bash
# All live checks: real compositor code in a headless, isolated instance.
# Needs build-layout/mango (ninja -C build-layout), xterm, jq. Safe to run from
# inside your desktop session: every script talks only to its own instance.
set -u
here=$(cd "$(dirname "$0")" && pwd)
rc=0
for t in "live-scroller.sh" "live-literal.sh" "live-arrival.sh cosmic_dwindle" "live-arrival.sh cosmic_scroller" \
         "live-tabs.sh cosmic_dwindle" "live-tabs.sh cosmic_scroller" \
         "live-select.sh cosmic_dwindle" "live-select.sh cosmic_scroller" \
         "live-movemode.sh" "live-movemode-frames.sh" "live-movemode-extra.sh" "live-drag.sh" "live-drag-monitors.sh" "live-strip-view.sh" "live-strip-zoom.sh" "live-select-monitor.sh cosmic_dwindle" "live-select-monitor.sh cosmic_scroller" \
         "live-shape.sh cosmic_dwindle" "live-shape.sh cosmic_scroller"; do
	echo "=== $t"
	# shellcheck disable=SC2086
	"$here/${t%% *}" ${t#"${t%% *}"} 2>&1 | grep -E "^(ok|FAIL|ALL|OK|arrived)|FAILED" || true
	[ "${PIPESTATUS[0]}" -eq 0 ] || rc=1
done
[ $rc -eq 0 ] && echo "LIVE: ALL PASSED" || echo "LIVE: FAILURES"
exit $rc
