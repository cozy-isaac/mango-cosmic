# Update status: 0.19.9 -> 0.19.19 — COMPLETE (2026-12-23)

| Step | State |
|---|---|
| Rollback backup (0.19.9-23 package, patch, PKGBUILD) | done: `~/mango-cosmic-backup/0.19.9-23/` |
| Patch ported, compiled without warnings, unit tests + `test/run-live.sh` | done, all passed (headless, against the pre-upgrade libraries) |
| `cosmic.conf` and `~/.config/mango/config.conf` pass `mango -p` | done |
| Package: `packaging/out/mangowm-cosmic-0.19.19-1-x86_64.pkg.tar.zst` | done |
| Install: `-Rns mangowm-cosmic`, `-Syu`, `-U` the package, reboot | done (by the maintainer); session runs, no missing libraries |
| Live check in a real session (also group outlines, new since the installed -22) | done (maintainer, 2026-12-23: looks good; has feedback to give later) |
| Rebuild `build-layout`, rerun all live tests on the upgraded libraries, update `docs/ROADMAP.md` | done, all passed |
| Delete `src/mango-0.19.9` | done (2026-12-23) |

`-Syu` was first blocked by the unused leftovers `wlroots0.17/0.18/0.19` (they need
the old `libdisplay-info`); removing them with `pacman -Rs` fixed it.

If it fails after the upgrade with a library error: `packaging/update.sh --rebuild`.

Conflicts resolved:

* `src/animation/client.c`, `resize()`: kept upstream's new border-width block
  and our `is_strip_layout(c->mon)` condition after it.
* `src/dispatch/bind.c`, `focus_direction()`: kept our tab-stepping block, then
  upstream's condition with its new `!isoverview` check.

---

# Previous update: 0.18.6 -> 0.19.9 — COMPLETE (2026-12-04)

Written 2026-12-04. **To resume, tell the assistant: "continue the mango-cosmic
update; read docs/UPDATE-STATUS.md".** The generic runbook is `docs/UPDATING.md`.

## Where we are

| Step | State |
|---|---|
| Rollback backup (`mangowm-cosmic-0.18.6-4` package + old `cosmic.patch`) | done: `~/mango-cosmic-backup/` |
| Patch ported to 0.19.6, then to **0.19.9** (Arch `extra` moved on while we worked) | done |
| `src/mango` is the patched 0.19.9 tree; `PKGBUILD` is `pkgver=0.19.9`, `pkgrel=1` | done |
| Unit tests (61 + 4) and a full compile, no warnings | pass |
| Package built: `packaging/out/mangowm-cosmic-0.19.9-1-x86_64.pkg.tar.zst` | done |
| `mangowm 0.19.9-1` installed, old `mangowm-cosmic` removed | done (by the maintainer) |
| `sudo pacman -U` the 0.19.9 package (`pacman -Q` shows both at 0.19.9-1) | done (by the maintainer) |
| Live check in a real COSMIC session | done (maintainer, 2026-12-04: all works) |
| Delete `src/mango-0.18.6` and `src/mango-0.19.6`; rebuild `build-layout`; `test/run-live.sh` | done, all passed |
| Update `docs/ROADMAP.md` header | done |

Until the package is installed, log in with the stock **Mango** entry; it works.

## Next actions

None: the update is finished and installed. If Arch ships a newer `mangowm`, start
over with `packaging/update.sh --check <ver>`: the package needs the exact version.
Current feature work is tracked in `docs/ROADMAP.md`.

## What changed in the port (for the next one)

Upstream changes that touched the patch, and how each was resolved:

* **`src/animation/client.c`** (0.19.6): variable renamed `cur_layout` -> `layout`
  in `client_drop_zone`; use `is_dwindle_layout(layout->id)`.
* **`src/manage/client.c`** (0.19.6): upstream removed the tab-switch block that
  repointed dwindle/scroller leaves. It now uses the generic
  `dwindle_replace_client_in_tag` / `scroller_replace_client_in_tag`, which work
  on every tag and are not layout-gated, so COSMIC dwindle and `cosmic_scroller`
  (both use `dwindle_root`) are covered. The old block was **dropped**, not ported.
* **`src/layout/cosmic_scroller.c`** (0.19.6, found only at compile time):
  upstream deleted the `dwindle_smart_resize` option, so the two
  `if (config.dwindle_smart_resize && ...) ox/oy = -...` blocks were removed. The
  old default was 0, so behaviour is unchanged.
* **`test/run-tests.sh`** (0.19.6): the `awk` start marker is now
  `locked_horizontal_resize_node` (was `locked_horizontal_node`).
* **`src/input/pointer.c` -> `src/manage/drag_drop.c`** (0.19.9):
  `pointer_place_drag_tile_on` and `find_closest_tiled_client` moved. The
  `is_dwindle_layout(layout->id)` edit now lives in `drag_drop.c`; the stale copy
  in `pointer.c` was dropped.
* Nothing under `src/overview/` or `src/workspace_overview/` needed porting, and
  upstream added no other layout checks between 0.19.6 and 0.19.9.

Lesson: `update.sh --check` only reports apply conflicts. Compile errors
(like the removed option) appear only when you build; compile the resolved tree
before running `update.sh --tree`.
