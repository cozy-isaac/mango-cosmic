#!/usr/bin/env bash
# Builds and runs both harnesses with ASan/UBSan. No Wayland needed.
set -eu
here=$(cd "$(dirname "$0")/.." && pwd)
src=${MANGO_SRC:-$here/src/mango}   # tree to test (update.sh points this at a new tag)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cc=(gcc -g -Wall -Wextra -fsanitize=address,undefined -I"$here/test/stubs" -I"$src/include" -I"$tmp")
export ASAN_OPTIONS=detect_leaks=0
"${cc[@]}" "$here/test/test_cosmic_move.c" "$src/src/layout/dwindle_cosmic.c" "$src/src/layout/tab_shape.c" -lm -o "$tmp/t1"
# cut the real dwindle_remove (and its helpers) out of dwindle.c
awk '/^static DwindleNode \*locked_horizontal_resize_node/{p=1} /^void dwindle_assign\(/{p=0} p' \
  "$src/src/layout/dwindle.c" > "$tmp/dwindle_extract.inc"
"${cc[@]}" "$here/test/test_remove.c" -lm -o "$tmp/t2"
"${cc[@]}" "$here/test/test_tab_shape.c" "$src/src/layout/tab_shape.c" -o "$tmp/t3"
"$tmp/t1" | tail -1
"$tmp/t3" | tail -1
"$tmp/t2"
