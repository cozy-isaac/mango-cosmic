# Design

## Vocabulary

* **R(...)** a row (items side by side), **C(...)** a column (items stacked),
  as in tests and these docs. cosmic-comp calls a row `Orientation::Vertical` and
  a column `Orientation::Horizontal`; mixing these up is the easiest mistake here.
* Mango's `DwindleNode` is **binary**: `split_h = true` means first/second sit
  side by side. cosmic-comp groups are **n-ary**.

## The mapping: group = block

A **block** is a maximal run of same-direction splits, and its **items** (leaves,
or subtrees of the other direction) are the children of one COSMIC group. Mango's
`dwindle_manual_split=1` already keeps each block evenly sized (1/N), which is the
same model.

COSMIC never merges a group into a parent with the same orientation (it only
removes one-child groups, `update_positions`, `tiling/mod.rs:3015`). A fork
(rule 4 below) therefore creates a *nested same-direction group*, which a plain
binary tree cannot tell apart from a flat row. We add one bit to `DwindleNode`:

* `group_start`: "this split begins its own group even though its parent splits
  the same way". Block extraction stops at it. Stock code never sets or reads it,
  so stock `dwindle` behaves exactly as before.

Everything is done by flattening the affected block to an array of
(item, share), applying the COSMIC rule, and writing the block back as a chain of
binary splits that keeps each item's share (`blk_rebuild`). The block's top split
object is reused, so pointers above it stay valid.

## The move (`src/layout/dwindle_cosmic.c`, `dwindle_cosmic_move`)

Port of `TilingLayout::move_current_node` (`tiling/mod.rs:1509`). Starting at the
focused leaf, walk up through blocks:

1. Block axis is **perpendicular** to the move: detach the node, wrap the block
   with the node on the side we move toward (the "pop out").
2. Axis matches, but we walked up (node is not a direct item): insert the node
   into this block beside the subtree we came out of.
3. Axis matches, direct item, neighbour exists:
   * block has exactly 2 items and the neighbour is a tab stack and the node is
     not: join the stack (`CM_JOIN_STACK`; the caller does the tab join)
   * exactly 2 items and the neighbour is a group: enter it (front/end if its
     axis matches the move, else its middle; odd count forks the middle item)
   * exactly 2 items: swap (each keeps its size)
   * otherwise: fork the node and its neighbour into a new nested group
4. End of block: continue with the enclosing block.
5. Root: `CM_FURTHER`; the caller hands off to the existing monitor jump.

Sizes follow COSMIC's `add_window` / `remove_window`: a newcomer gets 1/(n+1),
the rest scale proportionally; removal scales the rest up proportionally.

## Tab groups ("stacks")

Mango groups are flat tab chains in one tile; the **focused member is the leaf's
client**, the others are parked. `client_replace` repoints the leaf when tabs
switch, so tabs never change the tree. `src/dispatch/cosmic.c` ports the stack
part of COSMIC's `handle_move`: Left/Right reorder tabs; at the end of the chain,
or on Up/Down, the tab leaves the stack and sits beside it
(`dwindle_cosmic_split_out`).

## Layout and dispatch routing

* New layouts, appended last so existing indexes in IPC do not shift:
  `cosmic_dwindle` (`CD`, `COSMIC_DWINDLE`) and `cosmic_scroller` (`CS`,
  `COSMIC_SCROLLER`). They share the per-tag tree (`dwindle_root[tag]`) with
  stock `dwindle`, so switching a tag between them keeps its windows.
* Predicates in `layout.h`: `is_dwindle_layout()` (dwindle, cosmic_dwindle: split
  borders, split direction, drop) and `is_tree_layout()` (those plus
  cosmic_scroller: everything that keeps windows in the tree: leaf repointing on
  tab switch, exchange, move to monitor). `is_strip_layout(m)` in `monitor.c` is
  "scroller or cosmic_scroller" and is used only for the behaviours that make a
  strip work: re-layout on focus change, clipping columns that scroll off the
  monitor, pointer-focus lock on offscreen columns, animation rule. We
  deliberately did **not** make `is_scroller_layout()` true for it: that function
  also gates fullscreen sizing and `ScrollerStackNode` code.
* `move_client` is now a thin router: in `COSMIC_DWINDLE` / `COSMIC_SCROLLER` it
  calls `cosmic_move`, otherwise `move_client_stock` (the original body). That is why configs need no
  changes. `cosmic_move,<dir>` also exists as an explicit dispatch; outside
  these two layouts it is the stock move. Never make `cosmic_move` call
  `move_client` (infinite recursion); it calls `move_client_stock`.

## Moving to another display

On `CM_FURTHER` `cosmic_move` sets a one-shot hint
(`cosmic_enter_client`/`cosmic_enter_dir`), then does the stock monitor jump.
`dwindle_cosmic_arrive` places the window at the near edge of the destination's
top-level group with an equal share (`R(a,R(b,c))` + d from the left gives
`R(d,a,R(b,c))`); if the root runs perpendicular to the move the root is wrapped
(`R(d,C(...))`). On a strip, Up/Down arrivals become a new column at the end. The
hint is only set when the destination tag is a cosmic layout.

Two code paths insert the window, and **both** must honour the hint: when the
stock jump arranges the destination, `dwindle_sync_tree` consumes it; when there
is a window in that direction, Mango calls `dwindle_move_next_to` (which splits
that window) and we intercept there. The first fix (package -3) only covered the
first path and so did nothing in the common case; it was caught by the headless
live test (`test/live-arrival.sh`), which now guards both.

## `dwindle.c` changes (all no-ops while `group_start` is false)

* `count_block_items`, `get_block_path_and_ratios`, `dwindle_remove` stop at group
  boundaries, so closing/opening a window rescales only its own group.
* `dwindle_remove`: the lifted sibling inherits `group_start` if it continues the
  removed split's group, and gets it if it was its own group that would otherwise
  merge into a same-direction grandparent. (A first version missed the inheritance
  half; `test/test_remove.c` caught it.)

## cosmic_scroller

Mango's scroller is two-level (columns of stacks), which cannot hold COSMIC's
nested groups, so this is a new layout on the dwindle tree instead of an edit of
`scroll.c`:

* The **root row is the strip**; its items are the columns. Each item is any COSMIC
  subtree (a window, a column `C(...)`, a tab stack, nested pairs). A root that is
  not a row is a strip of one item.
* Per-item state lives on the item's `DwindleNode`: `strip_prop` (width as a
  fraction of the screen, 0 = tag default) and `container_x/container_w` (x and
  width of the last layout pass; `container_w == 0` means not laid out yet).
  Because block rebuilds reuse the top node and collapse/wrap copy these fields,
  a column keeps its width and place across edits.
* `cosmic_scroller()` (`src/layout/cosmic_scroller.c`) ports the focus-follow,
  centering and overspread logic of `scroller()` onto strip items, then lays each
  item out with `dwindle_assign`. Fullscreen/maximized windows are handled like in
  `dwindle` (not like the stock scroller, which keeps them in the strip).
* New windows: `dwindle_sync_tree(m, strip=true)` inserts a new column right after
  the focused column; windows that appear together keep their order.
* Width: `set_proportion`, `switch_proportion_preset` and the centre bind have a
  branch for it (`cosmic_scroller_*` helpers); `resizewin` / mouse drag change the
  column's `strip_prop`, or tree ratios when the pointer is inside a nested split.

**Strip-level rules** (`CosmicOps.strip`, config `cosmic_scroller_literal`, default
0). Inside a column the COSMIC rules apply unchanged. Between columns, COSMIC's
"exactly two children" conditions would fork columns into side-by-side pairs once
there are 3+, and Up/Down would wrap the entire strip. In the default **list-like**
mode:
* Left/Right treats the strip as a group of two however long it is: swap with the
  neighbour, enter a multi-window column (middle), or join a tab stack; never fork.
* groups created at strip level stay flat: a window expelled from a column (or a
  tab leaving a stack sideways) becomes its own column.
* Up/Down on a lone column stacks it onto the neighbouring column (left first),
  on top for Up, bottom for Down. With exactly two columns this equals COSMIC's
  wrap. On a column of several windows, at its end, it hands off to the monitor
  logic (`CM_FURTHER`).
With `cosmic_scroller_literal=1` the strip is an ordinary row: the plain COSMIC
rules apply (forks, wrapping the strip).

Known gaps: vertical variant, trackpad swipe
gestures, the stock `scroller_stack`/`exchange` family (a no-op here), and keeping
a fullscreen window inside the strip.

## Deviations from COSMIC (deliberate or known)

1. **Edge insertion is flat**, per the maintainer's request. cosmic-comp's
   `map_to_tree` wraps the whole root in a new group (newcomer gets half the
   display): `R(d,R(a,R(b,c)))`. Changing `dwindle_cosmic_insert_edge` to always
   `tree_wrap` gives the literal behaviour.
2. cosmic-comp's `add_window(idx)` puts the new equal-size slot at the neighbour's
   index even on Right/Down, one place off from where the window lands (looks like
   an off-by-one). We put the share where the window actually lands.
3. **New windows**: Mango's manual split builds *flat* rows; COSMIC tends to
   produce nested pairs. Moves on a flat row of 3+ therefore fork more often than
   a COSMIC user would see. Not changed.
4. **Drags** do not widen the gaps between windows under the pointer, and the zones of a
   group show after a short wait (see "Move mode").
5. **Not ported**: moves of floating, fullscreen and maximized windows (refused).

## Verification status

* `test/run-tests.sh`: unit tests under ASan/UBSan. Moves, strips, edges, selection and drop
  zones in `test_cosmic_move.c`, tab shapes in `test_tab_shape.c`, the real
  `dwindle_remove` in `test_remove.c`. The move **expected results were derived by reading
  the Rust code**, not by running cosmic-comp, so a misreading would pass the tests.
* `test/run-live.sh`: the real compositor code, headless and isolated, with real windows,
  up to two displays and a virtual mouse. It covers both layouts: moves, tabs, selection, move
  mode, dragging and the zoomed strip.
* In a real session: the maintainer uses both layouts, with two displays of different
  size, by keyboard and mouse. ROADMAP.md lists what was checked.

## Scroller (stock Mango, no patch): `scripts/move-dir.sh`

Mango's scroller has only two levels (columns of stacks), so COSMIC's rules cannot
be exact there; this script is an **approximation**, installed as
`~/.config/mango/scripts/move-dir.sh` with the four `SUPER+SHIFT+arrow` binds
pointing at it (`scripts/scroller.conf.snippet`). In `S` (and mirrored in `VS`):
Left/Right expel from a column, or consume into the neighbouring column when
alone, or jump monitors at the edge; Up/Down exchange within the column. Other
layouts fall through to `move_client`, which in `cosmic_dwindle` is the COSMIC
move. For the exact rules on a scrolling strip, use `cosmic_scroller` (above).
Gotcha that cost an afternoon: `mmsg get all-clients` returns `{"clients":[...]}`,
not an array.

## Facts about Mango worth remembering (noted on 0.18.6)

* Key binds: modifiers are a bitmask, so `SUPER+CTRL+SHIFT` and
  `SUPER+SHIFT+CTRL` are the same chord; only the first matching bind runs;
  the config parser **does** warn (`conflict_check.c`).
* A nested `mango` inside your session never sees `SUPER` chords (the outer
  compositor eats them), hence ALT in `test/nested.conf`.
* `tag_rule` lines apply in order, later ones override earlier ones.
* `source=` and `source_optional=` exist in config files.
* Stock Mango rejects unknown dispatches and layout names at parse time, so the
  COSMIC session uses its own config file (`cosmic.conf`) and `config.conf` must
  never mention `cosmic_dwindle`.

## Remembered shape of a tab stack (`src/layout/tab_shape.c`)

`Super+T` on a **selected group** turns it into one tab stack. The stack is still
the flat chain of tabs described above; what is new is a **remembered shape**:
a tree (`TsNode`) over the same windows that records how they were grouped, so
untabbing can put the layout back. Every member points at the same root
(`Client.tab_shape`).

* Groups are `R`, `C` or `T` (an inner tab stack). The root is a `T` that also
  remembers the orientation of the selected group (`orient`). Group shares are
  kept; once a group's membership changes they fall back to equal shares (per
  group).
* **Display is flat**: every window is its own tab, in tree order. Nothing in
  the tab bar shows the grouping.
* **Selection** never lands on the hidden structure: a stack is one leaf, so
  `Super+[` from a stack goes stack -> the group around it.
* **Moving a tab** (`ts_move`, Left/Right) changes the visible order by exactly
  one step; the window's groups follow adjacency:
  * it stays in a group while it is next to another member of it (at an end it
    stays inside),
  * it leaves a group when it is no longer next to a member,
  * it enters a group when it lands between two of its members,
  * a group left with one window dissolves, and groups are never created by a
    move. At the very end of the stack the move pops the tab out beside the
    whole stack, as it always did. Up/Down pop out too.
* **New windows** (auto-join and drops) go right after the focused tab. If the
  focused tab is the last one of its inner group, the newcomer goes one level up
  instead (`ts_insert`, `level_up`).
* **Untab** (`Super+T` on the stack): the remembered layout replaces the stack's
  leaf. Inner stacks come back as stacks and remember their own shape again.
  A stack without a shape (made by `groupjoin` or a drag) unstacks as before.
* Merging a selection that contains stacks keeps them as inner stacks; they keep
  the shape they already had (nested inside the new one).

Maintenance: `client_group_detach`, `client_group_replace` and
`client_group_join_at` keep the shape in step with the chain. Invariant: the
shape's leaves in order are exactly the chain's tabs in order.

## Move mode (`src/manage/move_mode.c`)

It starts after a first real move, once the arrow is up and Super+Shift stay down for
`cosmic_move_mode_delay` (120 ms, so a quick tap does not flash it), or at once with a
second real move in the same hold. Holding the keys alone does nothing. It ends 150 ms after they are let go. It shrinks the
windows of the **active display** onto translucent tiles so you can see where a move
will land. It works in `cosmic_dwindle` and `cosmic_scroller` (differences: "In
`cosmic_scroller`" below); off while the focused window is in a tab group
(it comes back when a move takes the window out), unless the whole tab group is
selected (`Super+[`), which moves like a window. Options and hooks:

* Switch: `cosmic_move_mode_enable=0` in a config file turns the whole feature off
  (default 1). Manual bind: `cosmic_move_mode,on|off|toggle`; tests
  use `hold|release` and `keydown|keyup` in place of Super+Shift and the arrow. (Before 0.19.19-2 the argument was never
  parsed and every call toggled.)
* Trigger: `handle_keyboard_modifiers` calls `move_mode_modifiers(keyboard_hard_modifiers())`;
  it only records that the keys are held (`mm.want`). `cosmic_move` calls
  `move_mode_moved()` when the layout changed or the window changed monitor; that counts
  the move. `grace_update` runs on moves and on every key event (`move_mode_key`): the
  move may arrive after the arrow's release, because the maintainer's bind runs a script.
  When the rule above is met, `mm.armed` is set and the view shows. `armed` lasts until the keys are let go, so the view can
  leave (tab group) and return. Timers: grace, linger, 16 ms tick, post-mode settle.
* Refresh: `arrange.c` and `client_focus` call `move_mode_refresh(m)`; cards are kept
  and retargeted, not rebuilt. `handle_client_unmap` calls `move_mode_client_gone`.

### How it is drawn

* One tree in `LyrFloat` with two children: **tiles below, windows above**. (Tiles
  used to sit next to their own window, so a later tile painted over a gliding one.)
* Tile = the window's slot (`c->geom`), snaps to the new layout. Window = a mirror
  that glides there (own tween: `config.animations`, `animation_duration_move`,
  ease-out cubic; enter 160 ms, exit 120 ms). The active window gets an accent
  border, its tile is brighter. Default colours: Everforest foreground
  `d3c6aa` at alpha 0.14 / 0.30 for tiles; the accent follows the user's `focus_color`.
* **Tab bars**: a slot is the window plus the bar above it, scaled together. The real
  bars are parked in `mm.park`, a disabled tree that is never destroyed (a bar that is
  itself disabled stops redrawing its text), and `card_bar_layout` copies them. Text
  comes from the bar's own `mango_text_buffer`: the scene drops `scene_buffer->buffer`
  once it is uploaded.
* **Selected tab group** (one leaf, `mm.tabgrp`): treated as a normal window on the move,
  accent around the shrunken bar and window. The selection outline on the slot is hidden
  meanwhile (`move_mode_owns_outline`). The bar is drawn right on the window: the border
  that separates them outside move mode would show as a gap.
* **Selected group of several windows**: one tile and one accent outline over the whole group (`mm.grp`), no
  tile or accent per member and no preview outlines. Outside the mode too, the focused
  window's border goes neutral while a group is selected (`cosmic_selection_active` in
  `get_border_color`).
* **Floating windows** stay above the tiles (`mm.root` is the lowest node of `LyrFloat`)
  and fade to `cosmic_move_mode_float_opacity`, except the focused one.
  `client_set_move_mode_fade` scales opacity, border, shadow and blur on top of the
  window's own values, so its focus animation keeps working underneath.
* **Fullscreen windows** need no code: Mango's `arrange` ends another window's
  fullscreen as soon as a tiled window moves, so it is a normal tile by then.
* **Mouse drags** (a tiled window, in both layouts, always on while move mode is
  enabled). Mango's own drag code floats the window and draws it scaled
  (`drag_card_tree`); `move_mode_drag` shows the view around it after 5 px.
  `cosmic_drop_at` (dispatch/cosmic.c) is the only rule for where a drop lands; the
  preview, the drop and the plain drop area (move mode off) all ask it. Zones are
  COSMIC's (`dwindle_cosmic_zone`): a strip of 32 px along each edge of a group belongs
  to the whole group (outer groups first), one between two items is a new item there;
  the rest is the window's: its middle third is the tab group, else the nearest edge
  splits it. The strip shown now is 80 px, so it does not flicker. Unlike COSMIC the
  gaps are not widened, and group zones show after 120 ms (`MM_DWELL_MS`), windows' at
  once. A release always counts where the pointer is.
  The preview is a dry run: `cosmic_drop_preview` does the real insertion on a copy of
  the tree and all cards stand in its slots (`mm.sim`). Over a tab zone the target's tile
  lights up and the dragged window says "tab"; on a tab the window goes right behind it.
  Picking a window up shares its space among its group (`cosmic_drag_lift`).
  `CosmicZone` holds tree nodes: a kept one is only good for comparing.
  A grab ends in many places, so the end is noticed by polling (`drag_goes_on` in
  `on_tick`), not by hooks.
* **Settings**: `cosmic_move_mode_*`, all listed with their defaults in
  `packaging/mangowm-cosmic/cosmic.conf` (a test checks that list parses).
* Mirror scale is **uniform** (`k = s * min(slot_w/win_w, slot_h/win_h)`, `s` =
  `cosmic_move_mode_scale`, 0.92, at full effect), centred, so nothing is stretched; the preview follows the layout
  the window will land in. Each surface is cropped to the window's content box with
  `client_surface_get_source_box` (client-side shadows would spill otherwise).
  Subsurfaces are mirrored; ones created *during* the mode are not.
* The real windows are hidden with `Client.mm_hidden` (checked in
  `client_should_visible`). Mirrors set `point_accepts_input` to reject, so hovering
  one never changes focus.
* `on_settle`: 400 ms after the mode, any tiled window whose committed size is 24 px
  or more off its slot gets a forced configure (safety net; it should be a no-op).

### Rules that cost us days (do not undo)

1. **Never make the mirror a second `wlr_scene_surface` of a surface whose real
   scene node is disabled.** Clients that redraw continuously (terminals, anything on
   a frame clock) then never get the frame callback that acknowledges a resize: the
   window shows content for a second and freezes until it is moved to another
   display. Mirrors are plain `wlr_scene_buffer`s fed from `surface->buffer` on each
   commit (`surf_sync`).
2. A hidden window gets no frame callbacks from the scene, so set
   `c->force_render = true` while it is hidden (Mango then sends them itself in
   `client_draw_frame`) and restore the old value afterwards. This is also what lets
   windows resize and keep rendering *during* the hold.
3. wlroots skips disabled nodes when walking buffers, and Mango applies clip/scale/radii
   that way, so state set on a disabled window is lost. Prefer not relying on it.

### IPC

`mmsg get all-monitors`: `move_mode`, `move_mode_tiles`, `move_mode_accents`,
`move_mode_tabs`, `move_mode_outlines`, `move_mode_zoom`, and the boxes `move_mode_group` (only
with a selection), `move_mode_accent_box` and `move_mode_drop`. `mmsg get all-clients`:
`surface_width/height` (what the client really committed), `configure_pending`
(its resize is unacknowledged), `move_mode_hidden`, `move_mode_fade`, `move_mode_slot` (its slot in
the layout) and `move_mode_screen` (where it is drawn). When a window looks stuck, those
fields say whether it is the client (stale size, pending) or the drawing.

### Testing it

* `test/live-movemode.sh`: on/off, one tile per window, follows a move, closing a
  window, off in a tab group and back out of it. `live-movemode-extra.sh`: floating and
  fullscreen windows, settings.
* Dragging: `live-drag.sh`, `live-drag-monitors.sh`, `live-strip-view.sh` and
  `live-strip-zoom.sh`, with the virtual mouse in `test/clients/mouse.py`.
* `test/live-movemode-frames.sh`: **the regression for rule 1.** Needs python3 with
  GTK3; it uses `test/clients/tick.py`, a window that redraws every 100 ms, and checks
  every window keeps drawing after the mode. Static clients and `xterm` never showed
  this bug, so keep using a continuously redrawing client.
* Screenshots from the headless compositor: `grim` with
  `XDG_RUNTIME_DIR=/run/user/$UID/mct WAYLAND_DISPLAY=wayland-0`, taken at fixed
  delays. `test/headless.conf` has animations off: copy it with
  `animations=1` to see tweens. `headless.sh start` runs the compositor under `env -i`,
  so environment variables never reach it; use flag files for experiments.
* Under ASan: `meson setup <dir> src/mango -Db_sanitize=address -Db_lundef=false`
  (use `--reconfigure` for an existing dir after adding files), then `MANGO_BIN=<dir>/mango`.

### Group outlines

`dwindle_cosmic_preview` (`layout/dwindle_cosmic.c`) is a **dry run**: it copies the
tree, runs `dwindle_cosmic_move` on the copy and reports the windows the moved window
would be grouped with in a group that does not exist yet (same direction and same
window set = not new). A move that only swaps, hands off to another display or
makes a group of every window gives no outline. A move into a tab group outlines
that tab group. `move_mode.c` runs it for the four directions on each layout
change, takes the union of those windows' slots as a box, and draws one 3 px frame
per distinct box (Everforest fg, alpha 0.85, fading with the tiles) in a tree between
tiles and windows. IPC: `move_mode_outlines` in `get all-monitors`. Tests:
`expect_pv` in `test_cosmic_move.c`, outline checks in `live-movemode.sh`.
Which windows are outlined: if the other members of the new group already form a
group, the move joins it and that group is outlined. If instead the new group has the
same windows as an existing one (only its direction changes, e.g. `R(R(a,b*),c)`
moving up gives `R(C(b*,a),c)`), all of it is outlined, including the moving window,
since the group stays where it is. Otherwise (a fork) only the neighbours are.

### In `cosmic_scroller`

Same view, with three differences:

* **Cropping**: the strip runs on past the display, so tiles, windows, tabs and outlines
  are cut to it (`mm.clip`, `put_rect`); otherwise they would show on the display beside it.
* **Drops** (`dwindle_cosmic_strip_zone`): the border between two columns, the ends of the
  strip, and the sides of a column of several windows are a new column. So is the side of a
  lone window (`CosmicZone.strip`): never a pair inside a column, as with the keyboard. The
  rest is as in `cosmic_dwindle`, inside the column. With `cosmic_scroller_literal=1` the
  sides make pairs. A window that was a column of its own keeps its width.
* **Preview**: the strip may scroll after a drop, so the dry run is the layout itself on
  a copy (`strip_place`, `cosmic_scroller_measure`).

A dragged window that rests within 32 px of the side of the display for 350 ms scrolls in the next
column that sticks out there, then one every 700 ms (`drag_scroll`,
`cosmic_scroller_reveal_next`). The strip then stays on that column (`reveal`) until the drop.
Tests: `live-strip-view.sh` (zoom off), `expect_strip` in `test_cosmic_move.c`.

**Zoom.** A strip wider than the display is drawn smaller until it fits, at most down to
`cosmic_move_mode_strip_zoom_keyboard` / `_mouse` (0.5; 1 = off). Only the drawing changes:

* Cards and tiles live in *strip coordinates*, counted from the left end of the strip
  (`canon`, `uncanon`), so the scrolling that every move causes moves nothing in the view.
  `MmView` maps them to the screen, and `view()` fades it in with the mode. `view_update`
  picks the target.
* Too wide even at the limit: the keyboard view centres the moving window; a drag starts zoomed
  around the pointer, and resting at the side slides the view (`drag_pan`), not the strip.
* While dragging, the width includes the window in hand, so the zoom does not change
  with the zones. The dragged picture shrinks along (`drag_card_zoom`).
* `cosmic_drop_at` turns the pointer back into layout coordinates (`move_mode_unzoom`), by the
  view *without* the preview, so the preview cannot move the zones. Zone strips are as
  thick on screen as ever (`px`).

Tests: `live-strip-zoom.sh`.

