#!/usr/bin/env bash
# Regenerate packaging/mangowm-cosmic/cosmic.patch from the working tree in
# src/mango (the clone of the upstream tag with our changes), and update its
# checksum in the PKGBUILD. Run after editing C code; does not bump pkgrel.
#   usage: refresh-patch.sh [tree]
set -euo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
need git python3 sha256sum
write_patch "${1:-$ROOT/src/mango}"
rewrite_sums
echo "patch refreshed: $(grep -c '^diff --git' "$PKG/cosmic.patch") files; PKGBUILD checksum updated."
echo "Bump pkgrel in the PKGBUILD yourself if you plan to rebuild and reinstall."
