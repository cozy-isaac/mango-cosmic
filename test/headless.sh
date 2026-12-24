#!/usr/bin/env bash
# Runs the locally built Mango in wlroots' HEADLESS backend (no display needed)
# in its own runtime directory, so it cannot touch your session. Lets scripts
# open real windows (xterm) and drive the compositor.
#
#   test/headless.sh start [config]   start it
#   test/headless.sh stop             stop it and remove its runtime dir
#
# Drive it ONLY through test/mm (mmsg that ignores the environment you inherit).
# Never call a bare `mmsg` from a session you care about: it talks to whatever
# compositor MANGO_INSTANCE_SIGNATURE points at, which inside your desktop is
# your real one.
#
# Binary: $MANGO_BIN or build-layout/mango. The runtime dir is short on purpose
# (Unix socket paths are limited to 108 bytes).
set -euo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
bin=${MANGO_BIN:-$here/build-layout/mango}
run=/run/user/$(id -u)/mct
log=${TMPDIR:-/tmp}/mango-headless.log
sock() { ls "$run"/mango-*.sock 2>/dev/null | head -1 || true; }

case ${1:-} in
start)
	cfg=${2:-$here/test/headless.conf}
	"$0" stop
	mkdir -p "$run"
	chmod 700 "$run"
	env -i HOME="$run" PATH="$PATH" XDG_RUNTIME_DIR="$run" WLR_BACKENDS=headless \
		WLR_RENDERER=gles2 WLR_HEADLESS_OUTPUTS="${OUTPUTS:-1}" \
		timeout "${HEADLESS_TIMEOUT:-900}" "$bin" -c "$cfg" >"$log" 2>&1 &
	echo $! >"$run.pid"
	for _ in $(seq 50); do [ -n "$(sock)" ] && break; sleep 0.2; done
	[ -n "$(sock)" ] || { echo "mango did not start; log: $log" >&2; "$0" stop; exit 1; }
	sleep 0.5
	echo "headless mango up ($(sock))" ;;
stop)
	# only ever the process this script started; never match by name, that
	# could hit your real session
	if [ -f "$run.pid" ]; then
		kill "$(cat "$run.pid")" 2>/dev/null || true
		sleep 0.5
		rm -f "$run.pid"
	fi
	rm -rf "$run" ;;
*) sed -n '2,17p' "$0"; exit 2 ;;
esac
