#!/usr/bin/env bash
# Set up the source trees a fresh clone of this repository does not contain.
#
#   packaging/setup-src.sh [--with-cosmic]
#
# Clones upstream Mango at the PKGBUILD's version into src/mango and applies
# cosmic.patch, left uncommitted: those changes ARE the patch (refresh-patch.sh
# writes them back). --with-cosmic also clones cosmic-comp into src/cosmic-comp,
# a read-only reference that nothing needs to build. Never replaces a tree.
set -euo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
need git
ver=$(pkg_var pkgver)
mkdir -p "$ROOT/src"
if [[ -e $ROOT/src/mango ]]; then
	echo "src/mango already exists; left alone"
else
	tmp=$(mktemp -d "$ROOT/src/.setup.XXXXXX")
	trap 'rm -rf "$tmp"' EXIT
	git -c advice.detachedHead=false clone --quiet --branch "$ver" "$UPSTREAM.git" "$tmp/mango"
	git -C "$tmp/mango" apply "$PKG/cosmic.patch"
	mv "$tmp/mango" "$ROOT/src/mango"
	echo "src/mango: Mango $ver with cosmic.patch applied"
fi
if [[ ${1:-} == --with-cosmic && ! -e $ROOT/src/cosmic-comp ]]; then
	git clone --quiet --depth 1 https://github.com/pop-os/cosmic-comp "$ROOT/src/cosmic-comp"
	echo "src/cosmic-comp: reference clone"
fi
echo "Next: meson setup build-layout src/mango && ninja -C build-layout"
