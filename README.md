# mango-cosmic

COSMIC-style tiling for [MangoWM](https://github.com/mangowm/mango), as a patch and
an Arch package that installs **next to** the stock `mangowm`: you get a second login
entry, "Mango (COSMIC)", and your normal Mango is never modified or replaced.

![Moving a window with the keyboard, then dragging it to the screen edge, between two windows and into tabs](docs/images/demo.gif)

> **Unofficial.** Not affiliated with MangoWM or System76. It is a personal project,
> tested on one laptop plus headless tests. Please report bugs here, not to Mango.

## What it adds

* **COSMIC moves** (`cosmic_dwindle` layout): build any layout with your move keys. A
  port of the rules in [cosmic-comp](https://github.com/pop-os/cosmic-comp), reached
  through the ordinary `move_client` binds, so your config needs no changes.
* **Tab groups**: `cosmic_toggle_stack` turns a window into a tab group. Move windows in
  and out of it, new windows open as tabs, `focusdir` steps through them.
* **Group selection**: select the group around a window (`Super+[` and `Super+]` by default).
  Move it as a whole, or merge it into tabs that remember their layout.
* **Move mode**: keep holding your move bind's modifiers after a move and the windows shrink
  onto tiles, so you can see where the next move goes. It expects Super+Shift; if your binds
  use other keys, set `cosmic_move_mode_mods`. The rest of it can be configured too.
* **Dragging with the mouse** (Mango's `moveresize,curmove` bind): the same view shows
  where the window will land. Drop near an edge to split a window, in its middle to make tabs.
  Drop between two windows to join their row, or along the edge of a group (or of the
  display) to go beside all of it.
* **`cosmic_scroller`**: Mango's scrolling columns, where each column is a COSMIC tree.
  Move mode and dragging work here too, zoomed out so that you see more of the strip. Hold a
  dragged window at the side of the screen to get to columns still out of sight.

**Tabs that remember their layout.** Select a group, turn it into tabs, move windows in and
out, and ungroup it again:

![Selecting three windows, turning them into tabs, moving a fourth window in and out, and ungrouping them into the same layout as before](docs/images/tabs.gif)

**The scrolling layout, `cosmic_scroller`:**

![The scrolling layout: scrolling through columns, moving one with the strip zoomed out, dragging a window between two columns and stacking it under another](docs/images/scroller.gif)

**Its columns can hold more than a plain stack.** Any arrangement works inside one, and you
can move a window, a group or the whole column:

![Stacking three windows in a column, putting two of them side by side, then moving the pair and the whole column](docs/images/columns.gif)

| Normal view | A selected group, moved as one |
|---|---|
| ![Tiled windows with a tab group on the left](docs/images/desktop.png) | ![The same windows in move mode with a group selected](docs/images/group-selected.png) |

## Install (Arch)

It needs **exactly** the `mangowm` version in `packaging/mangowm-cosmic/PKGBUILD`
(now 0.19.19), because it reuses the stock package's tools:

```sh
pacman -Q mangowm        # must be 0.19.19
```

Either download the package from the
[releases page](https://github.com/cozy-isaac/mango-cosmic/releases) and install it with
`sudo pacman -U <file>`, or build it yourself:

```sh
git clone https://github.com/cozy-isaac/mango-cosmic.git && cd mango-cosmic/packaging/mangowm-cosmic
makepkg -si
```

Log out and pick **Mango (COSMIC)**. It loads your `~/.config/mango/config.conf`. For
settings that only this build knows, create `~/.config/mango/cosmic.conf` starting with
`source_optional=/usr/share/mangowm-cosmic/cosmic.conf`; that file lists them all. Keep
them out of `config.conf`: stock Mango rejects them. For example:

```
bind=SUPER,t,cosmic_toggle_stack
bind=SUPER+CTRL,s,setlayout,cosmic_scroller
```

Every tag starts in `cosmic_dwindle`; the second line is how you get to the scrolling layout.
Pick keys that your `config.conf` does not use yet.

**Updating:** when Arch ships a new `mangowm`, `pacman -Syu` stops because of the exact
version. Remove `mangowm-cosmic`, upgrade, and reinstall once this repository supports
the new version (or port it: [docs/UPDATING.md](docs/UPDATING.md)). Stock Mango works
the whole time.

Status and plans: [docs/ROADMAP.md](docs/ROADMAP.md).

## Where things are

| Path | What |
|---|---|
| `docs/DESIGN.md` | How it works, how COSMIC's rules map onto Mango's tree, where we deviate |
| `docs/UPDATING.md` | **Runbook** for moving to a new Mango release (written for humans and agents) |
| `docs/UPDATE-STATUS.md` | Notes from past Mango version updates |
| `docs/ROADMAP.md` | What is done, verified, next |
| `src/mango/` | Clone of upstream at the release tag, made by `packaging/setup-src.sh`. **Uncommitted changes in it are the patch** |
| `src/cosmic-comp/` | Shallow clone of cosmic-comp, read-only reference (`setup-src.sh --with-cosmic`) |
| `packaging/` | PKGBUILD, generated `cosmic.patch`, session files, `setup-src.sh`, `update.sh`, `refresh-patch.sh` |
| `packaging/out/` | The built `.pkg.tar.zst` (the scripts replace it on every build) |
| `test/` | Unit tests, headless live tests (`test/clients/` has helper windows), a nested-compositor config |
| `scripts/` | `record-demo.sh`: records the GIFs above. `move-dir.sh`: the stock-Mango scroller move script (see DESIGN.md) |
| `build-layout/` | Your local meson build |

## Working on it

```sh
packaging/setup-src.sh            # once after cloning: fetch Mango and apply the patch
meson setup build-layout src/mango   # once: configure the local build
test/run-tests.sh                 # unit tests under ASan/UBSan, ~seconds
ninja -C build-layout             # compile the patched Mango locally (installs nothing)
test/run-live.sh                  # real compositor code, headless and isolated, real windows (~7 min)
test/run-nested.sh                # run it as a window inside your session, ALT as modifier
scripts/record-demo.sh tabs       # record a README GIF again (or: dwindle, scroller, columns)
packaging/refresh-patch.sh        # after editing src/mango: regenerate cosmic.patch + checksum
packaging/update.sh --check       # does the patch still apply to the newest upstream? tests pass?
packaging/update.sh               # move to the newest upstream release (see docs/UPDATING.md)
```

## Live tests (headless): read this before using `mmsg` in tests

`test/headless.sh` runs the built compositor in wlroots' headless backend with its
own runtime directory; `test/live-*.sh` open real `xterm` windows in it and drive
it, also with a virtual mouse. They need `xterm`, `jq` and `python3` (one also GTK3).
**Drive it only through `test/mm`.** A bare `mmsg` talks to whatever
`MANGO_INSTANCE_SIGNATURE` points at, and inside your desktop that is your real
compositor: this once opened three windows in a real session. `test/mm` ignores
the inherited environment and refuses to run unless the test instance is up.
Never stop a compositor by name (`pkill mango`); `headless.sh stop` only kills the
PID it started.

## The rule for editing

`packaging/mangowm-cosmic/cosmic.patch` is **generated**. Edit C code in
`src/mango/`, run `test/run-tests.sh`, then `packaging/refresh-patch.sh`. Never
hand-edit the patch or its checksum. New C files under `src/` need no build-file
change: Mango's `meson.build` globs `src/**/*.c`.

When testing anything that draws or resizes windows, use a client that **redraws
continuously** (`test/clients/tick.py`, needs python3 GTK3) as well as `xterm`: static
clients hid a freeze for several versions (see "Move mode" in docs/DESIGN.md).

## Licence and credits

GPL-3.0-only, see [LICENSE](LICENSE). `cosmic.patch` modifies
[MangoWM](https://github.com/mangowm/mango) (GPL-3.0-or-later), and its move logic is
ported from System76's [cosmic-comp](https://github.com/pop-os/cosmic-comp)
(GPL-3.0-only). Written with a lot of help from Claude.
