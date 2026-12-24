# Roadmap and status

Updated: 2026-12-23, at `0.19.19-8` (Mango 0.19.19). `0.19.19-6` was tried in a real
session: dragging works well, apart from a leftover drop highlight that `-7` fixes. `-7`
and `-8` (dropping beside a group and between its windows) have only been tested
headless. Mango version updates: `docs/UPDATE-STATUS.md`.

Legend: **live (maintainer)** = the maintainer ran it in a real session; **live (headless)** =
the real compositor code driven by `test/run-live.sh` (isolated, no real
display/pointer); **tests** = unit tests only; **unverified** = never run.

## Done

| Item | State |
|---|---|
| Scroller move script for *stock* Mango (`scripts/move-dir.sh`), approximate | live (maintainer) |
| `cosmic_dwindle` layout, COSMIC move through the ordinary `move_client` bind | live (maintainer): "almost perfectly" |
| Tab-stack moves (reorder, move out at the end/Up/Down, join a stack) | live (maintainer, `-2`) + live (headless) in both layouts |
| Window crossing to another display joins the top-level group at the edge | live (headless) in both layouts. **The `-3` fix was incomplete** (see DESIGN.md); fixed in `-4` |
| Group boundaries in `dwindle_remove` / insert helpers (`group_start`) | tests |
| **`cosmic_scroller` layout**: strip of COSMIC trees, scrolling/centering, new column beside focus, COSMIC moves with list-like strip rules, tab stacks, width presets, `resizewin`/mouse resize, config flag `cosmic_scroller_literal` | live (headless); not on a real display |
| Packaging beside stock (`mango-cosmic`, own login entry, own config) | verified (builds, parses real config, no file overlap, live suite passes against the packaged binary) |
| `update.sh`, `refresh-patch.sh`, `--check`, `--rebuild` | verified against real tags and a scratch full flow |
| Headless live test harness (`test/headless.sh`, `test/mm`, `test/live-*.sh`) | in use |
| Docs | this folder |

## Built, awaiting the maintainer's live check (all headless-tested)

| Feature | Notes |
|---|---|
| `focusdir` steps through tabs of a focused stack | `cosmic_focus_stack_tab` |
| `Super+T` `cosmic_toggle_stack` (one-window stacks), `R(T(a),b)` tab-out fix | `Client.group_solo`; maintainer confirmed `Super+T` live |
| New windows open as a tab right of the focused tab; drops land after the target tab | `cosmic_autojoin_new_client`, `client_group_join_after` |
| Group selection: `Super+[` parent, `Super+]` child, outline, whole-group moves, move to another display | no closing a selected group (out of scope) |
| Remembered tab shape: `Super+T` on a selected group merges it, adjacency-based tab moves, untab restores, sizes reset per group (own axis only) | DESIGN.md "Remembered shape"; `-14` |
| Fix: a moved group nests instead of melting into a same-direction neighbour | `-15` |
| **Move mode, first version (`-22`)**: hold Super+Shift (150 ms delay, 150 ms linger): the active display's windows shrink onto translucent tiles, animated; windows glide into the new layout on each move (live preview); accent on the active window, brighter active tile; off inside a tab group; `cosmic_dwindle` only; off switch `cosmic_move_mode_enable=0`. Owner: "working well". See DESIGN.md "Move mode" | live (maintainer, `-21`/`-22`) + headless |
| **Move mode feedback (`0.19.19-3`)**: starts after a first real move (arrow up, keys held 120 ms more, `cosmic_move_mode_delay`) or at once on the second; returns when the window leaves a tab group; tab bars shrink with their window; a selected group is one tile with one outline (also outside move mode); works for a selected tab group | headless + screenshots |
| **Move mode (`0.19.19-4`)**: floating windows fade; fullscreen windows become tiles; settings (`cosmic_move_mode_*`) | headless + screenshots |
| **Dragging with the mouse (`0.19.19-6`)**: move mode view, edge = split, middle = tabs, tab groups stay whole, other displays | headless (virtual mouse) + screenshots |
| **Drop zones of groups (`0.19.19-8`)**: along a group's edge = beside the whole group, between two windows = joins the row | headless (virtual mouse) + screenshots |
| `cosmic_scroller` on a real display | animations, pointer focus, multi-monitor, clipping still unchecked |

## Next

The working notes for the move-mode items are in DESIGN.md ("Agreed design, not
built yet").

1. **Move mode in `cosmic_scroller`**, keys and mouse.
2. **`cosmic_scroller` on a real display** (animations, pointer focus, multi-monitor,
   clipping): still unchecked by the maintainer.
3. **Group-aware moves for floating/fullscreen/maximized windows**: the maintainer has not
   hit this gap in daily use, so low priority.
4. **`cosmic_vertical_scroller`**, drag-and-drop between columns, trackpad swipes for
   the strip, and keeping a fullscreen window inside the strip.
5. **Bottom-line indicator** under internally grouped tabs (deferred by the maintainer).
6. When Arch ships a newer `mangowm`, port again (`packaging/update.sh --check <ver>`;
   see UPDATING.md).

## Open questions

* **Upstream interest.** The maintainer posted a feature request on Mango's Discord. If
  maintainers want it, the work should become a PR against master (the patch is
  now ~20 files, mostly self-contained), and this package would go away. No reply as of
  2026-12-23 (the thread got lost in a channel reorganisation); the maintainer may re-ask, not
  a priority.
* **Edge insertion** flat (current) or COSMIC-literal wrap: one line in
  `dwindle_cosmic_insert_edge`.
* **New windows in `cosmic_dwindle`**: Mango opens flat rows, COSMIC nested pairs.
  Settled 2026-12-23: keep Mango's flat rows.
* **`cosmic_scroller` defaults**: list-like strip (default) vs literal; new window
  as a column beside focus. Both settled with the maintainer; revisit after real use.
* **Binds that set a layout**: none exist; the session sets `cosmic_dwindle` on every
  tag. Add `bind=...,setlayout,cosmic_scroller` to `~/.config/mango/cosmic.conf`
  (copy of `/usr/share/mangowm-cosmic/cosmic.conf`, keep its two lines). `SUPER+n`
  (`switch_layout`) cycles through all layouts including both new ones.

## Known gaps

* Fullscreen/maximized/floating windows are not moved by the COSMIC logic.
* `layout-menu.sh` in the maintainer's config reads `config.conf` directly and will not
  list the new layouts.
* Previous package files are removed on rebuild; there is no rollback copy unless
  you keep one.
* The headless live tests have no pointer, and animations are off unless the config
  turns them on (`test/headless.conf` has them off).
* Move mode: new subsurfaces created while it is up are not mirrored; `cosmic_dwindle` only.
