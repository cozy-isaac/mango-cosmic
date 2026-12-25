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
   pacman -Si mangowm | grep '^Version'      # e.g. 0.19.20-1 -> use 0.19.20
   grep '^pkgver' packaging/mangowm-cosmic/PKGBUILD   # what we are on now
   ```
1. **Dry run** (changes nothing in the project, needs network):
   ```sh
   packaging/update.sh --check 0.19.20
   ```
   `--check` applies the patch and runs the unit tests; it does **not** compile. After a
   real update also run `test/run-live.sh` (rebuild `build-layout` first, step 4); it is
   the check that catches behavioural regressions from upstream refactors.
2. If it prints `OK`, do it for real:
   ```sh
   packaging/update.sh 0.19.20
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
5. Update the version in `README.md` and the notes in `docs/UPDATE-STATUS.md`, then commit.
   Releases are tagged `v<pkgver>-<pkgrel>`, with the package attached on GitHub.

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

* `include/mango/layout/layout.h`: add `COSMIC_DWINDLE` and `COSMIC_SCROLLER` as the
  **last** enum entries, in that order; add `is_dwindle_layout(id)`; set
  `extern Layout layouts[N]` to the new count.
* `src/layout/arrange.c`: add the table rows `CD` (`cosmic_dwindle`) and `CS`
  (`cosmic_scroller`) as the last entries, in the enum's order; use
  `is_dwindle_layout` in the resize dispatch.
* **Every other layout check**: `grep -rn DWINDLE src include` and turn each
  `id == DWINDLE` / `!= DWINDLE` into `is_dwindle_layout(...)` (animation/client.c,
  manage/drag_drop.c, manage/client.c incl. the leaf-repointing code that keeps the
  dwindle leaf attached when tabs switch, dispatch/bind.c).
* `src/dispatch/bind.c` + `bind.h`: the original `move_client` body is renamed
  `move_client_stock`; a new `move_client` routes to `cosmic_move` when the layout
  is `COSMIC_DWINDLE` or `COSMIC_SCROLLER`. `focus_direction` first steps through tabs.
  `cosmic_move` must never call `move_client` (recursion).
* `src/config/binding_parse.c`: register `cosmic_move` (direction argument),
  `cosmic_toggle_stack`, `cosmic_select_parent`, `cosmic_select_child`, `cosmic_move_mode`.
* `src/layout/dwindle.c`: `group_start` handling in `count_block_items`,
  `get_block_path_and_ratios`, `dwindle_remove` (boundary stop + sibling
  inheritance); `dwindle()` split into `dwindle_sync_tree()` + assign (so the
  scroller can reuse the sync); the arrival hook at the top of
  `dwindle_insert_with_config` and in `dwindle_move_next_to`.
* `include/mango/layout/dwindle.h`: `group_start`, `strip_prop`, and the
  `dwindle_sync_tree` declaration.
* For `COSMIC_SCROLLER`: `is_tree_layout()` and `is_strip_layout(m)`. The strip-only hooks
  are in `animation/client.c`, `animation/tag.c`, `input/pointer.c`, and
  `manage/client.c` (re-layout on focus change). `bind.c` has branches in
  `set_proportion`, `switch_proportion_preset` and `center_window`; `arrange.c`
  routes `resize_tile_client` to `resize_tile_cosmic_scroller`.
* `config/parse.h` + `config/option_defs.c`: the `cosmic_scroller_literal` and
  `cosmic_move_mode_*` options (declaration, parse, default, clamp).
* **Move mode hooks**: `input/keyboard.c` (modifiers and key events), `layout/arrange.c` and
  `manage/client.c` (refresh, a window going away), `animation/client.c` (hidden and
  faded windows, border colour), `manage/drag_drop.c` (preview and drop go through
  `cosmic_drop_at`), `ipc/ipc.c` (fields for the tests).
* **Tab groups**: `manage/client.c` keeps the remembered shape in step with the tab chain
  and opens new windows as tabs; fields in `manage/client.h`.
* New files (normally untouched): `dispatch/cosmic.c`, `layout/dwindle_cosmic.{c,h}`,
  `layout/cosmic_scroller.{c,h}`, `layout/tab_shape.{c,h}`, `manage/move_mode.{c,h}`.
  They may need small API fixes if upstream
  changed `Client`, `Monitor`, `arrange()`, the group functions or the scroller
  config fields.
* Meson globs `src/**/*.c` at **configure** time: after adding a source file run
  `meson setup --reconfigure`, or the link fails with undefined symbols.

Measured example: 0.19.9 to 0.19.19 had two conflicts, in `src/animation/client.c` and
`src/dispatch/bind.c`, both small. How each past conflict was resolved is in
`docs/UPDATE-STATUS.md`. Compile the resolved tree before the next step.

When resolved:
```sh
packaging/update.sh --tree /tmp/mangowm-cosmic-update.XXXX/new 0.19.20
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
* Do not put any `cosmic_*` layout, bind or setting into `~/.config/mango/config.conf`:
  stock Mango rejects them. They belong in `~/.config/mango/cosmic.conf`.
* Report what you could not verify. Agents only test headless; only the human can confirm
  behaviour in a real session.

## Rollback

* Pick **Mango** (stock) at login: always available.
* Older COSMIC build: published versions are on the repository's GitHub releases page. For
  any other build, copy the `.pkg.tar.zst` out of `packaging/out/` before you build
  again, because the scripts delete it.
* An older build only installs next to the exact `mangowm` version it was made for.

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
