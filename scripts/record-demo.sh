#!/usr/bin/env bash
# Records the GIFs in the README: a scripted demo with real programs, in the headless
# test compositor. Nothing of your own desktop, home folder or config is in the picture.
#
#   scripts/record-demo.sh dwindle|tabs|scroller|columns [out.gif]
#
# Default output: docs/images/<scene>.gif (dwindle: demo.gif). Two can run at the same time.
# Also makes a contact sheet (path printed): look at it before publishing.
# To change a demo, edit its scene at the end. Captions must not name keys: people bind
# their own. No quotes, colons or commas in captions (ffmpeg).
#
# Look: 1920x1080 at 30 fps, scaled to 960 px at 15 fps, caption bar below, Everforest
# colours, docs/images/wallpaper.svg (made for this project, GPL like the rest).
# Needs: build-layout/mango, src/mango, foot nvim yazi swaybg wf-recorder ffmpeg magick jq bc
# python3, and the CaskaydiaCove Nerd Font.
set -euo pipefail
R=$(cd "$(dirname "$0")/.." && pwd)
scene=${1:-}
case $scene in
dwindle) layout=cosmic_dwindle out=${2:-$R/docs/images/demo.gif} ;;
tabs) layout=cosmic_dwindle out=${2:-$R/docs/images/tabs.gif} ;;
scroller | columns) layout=cosmic_scroller out=${2:-$R/docs/images/$scene.gif} ;;
*) sed -n '2,17p' "$0"; exit 2 ;;
esac
font=/usr/share/fonts/TTF/CaskaydiaCoveNerdFont-Regular.ttf
for t in foot nvim yazi swaybg wf-recorder ffmpeg magick jq bc python3; do
	command -v $t >/dev/null || { echo "missing: $t" >&2; exit 1; }
done
[ -f "$font" ] || { echo "missing: $font" >&2; exit 1; }

# ---- a stage of its own: copy of the test helpers, empty home, fresh clone
d=$(mktemp -d "${TMPDIR:-/tmp}/mango-demo-$scene.XXXXXX")
echo "work folder: $d"
n=demo$scene; run=/run/user/$(id -u)/mct$n
H=$d/home; P=$H/mango-cosmic
mkdir -p "$d/tmp" "$H"/.config/{foot,nvim}
cp -r "$R/test" "$d/"
sed -i "s#/mct\$#/mct$n#" "$d/test/headless.sh" "$d/test/mm"
git clone -q "$R" "$P"; cp "$R/README.md" "$P/"; mkdir -p "$P/src/mango"; cp -r "$R"/src/mango/{src,include} "$P/src/mango/"
export TMPDIR=$d/tmp MANGO_BIN=${MANGO_BIN:-$R/build-layout/mango}
mm=$d/test/mm rec=
trap '[ -z "$rec" ] || kill -INT $rec 2>/dev/null || true; "$d/test/headless.sh" stop' EXIT
magick "$R/docs/images/wallpaper.svg" "$d/wall.png"
cat >"$H/.config/foot/foot.ini" <<'F'
font=CaskaydiaCove Nerd Font:size=15
pad=12x10
[colors-dark]
alpha=0.93
background=2d353b
foreground=d3c6aa
regular0=475258
regular1=e67e80
regular2=a7c080
regular3=dbbc7f
regular4=7fbbb3
regular5=d699b6
regular6=83c092
regular7=d3c6aa
bright0=859289
bright1=e67e80
bright2=a7c080
bright3=dbbc7f
bright4=7fbbb3
bright5=d699b6
bright6=83c092
bright7=d3c6aa
F
cat >"$H/.config/nvim/init.lua" <<'V'
vim.o.termguicolors=false; vim.o.number=true; vim.o.swapfile=false; vim.o.shada=""; vim.o.shortmess="IFWat"; vim.o.showcmd=false; vim.o.tabstop=4
vim.cmd("syntax on | hi Normal ctermbg=NONE | hi Comment ctermfg=8 | hi LineNr ctermfg=8 | hi StatusLine ctermbg=0 ctermfg=7 cterm=NONE | hi Statement ctermfg=1 | hi Type ctermfg=3 | hi String ctermfg=2 | hi Function ctermfg=2 | hi PreProc ctermfg=5 | hi Constant ctermfg=5 | hi Special ctermfg=6 | hi Identifier ctermfg=4")
V
cat >"$d/app.sh" <<'A'
#!/bin/bash
H=$(cd "$(dirname "$0")/home" && pwd); export HOME=$H LANG=C.UTF-8 TERM=foot SHELL=/bin/bash HISTFILE= USER=demo HOSTNAME=demo
export XDG_CONFIG_HOME=$H/.config XDG_CACHE_HOME=$H/.cache XDG_STATE_HOME=$H/.state XDG_DATA_HOME=$H/.local
cd $H/mango-cosmic
case $1 in
code) exec foot -T "dwindle_cosmic.c" -o locked-title=yes nvim +60 src/mango/src/layout/dwindle_cosmic.c;;
docs) exec foot -T "README.md" -o locked-title=yes nvim README.md;;
files) exec foot -T "Files" -o locked-title=yes yazi packaging;;
term) echo "PS1='\[\e[32m\]\w\[\e[0m\] ❯ '; bind 'set enable-bracketed-paste off'; printf '\e[32m~/mango-cosmic\e[0m ❯ test/run-tests.sh\n'; test/run-tests.sh 2>&1 | tail -14; touch ~/.tests-done" >$H/.rc; exec foot -T "Terminal" -o locked-title=yes bash --rcfile $H/.rc;;
esac
A
chmod +x "$d/app.sh"
c=$d/demo.conf
sed "/^animations=/d; s/layout_name:cosmic_scroller/layout_name:$layout/" "$d/test/headless.conf" >"$c"
cat >>"$c" <<'C'
monitor_rule=name:HEADLESS-1,width:1920,height:1080,refresh:60,x:0,y:0,scale:1
mousebind=NONE,btn_left,moveresize,curmove
root_color=0x272e33ff
focus_color=0xa7c080ff
border_color=0x282a36ff
group_bar_height=24
group_bar_decorate_font_desc=CaskaydiaCove Nerd Font 9
group_bar_decorate_fg_color=0xd3c6aaff
group_bar_decorate_bg_color=0x272e33ff
group_bar_decorate_focus_fg_color=0xa7c080ff
group_bar_decorate_focus_bg_color=0x4f5b58ff
group_bar_decorate_border_color=0x272e33ff
group_bar_decorate_border_width=0
group_bar_decorate_corner_radius=0
group_bar_decorate_padding_x=8
group_bar_decorate_padding_y=0
group_bar_button_color=0xe67e80ff
blur=1
blur_optimized=0
animations=1
animation_type_open=fade
animation_type_close=fade
animation_fade_in=1
animation_fade_out=1
animation_duration_move=250
animation_duration_open=250
animation_duration_tag=250
animation_duration_close=250
animation_duration_focus=0
animation_curve_open=0.46,1.0,0.29,1
animation_curve_move=0.46,1.0,0.29,1
animation_curve_tag=0.46,1.0,0.29,1
animation_curve_close=0.08,0.92,0,1
animation_curve_focus=0.46,1.0,0.29,1
C
# tabs are the point of this one: make their names readable at GIF size
[ $scene != tabs ] || sed -i 's/^group_bar_height=.*/group_bar_height=38/; s/Nerd Font 9$/Nerd Font 15/' "$c"
"$MANGO_BIN" -p -c "$c"

# ---- what a scene is written with
app() { "$mm" dispatch "spawn,$d/app.sh $1" >/dev/null; sleep 1.9; }
key() { "$mm" dispatch "$@" >/dev/null; sleep 0.9; }          # what a key bind would do
mouse() { # move X Y, down, up
	[ "$1" != move ] || { mx=$2 my=$3; }
	echo "$*" >&"${M[1]}"; read -r _ <&"${M[0]}"
}
pick() { mouse down; mouse move $((mx + 40)) $((my + 30)); sleep 0.5; } # pick up what is under the mouse
win() { "$mm" get all-clients | jq -c ".clients[]|select(.title==\"$1\")"; }
# at TITLE FX FY [DX]: glide to a point of a window as drawn now, in percent (plus DX px)
at() { mouse move $(win "$1" | jq -r "(.move_mode_screen // .)|\"\(.x+(.width*$2/100|floor)+${4:-0}) \(.y+(.height*$3/100|floor))\""); }
drop() { sleep 1; mouse up; sleep 0.9; }
cap() { echo "$(echo "$(date +%s.%N)-$t0" | bc) $*" >>"$d/caps"; }

# record SCENE: start the camera, play the scene, stop
record() {
	env XDG_RUNTIME_DIR="$run" WAYLAND_DISPLAY=wayland-0 wf-recorder -y -D -r 30 -c libx264rgb \
		-p crf=8 -p preset=ultrafast -f "$d/demo.mkv" >"$d/rec.log" 2>&1 &
	rec=$!
	until [ -s "$d/demo.mkv" ]; do sleep 0.05; done
	t0=$(date +%s.%N)
	"$1"
	cap END
	kill -INT $rec; wait $rec || true; rec=
}

# ---- the scenes: windows first, then what happens on camera
dwindle_windows() { app code; app files; app term; }
dwindle_scene() {
	cap "Move a window with the keyboard and the others shrink onto tiles"
	sleep 1; key cosmic_move,left; key cosmic_move_mode,on; key cosmic_move,left
	key cosmic_move,right; key cosmic_move,right; key cosmic_move_mode,off
	cap "Or drag it with the mouse to the edge of the screen"
	at Terminal 50 40; mouse down; mouse move 900 500; mouse move 1000 1076; drop
	cap "Between two windows to join their row"
	at Terminal 50 40; mouse down
	local x='[.clients[]|select(.title!="Terminal")|.x]|max'
	mouse move $(($("$mm" get all-clients | jq "$x") + 150)) 700
	mouse move $(($("$mm" get all-clients | jq "$x") - 4)) 560; drop
	cap "Or onto another window to make tabs"
	at Terminal 50 40; mouse down; at Files 50 50; drop; sleep 0.5
}
scroller_windows() { app code; app files; app docs; app term; }
scroller_scene() {
	cap "Columns sit on a strip that scrolls sideways"
	sleep 1; key focusdir,left; key focusdir,left; key focusdir,left; sleep 0.4
	cap "Move a column with the keyboard and the strip zooms out"
	key cosmic_move,right; key cosmic_move_mode,on; sleep 0.3; key cosmic_move,right
	key cosmic_move,right; key cosmic_move,left; key cosmic_move_mode,off; sleep 0.3
	cap "Drag a window between two columns"
	at dwindle_cosmic.c 50 40; pick; at README.md 0 50 2; drop
	cap "Or onto the top or bottom of a window to stack them"
	at dwindle_cosmic.c 50 40; pick; at README.md 50 88; drop; sleep 0.7
}
tabs_windows() { app code; app files; app docs; app term; }
tabs_scene() {
	cap "Select a group of windows"
	sleep 1; key cosmic_select_parent; sleep 0.3; key cosmic_select_parent; sleep 0.6
	cap "Turn the group into tabs"
	key cosmic_toggle_stack; sleep 0.6; key focusdir,left; key focusdir,left; sleep 0.3
	cap "Move another window into the tabs"
	key focusdir,left; key cosmic_move,right; sleep 0.9
	cap "And back out again"
	key cosmic_move,left; sleep 0.9
	cap "Ungroup the tabs and their layout comes back"
	key focusdir,right; key cosmic_toggle_stack; sleep 1.6
}
columns_windows() { app code; app files; app docs; app term; }
columns_scene() {
	cap "Stack three windows in one column"
	sleep 1; key cosmic_move,down; key focusdir,left; key cosmic_move,right; sleep 0.5
	cap "Put two of them side by side inside the column"
	key focusdir,down; key cosmic_move,up; key cosmic_move,right; sleep 0.8
	cap "Select the pair and move it as one"
	key cosmic_select_parent; sleep 0.3; key cosmic_move,up; sleep 0.8
	cap "Or select the whole column and move it along the strip"
	key cosmic_select_parent; sleep 0.3; key cosmic_move,left; key cosmic_move_mode,on; sleep 0.3
	key cosmic_move,right; key cosmic_move,left; key cosmic_move_mode,off; sleep 1
}

"$d/test/headless.sh" start "$c" >/dev/null
"$mm" dispatch "spawn,swaybg -m fill -i $d/wall.png" >/dev/null; sleep 1
"${scene}_windows"
for _ in $(seq 60); do [ -e "$H/.tests-done" ] && break; sleep 0.5; done
coproc M { python3 "$d/test/clients/mouse.py" "$run/wayland-0" 1920 1080 smooth; }
mouse move 1500 700
record "${scene}_scene"
"$mm" get all-clients | jq -r '.clients[]|"\(.title): \(.x),\(.y) \(.width)x\(.height)"'   # where it all ended up
"$d/test/headless.sh" stop

# ---- captions under the picture, then the GIF
off=$(echo "$(ffprobe -v error -show_entries format=duration -of csv=p=0 "$d/demo.mkv") - $(awk '$2=="END"{print $1}' "$d/caps")" | bc)
vf=$(python3 -I - "$d/caps" "$off" "$font" <<'P'
import sys
rows = [l.rstrip("\n").split(" ", 1) for l in open(sys.argv[1])]
off = float(sys.argv[2])
f = "fps=15,scale=960:-1:flags=lanczos,pad=960:580:0:0:color=0x232a2e"
for i, (t, txt) in enumerate(rows[:-1]):
    a = 0 if i == 0 else float(t) + off
    b = float(rows[i + 1][0]) + off + (9 if i == len(rows) - 2 else 0)
    f += (f",drawtext=fontfile={sys.argv[3]}:text='{txt}':fontsize=19:fontcolor=0xd3c6aa"
          f":x=(w-tw)/2:y=550:enable='gte(t,{a:.2f})*lt(t,{b:.2f})'")
print(f)
P
)
ss=$(echo "x=$off-0.2; if (x<0) 0 else x" | bc)
ffmpeg -v error -y -i "$d/demo.mkv" -vf "$vf,trim=start=$ss,setpts=PTS-STARTPTS,split[a][b];[a]palettegen=max_colors=128:stats_mode=full[p];[b][p]paletteuse=dither=none:diff_mode=rectangle" -loop 0 "$out"
ffmpeg -v error -y -i "$out" -vf "fps=1.4,scale=640:-1,tile=4x7" -frames:v 1 "$d/sheet.png"
ls -la "$out"; echo "contact sheet: $d/sheet.png"
