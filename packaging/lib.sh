# Shared helpers for update.sh and refresh-patch.sh. Source it; don't run it.
ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
PKG=$ROOT/packaging/mangowm-cosmic
UPSTREAM=https://github.com/mangowm/mango

die() { echo "error: $*" >&2; exit 1; }
need() { for t in "$@"; do command -v "$t" >/dev/null || die "missing tool: $t"; done; }

# Value of a PKGBUILD variable, e.g. pkg_var pkgver
pkg_var() { (cd "$PKG" && . ./PKGBUILD && printf '%s' "${!1}"); }

# Local file name of each entry in source=() (the part before "::", else basename)
pkg_source_names() {
	(cd "$PKG" && . ./PKGBUILD
	 for s in "${source[@]}"; do
		 if [[ $s == *::* ]]; then echo "${s%%::*}"; else basename "$s"; fi
	 done)
}

# Recompute sha256sums=() for every source we can read: files next to the
# PKGBUILD, plus anything in directory $1 (where the upstream tarball lives).
# Entries we cannot read keep their old value.
rewrite_sums() {
	local cache=${1:-} i f
	local -a names sums
	mapfile -t names < <(pkg_source_names)
	mapfile -t sums < <(cd "$PKG" && . ./PKGBUILD && printf '%s\n' "${sha256sums[@]}")
	for i in "${!names[@]}"; do
		f=${names[i]}
		if [[ -f $PKG/$f ]]; then
			sums[i]=$(sha256sum "$PKG/$f" | cut -d' ' -f1)
		elif [[ -n $cache && -f $cache/$f ]]; then
			sums[i]=$(sha256sum "$cache/$f" | cut -d' ' -f1)
		fi
	done
	python3 - "$PKG/PKGBUILD" "${sums[@]}" <<'PY'
import re, sys
path, sums = sys.argv[1], sys.argv[2:]
text = open(path).read()
block = "sha256sums=(" + "\n            ".join("'%s'" % s for s in sums) + ")"
text, n = re.subn(r"sha256sums=\(.*?\)", lambda m: block, text, count=1, flags=re.S)
assert n == 1, "sha256sums=() not found"
open(path, "w").write(text)
PY
}

# Write the patch for a patched Mango tree (default src/mango) against its tag.
write_patch() {
	local tree=${1:-$ROOT/src/mango}
	git -C "$tree" rev-parse --git-dir >/dev/null 2>&1 || die "$tree is not a git tree"
	# new files must be known to git to show up in the diff
	git -C "$tree" ls-files --others --exclude-standard -z |
		xargs -0 -r git -C "$tree" add -N --
	git -C "$tree" diff HEAD >"$PKG/cosmic.patch"
	[[ -s $PKG/cosmic.patch ]] || die "patch came out empty"
}
