# Updating mangowm-cosmic

Read this before touching versions. It is written to be followed step by step by
a person or an agent. **Nothing here needs sudo except the final install, which
you (the human) run.** Scripts never touch `~/.config` or installed packages.

## Why this is needed

`mangowm-cosmic` depends on the exact same `mangowm` version
(`depends=("mangowm=$pkgver")`), because it reuses stock `mmsg`, portals and the
systemd target, and it links the same `wlroots0.20` / `scenefx`. So:

| You see | Do |
|---|---|
| `pacman -Syu` fails: *installing mangowm (X) breaks dependency 'mangowm=Y' required by mangowm-cosmic* | **New release**: follow "New release" below |
| `mango-cosmic` crashes at start or prints a missing-symbol/soname error after a system update, same mangowm version | **Library bump**: `packaging/update.sh --rebuild`, then `sudo pacman -U` the result |
| You changed C code in `src/mango` | `test/run-tests.sh`, `packaging/refresh-patch.sh`, `packaging/update.sh --rebuild`, `sudo pacman -U` |

The stock "Mango" login entry always keeps working, so a broken COSMIC session is
never a lockout.

## New release (the main procedure)

0. **Pick the version Arch ships, not necessarily upstream's newest tag.** The
   package must equal the installed `mangowm`:
   ```sh
   pacman -Si mangowm | grep '^Version'      # e.g. 0.18.7-1  -> use 0.18.7
   grep '^pkgver' packaging/mangowm-cosmic/PKGBUILD   # what we are on now
   ```
1. **Dry run** (changes nothing in the project, needs network):
   ```sh
   packaging/update.sh --check 0.18.7
   ```
   `--check` runs the unit tests only. After a real update also run
   `test/run-live.sh` (needs `ninja -C build-layout` first); it is the check that
   catches behavioural regressions from upstream refactors.
2. If it prints `OK`, do it for real:
   ```sh
   packaging/update.sh 0.18.7
   ```
   It clones the tag, applies `cosmic.patch` (3-way), runs `test/run-tests.sh`
   against the new tree, moves the old tree to `src/mango-<old>`, makes the new
   one `src/mango`, regenerates the patch, bumps `pkgver`/`pkgrel=1`, recomputes
   checksums, builds the package into `packaging/out/`, and prints the install
   commands.
3. **Install (human, sudo)**, in this order because pacman refuses to upgrade
   `mangowm` while the old `mangowm-cosmic` is installed:
   ```sh
   sudo pacman -Rns mangowm-cosmic
   sudo pacman -Syu
   sudo pacman -U packaging/out/mangowm-cosmic-<ver>-1-x86_64.pkg.tar.zst
   ```
   Log out and back in. Check `pacman -Q mangowm mangowm-cosmic` shows the same
   upstream version.
4. Delete `src/mango-<old>` when satisfied. Rebuild the local test build:
   `rm -rf build-layout && meson setup build-layout src/mango && ninja -C build-layout`.

Optional smoke test before installing: `test/run-nested.sh` (ALT is the
modifier there; quit with ALT+SHIFT+e).

### Exit codes of `update.sh`

| Code | Meaning | What to do |
|---|---|---|
| 0 | done (or `--check` passed) | continue |
| 2 | **patch does not apply cleanly**; conflicting files are listed and the tree is kept | resolve conflicts, see below |
| 3 | tests failed against the new tree | see below |
| 4 | package build failed; log path printed | see below |

### Exit 2: resolving conflicts

The tree is left at the path printed (`/tmp/mangowm-cosmic-update.*/new`) with
`<<<<<<<` markers in the listed files. Port the **intent** of each hunk. The
patch's whole intent, file by file:

* `include/mango/layout/layout.h`: add `COSMIC_DWINDLE` as the **last** enum
  entry; add `is_dwindle_layout(id)`; set `extern Layout layouts[N]` to the new
  count.
* `src/layout/arrange.c`: add the table row `{"CD", dwindle, "cosmic_dwindle",
  COSMIC_DWINDLE}` as the last entry; use `is_dwindle_layout` in the resize
  dispatch.
* **Every other layout check**: `grep -rn DWINDLE src include` and turn each
  `id == DWINDLE` / `!= DWINDLE` into `is_dwindle_layout(...)` (animation/client.c,
  input/pointer.c, manage/client.c incl. the leaf-repointing code that keeps the
  dwindle leaf attached when tabs switch, dispatch/bind.c).
* `src/dispatch/bind.c` + `bind.h`: the original `move_client` body is renamed
  `move_client_stock`; a new `move_client` routes to `cosmic_move` when the layout
  is `COSMIC_DWINDLE`. `cosmic_move` must never call `move_client` (recursion).
* `src/config/binding_parse.c`: register `cosmic_move` (direction argument).
* `src/layout/dwindle.c`: `group_start` handling in `count_block_items`,
  `get_block_path_and_ratios`, `dwindle_remove` (boundary stop + sibling
  inheritance); `dwindle()` split into `dwindle_sync_tree()` + assign (so the
  scroller can reuse the sync); the arrival hook at the top of
  `dwindle_insert_with_config` and in `dwindle_move_next_to`.
* `include/mango/layout/dwindle.h`: `group_start`, `strip_prop`, and the
  `dwindle_sync_tree` declaration.
* `COSMIC_SCROLLER` (last enum entry, last table row, `layouts[16]`), plus
  `is_tree_layout()` and `is_strip_layout(m)`: the strip-only hooks are in
  `animation/client.c`, `animation/tag.c`, `input/pointer.c`, and
  `manage/client.c` (re-layout on focus change). `bind.c` has branches in
  `set_proportion`, `switch_proportion_preset` and `center_window`; `arrange.c`
  routes `resize_tile_client` to `resize_tile_cosmic_scroller`.
* `config/parse.h` + `config/option_defs.c`: the `cosmic_scroller_literal` option
  (declaration, parse, default, clamp).
* New files (normally untouched): `dwindle_cosmic.{c,h}`, `dispatch/cosmic.c`,
  `layout/cosmic_scroller.{c,h}`. They may need small API fixes if upstream
  changed `Client`, `Monitor`, `arrange()`, the group functions or the scroller
  config fields.
* Meson globs `src/**/*.c` at **configure** time: after adding a source file run
  `meson setup --reconfigure`, or the link fails with undefined symbols.

Measured example: against **0.19.2** the patch had two conflict hunks:
`src/animation/client.c` (mechanical, one line) and `src/manage/client.c`
(upstream moved the code that repoints the dwindle leaf on tab switch; the
`is_dwindle_layout` edit has to be re-applied where it now lives). Everything
else applied. Treat 0.19.x as a small port, not a rewrite, but check the new
overview code (`src/overview/`, 0.19+) for dwindle checks too.

When resolved:
```sh
packaging/update.sh --tree /tmp/mangowm-cosmic-update.XXXX/new 0.19.2
```

### Exit 3: tests fail

Read which test. Move/edge tests exercise `dwindle_cosmic.c` only; the removal
tests cut the real code out of `src/layout/dwindle.c` between the line starting
`static DwindleNode *locked_horizontal_resize_node` and `void dwindle_assign(` (see
`test/run-tests.sh`). If upstream renamed or reordered those, fix the `awk`
markers there. If a test fails for a real reason, fix the C code, never the
expected value, unless you have re-read the cosmic-comp source and the
expectation was wrong.

### Exit 4: build fails

By then the new tree is already `src/mango`. Fix the compile error there (usually
an upstream API change), run `test/run-tests.sh`, `packaging/refresh-patch.sh`,
then `packaging/update.sh --rebuild` (this will give `pkgrel=2`, which is fine).

## Rules for agents

* Never run `sudo`, never install packages, never edit `~/.config/mango` for
  update work. Print the commands for the human.
* `cosmic.patch` and the checksums are **generated**. Change code in `src/mango`,
  then `packaging/refresh-patch.sh`. Do not hand-edit them.
* One `src/mango` at a time: it is the working tree and its uncommitted changes
  *are* the patch. Never `git checkout`/`reset`/`stash` there without copying it
  first; use `packaging/update.sh`, which keeps the old tree as `src/mango-<old>`.
* Do not put `cosmic_dwindle` or `cosmic_move` into `~/.config/mango/config.conf`:
  stock Mango rejects them. They belong in `cosmic.conf` only.
* Report what you could not verify. Nothing here has ever been run against a real
  Wayland session by an agent; only the human can confirm live behaviour.

## Rollback

* Pick **Mango** (stock) at login: always available.
* Older COSMIC build: `update.sh` deletes the previous `.pkg.tar.zst` from
  `packaging/out/`. Copy it elsewhere before updating if you want a rollback file.
  Otherwise rebuild the old version from its upstream tag plus the old
  `cosmic.patch` (keep a copy of that patch too).

## Facts about the tooling

* `packaging/lib.sh` has the shared helpers; `refresh-patch.sh` is
  `write_patch` + `rewrite_sums`; `update.sh` is the full flow.
* The patch is `git diff HEAD` of `src/mango` (new files made visible with
  `git add -N`), so it is relative to the upstream tag the tree is checked out at.
* Tools needed: `git curl python3 gcc meson ninja makepkg bsdtar` and the Mango
  build deps. `--check` only needs `git curl python3 gcc`.
* `update.sh` was exercised against real upstream tags: `--check` on 0.19.2 and
  0.18.5 (both report conflicts correctly), and the whole flow including the
  package build in a scratch copy of the project.
