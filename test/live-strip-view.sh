#!/usr/bin/env bash
# Move mode and mouse dragging in cosmic_scroller, on two displays: the preview is
# where every window lands, off-screen columns can be reached, and nothing of the
# strip is drawn on the other display (headless). Zoom off, see live-strip-zoom.sh.
set -euo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
mm=$here/test/mm
conf=$(mktemp "${TMPDIR:-/tmp}/mmstrip.XXXXXX.conf"); tmp=$(mktemp -d)
cp "$here/test/headless.conf" "$conf"
printf 'mousebind=NONE,btn_left,moveresize,curmove\ncosmic_move_mode_delay=0\ncosmic_move_mode_strip_zoom_keyboard=1\ncosmic_move_mode_strip_zoom_mouse=1\n' >>"$conf"
trap '"$here/test/headless.sh" stop; rm -rf "$conf" "$tmp"' EXIT
fails=0
check() { if [ "$2" = "$3" ]; then echo "ok    $1: $2"; else echo "FAIL  $1: got '$2' want '$3'"; fails=$((fails+1)); fi; }
OUTPUTS=2 "$here/test/headless.sh" start "$conf" >/dev/null
run=$(sed -n 's/^run=//p' "$here/test/headless.sh"); run=$(eval echo "$run")
sock=$(ls "$run"/wayland-* | grep -v lock | head -1)
coproc MOUSE { python3 "$here/test/clients/mouse.py" "$sock" 2560 720; }
mouse() { echo "$*" >&"${MOUSE[1]}"; read -r _ <&"${MOUSE[0]}"; }
all() { "$mm" get all-clients | jq -c "$1"; }
cl() { all ".clients[]|select(.id==$1)"; }
box() { cl "$1" | jq -c '{x,y,width,height}'; }
mon() { "$mm" get all-monitors | jq -c ".monitors[]|select(.x==$X0)"; }
f() { mon | jq -r ".$1"; }
drop() { mon | jq -c '.move_mode_drop|{x,y,width,height}'; }
zone() { mon | jq -r '.move_mode_drop|"\(.side) \(.group)"'; }
step() { "$mm" dispatch "$@" >/dev/null; sleep 0.4; }
# columns left to right, stacked windows joined by /
shape() { all '.' | jq -r '[.clients[]|select(.is_visible and (.is_floating|not))]|group_by(.x)|sort_by(.[0].x)|map(sort_by(.y)|map(.id|tostring)|join("/"))|join(" | ")'; }
at() { local p; p=$(cl "$1" | jq -r "\"\(.x + (.width*$2/100|floor)) \(.y + (.height*$3/100|floor))\""); mouse move $p; }
# the part of a window that is on the display X0
grab() { local p; p=$(cl "$1" | jq -r "([.x,$X0]|max) as \$a|([.x+.width,$X0+1280]|min) as \$b|\"\((\$a+\$b)/2|floor) \(.y+(.height/2|floor))\""); mouse move $p; mouse down; sleep 0.1; }
where() { all '[.clients[]|[.id,.x,.y,.width,.height]]|sort'; }
shows() {
	local d; d=$(drop)
	all "[.clients[]|(if .id==$1 then $d else .move_mode_slot end) as \$s|[.id,\$s.x,\$s.y,\$s.width,\$s.height]]|sort"
}
# land NAME WINDOW SHAPE: let go, compare with the preview and the wanted columns
land() {
	sleep 0.4; local want; want=$(shows "$2"); mouse up; sleep 0.5
	check "$1" "$(shape)" "$3"
	check "all windows are where the preview had them" "$(where)" "$want"
	check "no highlight, view gone" "$(all '[.clients[]|select(.drop_area)|.id]') $(f move_mode)" "[] false"
}
shot() { env -i PATH="$PATH" XDG_RUNTIME_DIR="$run" WAYLAND_DISPLAY="$(basename "$sock")" grim -o "$1" -t ppm "$tmp/$2.ppm"; }

mouse move 300 300
for _ in 1 2 3 4; do step spawn,xterm; sleep 0.7; done
X0=$(cl 1 | jq '(if .monitor=="HEADLESS-1" then 1 else 2 end)'); mname=$(cl 1 | jq -r .monitor)
X0=$("$mm" get all-monitors | jq ".monitors[]|select(.name==\"$mname\")|.x")
other=$("$mm" get all-monitors | jq -r ".monitors[]|select(.name!=\"$mname\")|.name")
check "four columns" "$(shape)" "1 | 2 | 3 | 4"

# ---- keyboard
step focusdir,left; step focusdir,left # two columns stay out of sight
command -v grim >/dev/null && shot "$other" before
step cosmic_move_mode,hold; step cosmic_move,left; step cosmic_move,right
check "move mode shows, a card for every window" "$(f move_mode) $(f move_mode_tiles) $(f move_mode_accents)" "true 4 1"
if command -v grim >/dev/null; then
	shot "$other" during; shot "$mname" own
	check "a column does reach over there" "$(all "[.clients[]|select(.x+.width>1280-$X0 and .x<2560-$X0)]|length>0")" true
	check "nothing on the other display" "$(cmp -s "$tmp/before.ppm" "$tmp/during.ppm" && echo same || echo differs)" same
fi
step cosmic_move,up
check "stacked, still on" "$(shape) $(f move_mode)" "2/1 | 3 | 4 true"
step cosmic_move,right
step cosmic_move_mode,release
check "gone after letting go" "$(f move_mode)" false
check "back to four columns" "$(shape)" "1 | 2 | 3 | 4"

# ---- mouse
step focusdir,left; step focusdir,left; step focusdir,left
wide() { cl "$1" | jq .width; }
step switch_proportion_preset # column 1 gets wider
w1=$(wide 1)
grab 1; at 3 50 50; at 3 20 50; sleep 0.3
check "beside a lone column" "$(zone)" "left false"
land "a column of its own" 1 "2 | 1 | 3 | 4"
check "it keeps its width" "$(wide 1)" "$w1"
step switch_proportion_preset; step switch_proportion_preset
grab 1; sleep 0.2
a=$(all '[.clients[]|select(.id!=1)|select(.x>='"$X0"')]|sort_by(.x)|.[0]|.id')
at "$a" 50 15; sleep 0.3
check "over the top of a window" "$(zone)" "up false"
sleep 0.2; want=$(shows 1); mouse up; sleep 0.5
check "stacked on it, as previewed" "$(shape | grep -c "1/$a") $(where)" "1 $want"
grab 1; at "$a" 50 50; sleep 0.3
check "the middle is the tab zone" "$(mon | jq -r '.move_mode_drop|"\(.target) \(.side) \(.label)"')" "$a tab true"
mouse up; sleep 0.5
check "tabs" "$(all "[.clients[]|select(.is_group)|.id]|sort")" "$(jq -nc "[1,$a]|sort")"
step cosmic_toggle_stack; sleep 0.3

# ---- columns out of sight
step focusdir,left; step focusdir,left; step focusdir,left; step focusdir,left
first=$(shape); last=$(all '[.clients[]|select(.is_floating|not)]|max_by(.x)|.id')
c=$("$mm" get focusing-client | jq .id)
grab "$c"; mouse move $((X0 + 700)) 300; sleep 0.2
off=$(cl "$last" | jq ".x+.width > $X0+1280")
check "the last column is out of sight" "$off" true
mouse move $((X0 + 1270)) 300; sleep 0.15
check "just touching the side does not scroll" "$(cl "$last" | jq ".x+.width > $X0+1280")" true
sleep 2.6
check "resting there scrolls to it" "$(cl "$last" | jq ".x>=$X0 and .x+.width<=$X0+1280")" true
sleep 0.3; check "at the end: a new last column" "$(zone)" "right true"
land "dropped behind the last column" "$c" "$(sed -E "s#(^| \| |/)$c(/| \| |\$)#\1\2#; s#^( \| |/)##; s#/( \| )#\1#; s# \|  \| # | #" <<<"$first") | $c"

# ---- to the other display and back
grab "$c"; ox=$((1280 - X0)); mouse move $((ox + 640)) 360; sleep 0.4
want=$("$mm" get all-monitors | jq -c "[.monitors[]|select(.move_mode_drop)|.move_mode_drop|{x,y,width,height}]|first")
mouse up; sleep 0.5
check "onto the empty display" "$(cl "$c" | jq .is_floating) $(box "$c")" "false $want"
at "$c" 50 50; mouse down; sleep 0.1; mouse move $((X0 + 640)) 300
v=$(all "[.clients[]|select(.id!=$c)|select(.x+.width/2>$X0 and .x+.width/2<$X0+1280)]|.[0].id")
at "$v" 20 40; sleep 0.4; want=$(shows "$c"); mouse up; sleep 0.5
check "back into the strip, as previewed" "$(where)" "$want"
check "nothing left floating" "$(all '[.clients[]|select(.is_floating)]|length')" 0
# ---- keyboard, across: the view goes along with the window
to=$([ "$X0" = 0 ] && echo right || echo left)
step cosmic_move_mode,hold
c=$("$mm" get focusing-client | jq .id)
for _ in 1 2 3 4 5; do
	step cosmic_move,$to
	[ "$(cl "$c" | jq -r .monitor)" = "$mname" ] || break
done
check "moved to the other display, view with it" "$(cl "$c" | jq -r .monitor) $("$mm" get all-monitors | jq -r '[.monitors[]|select(.move_mode)|"\(.name) \(.move_mode_tiles)"]|join(",")')" "$other $other 1"
step cosmic_move_mode,release
check "gone everywhere" "$("$mm" get all-monitors | jq '[.monitors[]|select(.move_mode)]|length')" 0
[ $fails = 0 ] && echo "ALL LIVE CHECKS PASSED" || { echo "$fails FAILED"; exit 1; }
