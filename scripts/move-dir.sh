#!/usr/bin/env bash
# move-dir.sh <left|right|up|down>
#
# COSMIC-style directional move for Mango's scroller layouts (stock 0.18.x,
# no compositor patch). Bind it to Super+Shift+arrows in place of move_client.
#
# Horizontal scroller (S): columns are vertical stacks.
#   left/right  window stacked with others -> expel it from the column
#               window alone, column beside -> consume it into that column
#               window alone, no column     -> move_client (next monitor)
#   up/down     exchange with the window above/below in the column;
#               nothing at the column's end
# Vertical scroller (VS): same rules with the axes swapped.
# Any other layout: plain move_client (stock behaviour).

set -u

dir=${1:-}
case $dir in left | right | up | down) ;; *)
	echo "usage: ${0##*/} left|right|up|down" >&2
	exit 2
	;;
esac

fallback() { exec mmsg dispatch "move_client,$dir"; }

command -v jq >/dev/null || fallback

me=$(mmsg get focusing-client 2>/dev/null) || fallback
[[ -n $me ]] || fallback
mon=$(jq -r '.monitor // empty' <<<"$me")
[[ -n $mon ]] || fallback

sym=$(mmsg get monitor "$mon" 2>/dev/null | jq -r '.layout_symbol // empty')
case $sym in
S | VS) ;;
*) fallback ;;
esac

# Floating or fullscreen windows aren't part of the column structure.
if [[ $(jq -r '.is_floating or .is_fullscreen' <<<"$me") == true ]]; then
	fallback
fi

# One jq pass decides the action: stack | exchange | move | none
action=$(mmsg get all-clients 2>/dev/null | jq -r \
	--argjson me "$me" --arg dir "$dir" --arg sym "$sym" '
  # Column key: the coordinate shared by windows in one column.
  # Along key: position inside the column. tol absorbs gap/rounding noise.
  def tol: 4;
  ($sym == "S") as $horiz
  | (if $horiz then "x" else "y" end) as $ck
  | (if $horiz then "y" else "x" end) as $ak
  | ($dir == "left" or $dir == "right") as $lr
  | (($lr and $horiz) or (($lr | not) and ($horiz | not))) as $cross
  | (if $dir == "left" or $dir == "up" then -1 else 1 end) as $sign
  | [ (.clients // .)[]
      | select(.id != $me.id
               and .monitor == $me.monitor
               and .is_visible
               and (.is_floating | not)
               and (.is_minimized | not)
               and (.is_scratchpad | not)
               and ((.is_group | not) or .is_group_focus)) ] as $peers
  | if $cross then
      ([ $peers[] | select((.[$ck] - $me[$ck]) | fabs <= tol) ] | length > 0) as $stacked
      | ([ $peers[] | select(($sign * (.[$ck] - $me[$ck])) > tol) ] | length > 0) as $beside
      | if $stacked or $beside then "stack" else "move" end
    else
      if ([ $peers[]
            | select((.[$ck] - $me[$ck]) | fabs <= tol)
            | select(($sign * (.[$ak] - $me[$ak])) > 0) ] | length > 0)
      then "exchange" else "none" end
    end
') || fallback

case $action in
stack) exec mmsg dispatch "scroller_stack,$dir" ;;
exchange) exec mmsg dispatch "exchange_client,$dir" ;;
move) exec mmsg dispatch "move_client,$dir" ;;
none) exit 0 ;;
*) fallback ;;
esac
