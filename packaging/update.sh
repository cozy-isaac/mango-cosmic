#!/usr/bin/env bash
# Move mangowm-cosmic to a new upstream Mango release.
#
#   packaging/update.sh [--check] [--no-build] [--tree DIR] [<version>|latest]
#
#   --check       only test: does the patch apply to that tag and do the tests
#                 pass? Changes nothing in the project.
#   --no-build    do everything except build the .pkg.tar.zst
#   --rebuild     same upstream version, new build (pkgrel+1): use after a library
#                 bump (wlroots, scenefx...) breaks the installed binary
#   --tree DIR    use DIR as the already-patched tree for <version> (use this
#                 after resolving merge conflicts by hand; see docs/UPDATING.md)
#
# Never uses sudo and never touches ~/.config or installed packages. Installing
# is a separate step it prints at the end.
set -euo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

check=0 nobuild=0 rebuild=0 tree="" target=latest
while (($#)); do
	case $1 in
	--check) check=1 ;;
	--no-build) nobuild=1 ;;
	--rebuild) rebuild=1 ;;
	--tree) tree=${2:?--tree needs a directory}; shift ;;
	-h | --help) sed -n '2,17p' "$0"; exit 0 ;;
	-*) die "unknown option $1" ;;
	*) target=$1 ;;
	esac
	shift
done

need git curl python3 sha256sum gcc
((nobuild || check)) || need makepkg bsdtar meson ninja

old=$(pkg_var pkgver)

if ((rebuild)); then
	need makepkg bsdtar meson ninja
	rel=$(pkg_var pkgrel)
	sed -i "s/^pkgrel=.*/pkgrel=$((rel + 1))/" "$PKG/PKGBUILD"
	tmp=$(mktemp -d "${TMPDIR:-/tmp}/mangowm-cosmic-rebuild.XXXXXX")
	trap 'rm -rf "$tmp"' EXIT
	cp "$PKG"/* "$tmp/"
	(cd "$tmp" && makepkg -f --nodeps --noconfirm >makepkg.log 2>&1) || {
		tail -30 "$tmp/makepkg.log" >&2
		echo "BUILD FAILED" >&2
		exit 4
	}
	mkdir -p "$ROOT/packaging/out"
	rm -f "$ROOT"/packaging/out/mangowm-cosmic-*.pkg.tar.zst
	cp "$tmp"/mangowm-cosmic-"$old"-*.pkg.tar.zst "$ROOT/packaging/out/"
	echo "Built: $(ls "$ROOT"/packaging/out/mangowm-cosmic-*.pkg.tar.zst)"
	echo "Install (same mangowm version, so no removal needed):"
	echo "  sudo pacman -U $(ls "$ROOT"/packaging/out/mangowm-cosmic-*.pkg.tar.zst)"
	exit 0
fi
if [[ $target == latest ]]; then
	target=$(git ls-remote --tags --refs "$UPSTREAM" | sed 's#.*refs/tags/##' |
		grep -E '^[0-9]+(\.[0-9]+)+$' | sort -V | tail -1)
	[[ -n $target ]] || die "could not find the latest upstream tag"
fi
[[ $target =~ ^[0-9]+(\.[0-9]+)+$ ]] || die "bad version '$target'"
[[ $target != "$old" ]] || { echo "already at $old, nothing to do"; exit 0; }
echo "mangowm-cosmic: $old -> $target"

work=$(mktemp -d "${TMPDIR:-/tmp}/mangowm-cosmic-update.XXXXXX")
keep=0
cleanup() { ((keep)) || rm -rf "$work"; }
trap cleanup EXIT

# 1. A patched tree for the new tag
if [[ -n $tree ]]; then
	[[ -d $tree/.git ]] || die "$tree is not a git tree"
	new=$tree
else
	echo "== cloning upstream $target"
	git clone --quiet --branch "$target" "$UPSTREAM.git" "$work/new"
	new=$work/new
	echo "== applying cosmic.patch (3-way)"
	if ! git -C "$new" apply --3way --index "$PKG/cosmic.patch" 2>"$work/apply.log"; then
		cat "$work/apply.log" >&2
		echo >&2
		echo "PATCH DOES NOT APPLY CLEANLY to $target." >&2
		echo "Files with conflicts:" >&2
		git -C "$new" diff --name-only --diff-filter=U >&2 || true
		if ((check)); then exit 2; fi
		keep=1
		echo "The tree is kept at: $new" >&2
		echo "Resolve the <<<<<<< markers there, then run:" >&2
		echo "  packaging/update.sh --tree $new $target" >&2
		exit 2
	fi
fi

# 2. Tests against the new tree (move logic + the real dwindle_remove)
echo "== running tests against $target"
if ! MANGO_SRC=$new "$ROOT/test/run-tests.sh"; then
	((check)) || keep=1
	echo "TESTS FAILED on $target (tree: $new)" >&2
	exit 3
fi
if ((check)); then
	echo "OK: the patch applies to $target and the tests pass."
	echo "(Not compiled; a real update compiles it when building the package.)"
	exit 0
fi

# 3. Make the new tree the working tree (old one is kept as src/mango-$old)
keep=1 # from here on the temp dir may hold the only copy of something
backup=$ROOT/src/mango-$old
[[ ! -e $backup ]] || die "$backup already exists; move it away first"
if [[ -z $tree || $tree != "$ROOT/src/mango" ]]; then
	[[ -d $ROOT/src/mango ]] && mv "$ROOT/src/mango" "$backup"
	mv "$new" "$ROOT/src/mango"
fi
write_patch "$ROOT/src/mango"

# 4. PKGBUILD: version, pkgrel, checksums
echo "== downloading the $target tarball for its checksum"
mkdir "$work/dl"
curl -fsSL -o "$work/dl/mango-$target.tar.gz" "$UPSTREAM/archive/refs/tags/$target.tar.gz"
sed -i "s/^pkgver=.*/pkgver=$target/; s/^pkgrel=.*/pkgrel=1/" "$PKG/PKGBUILD"
rewrite_sums "$work/dl"

if ((nobuild)); then
	echo "Done without building. Patch and PKGBUILD are updated for $target."
	keep=0; exit 0
fi

# 5. Build the package in a scratch copy
echo "== building the package"
mkdir "$work/pkg"
cp "$PKG"/* "$work/pkg/"
cp "$work/dl/mango-$target.tar.gz" "$work/pkg/"
(cd "$work/pkg" && makepkg -f --nodeps --noconfirm >"$work/makepkg.log" 2>&1) || {
	tail -30 "$work/makepkg.log" >&2
	echo "BUILD FAILED (log: $work/makepkg.log)" >&2
	exit 4
}
mkdir -p "$ROOT/packaging/out"
rm -f "$ROOT"/packaging/out/mangowm-cosmic-*.pkg.tar.zst
cp "$work/pkg"/mangowm-cosmic-"$target"-1-*.pkg.tar.zst "$ROOT/packaging/out/"
keep=0

cat <<MSG

Built: $(ls "$ROOT"/packaging/out/mangowm-cosmic-"$target"-1-*.pkg.tar.zst)

Install it yourself (this script never uses sudo). Pacman will refuse to update
mangowm while the old mangowm-cosmic is installed, so:

  sudo pacman -Rns mangowm-cosmic
  sudo pacman -Syu                      # brings mangowm to $target
  sudo pacman -U $ROOT/packaging/out/mangowm-cosmic-$target-1-x86_64.pkg.tar.zst

If your distro's mangowm is not $target yet, wait: the package requires the
exact same version. Then log out and back in to use it.
$([[ -e $backup ]] && echo "Old patched tree: $backup (delete when satisfied).")
Next: rebuild build-layout if you use it:  rm -rf build-layout && meson setup build-layout src/mango && ninja -C build-layout
MSG
