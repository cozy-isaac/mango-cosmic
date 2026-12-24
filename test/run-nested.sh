#!/usr/bin/env bash
# Runs the locally built patched Mango as a nested window inside the current
# Wayland session, with test/nested.conf. Installs nothing, reads nothing from
# ~/.config/mango. Quit it with ALT+SHIFT+e.
set -eu
here=$(cd "$(dirname "$0")/.." && pwd)
[[ -n ${WAYLAND_DISPLAY:-} ]] || { echo "run this from inside a Wayland session" >&2; exit 1; }
exec "$here/build-layout/mango" -c "$here/test/nested.conf" -d -s 'alacritty'
