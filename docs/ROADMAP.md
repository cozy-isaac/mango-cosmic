# Roadmap and status

Updated: 2026-12-24, at `0.19.19-10` (Mango 0.19.19), which the maintainer uses with two
displays. Mango version updates: `docs/UPDATE-STATUS.md`.

**Real session** = the maintainer used it on a real desktop. **Headless** = the real
compositor code, driven by `test/run-live.sh` without a real display or mouse. Everything
below also passes the headless tests, except the stock-Mango script.

## Done

| Item | Checked in a real session |
|---|---|
| `cosmic_dwindle`: COSMIC moves through the ordinary `move_client` bind | yes |
| `cosmic_scroller`: a strip of COSMIC trees, list-like moves between columns, width presets, resizing (`cosmic_scroller_literal` for plain COSMIC rules) | yes |
| Moves to another display join the top-level group at the near edge | yes |
| Tab groups: `cosmic_toggle_stack`, moving tabs in and out, `focusdir` through tabs, new windows open as tabs | yes |
| Group selection: `Super+[` / `Super+]`, moving a whole group, merging it into tabs that remember their layout | yes, though not every case |
| Move mode, keyboard: starts after a first real move, group outlines, tab groups move as one | yes |
| Dragging with the mouse: split, tabs, between windows, beside a whole group, between displays | yes |
| Move mode and dragging in `cosmic_scroller`, with the strip zoomed out | yes |
| Move mode: floating windows fade, fullscreen windows become tiles | not specifically |
| Settings for all of move mode (`cosmic_move_mode_*`) | defaults only |
| Package beside stock Mango, with its own login entry and config | yes |
| Update tools: `update.sh`, `refresh-patch.sh`, `setup-src.sh` | used for the 0.19.19 update; `setup-src.sh` from a fresh clone |
| `scripts/move-dir.sh`: approximate COSMIC moves for *stock* Mango's scroller | yes |

## Next

None of this is urgent.

1. When Arch ships a newer `mangowm`, port again (`packaging/update.sh --check <ver>`;
   see UPDATING.md).
2. For `cosmic_scroller`: trackpad swipes, keeping a fullscreen window inside the strip,
   and a vertical version.
3. COSMIC-style moves for floating, fullscreen and maximized windows. The maintainer has
   not missed them in daily use.
4. A line under tabs that contain a group (put off by the maintainer).

## Open questions

* **Upstream interest.** The maintainer posted a feature request on Mango's Discord and
  may ask again; no reply as of 2026-12-23. If Mango wants this, it should become a
  pull request, and this package would go away.

Settled, but easy to revisit:

* **Windows arriving from another display** join the top-level group flat. COSMIC wraps
  the whole layout instead: one change in `dwindle_cosmic_insert_edge`.
* **New windows in `cosmic_dwindle`** open in flat rows, as in Mango. COSMIC nests pairs.
* **`cosmic_scroller`** moves columns like a list, and a new window is a column beside
  the focused one.

## Known gaps

* The COSMIC moves skip floating, fullscreen and maximized windows.
* A group selected with `Super+[` cannot be closed as a whole.
* Move mode does not show subsurfaces that a window creates while the mode is up.
* The expected results in the tests come from reading cosmic-comp's code, not from
  running it.
* The headless tests cannot judge how things feel: animations are off unless the config turns
  them on, and the mouse is virtual.
* Each build deletes the previous package from `packaging/out/`. Copy it first if you want
  a way back.
