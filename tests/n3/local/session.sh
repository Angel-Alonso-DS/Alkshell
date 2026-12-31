#!/usr/bin/env bash
# N3 stage B in the Hyprland session — run it yourself, once per machine (~3 min).
#
#   session.sh
#
# Checks `bar.*` (the reserved space, popouts), the window title, `menu.activate`, FR-BAR-08 (no poll with
# the bar hidden for 60 s), the hover colours and the "auto" visibility (with a kitty that records clicks). DO NOT USE THE MACHINE while it runs: it hides and shows the bar, switches
# to an empty workspace and opens its own sentinel window. To see the polls it RESTARTS the alkshell unit
# with ALKSHELL_DEBUG=1 and restarts it again on exit. For "auto" it STOPS the unit and runs the same
# package by hand with a config.json of its own (a temporary XDG_CONFIG_HOME under $OUT; yours is not
# read or written), then starts the unit again. No sudo, no configuration change.
# The whole output is also saved to $OUT/session.log. A failed check does not stop the run.
HERE_N3=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
OUT=${OUT:-/tmp/alkshell-n3-local-$(hostname)}
# shellcheck source=../../m0/local/lib.sh
. "$HERE_N3/../../m0/local/lib.sh"
# shellcheck source=../../stop-ordered.sh
. "$(dirname "${BASH_SOURCE[0]}")/../../stop-ordered.sh"
require_hyprland_057
exec > >(tee "$OUT/session.log") 2>&1
preflight || { summary; exit 1; }
if hyprctl -j layers | jq -e '[.[].levels[][] | select(.namespace == "waybar")] | length > 0' >/dev/null; then
    echo "  Waybar is running: close it for this test (the reserved space and the top edge are measured)."
    exit 1
fi
wait_shell() { local _; for _ in $(seq 1 50); do ipc shell status 2>/dev/null | jq -e '.bars | length > 0' >/dev/null 2>&1 && return 0; sleepms 200; done; return 1; }
debug_off() { systemctl --user unset-environment ALKSHELL_DEBUG; unit_restart_ordered || stop_here; }
AUTO=""
stop_auto() { [ -n "$AUTO" ] && { stop_instance "$AUTO" || stop_here; wait "$AUTO" 2>/dev/null; }; AUTO=""; }
trap 'stop_auto; debug_off; cleanup' EXIT
systemctl --user set-environment ALKSHELL_DEBUG=1
unit_restart_ordered || stop_here
pkg_bin=$(systemctl --user show alkshell -p ExecStart --value | sed -n 's/.*path=\([^ ;]*\).*/\1/p')
wait_shell || { bad "the shell did not come back after the restart"; summary; exit 1; }
sleepms 3000
ask() { local a; read -r -p "  $1 [y/n] " a </dev/tty; [ "$a" = y ] && ok "$2" || bad "$2"; }
MON=$(hyprctl -j monitors | jq -r '.[] | select(.focused) | .name')
reserved() { hyprctl -j monitors | jq --arg m "$MON" '.[] | select(.name == $m) | .reserved[1]'; }
height=$(ipc shell status | jq --arg m "$MON" '.bars[] | select(.screen == $m) | .height')
echo "  monitor $MON, bar height $height, lists: $(ipc shell status | jq -c --arg m "$MON" '.monitors[$m].modules')"

echo "FR-BAR-06: bar.close / open / toggle (the focused monitor)"
[ "$(reserved)" = "$height" ] && ok "visible: Hyprland reserves $height px" || bad "reserved top is $(reserved), expected $height"
ipc bar close "" >/dev/null; sleepms 500
[ "$(reserved)" = 0 ] && ok "close: the space is released" || bad "close: reserved top is $(reserved)"
R=$(ipc popout open date "")
jq -e '.ok == false' <<<"$R" >/dev/null && ok "a popout does not open on a hidden bar: $(jq -r .error <<<"$R")" || bad "popout on a hidden bar: $R"
ipc bar open "" >/dev/null; sleepms 500
[ "$(reserved)" = "$height" ] && ok "open: it reserves $height px again" || bad "open: reserved top is $(reserved)"
ipc bar toggle "" >/dev/null; sleepms 300; a=$(reserved); ipc bar toggle "" >/dev/null; sleepms 300; b=$(reserved)
[ "$a" = 0 ] && [ "$b" = "$height" ] && ok "toggle hides and shows" || bad "toggle: reserved $a then $b"

echo "FR-BAR-04: window title"
enter_empty_ws
sleepms 500
ask "On an empty workspace, does the bar say \"Desktop\"?" "window: Desktop without a window"
sentinel A && focus_sentinel A
sleepms 500
ask "Does the bar show the title of the focused window ($(hyprctl -j activewindow | jq -r .title))?" "window: title of the focused window"
mark; ipc popout open date "" >/dev/null; wait_open; sleepms 500
ask "With the calendar open, what the bar shows as window title is acceptable (not flickering)?" "window: with a popout open"
info "window title with the popout open, for the record: activewindow=$(hyprctl -j activewindow | jq -r .title)"
ipc popout close >/dev/null; wait_closed

echo "FR-BAR-09: menu.activate (by default it opens the launcher)"
R=$(ipc menu activate)
jq -e '.ok == true and .id == "launcher"' <<<"$R" >/dev/null && ok "opens the launcher" || info "menu has an action configured: $R"
ipc launcher close >/dev/null
ask "Are the menu button (left) and the power menu button (far right) on the bar?" "menu and powermenu buttons"

echo "FR-BAR-08: 60 s with every bar hidden"
for m in $(hyprctl -j monitors | jq -r '.[].name'); do ipc bar close "$m" >/dev/null; done
sleepms 1000; mark; sleepms 60000
n=$(logs | grep -c '\[poll\]')
[ "$n" -eq 0 ] && ok "no [poll] line in 60 s" || bad "$n [poll] lines with the bars hidden" "$(logs | grep '\[poll\]' | head -3)"
mark
for m in $(hyprctl -j monitors | jq -r '.[].name'); do ipc bar open "$m" >/dev/null; done
sleepms 3000
n=$(logs | grep -c '\[poll\]')
[ "$n" -ge 1 ] && ok "polling resumes when opened ($n lines in 3 s)" || bad "no [poll] line after opening the bars"
[ -n "$(log_problems)" ] && bad "warnings or errors in the log" "$(log_problems | head -5 | cut -c1-200)" || ok "no warnings or errors since the mark"
loops=$(journalctl --user -u alkshell --since "$(systemctl --user show alkshell -p ActiveEnterTimestamp --value)" -o cat --no-pager | grep -c "Binding loop")
[ "$loops" -eq 0 ] && ok "no binding loop in the unit's log after closing and opening the bar" || bad "$loops binding loop warnings in the unit's log"

echo "Hover (as style.css, module by module; only where a click does something)"
ask "Over the date, only its text turns lighter (no background), and back to normal when you leave?" "hover on the date: text only"
ask "Over the NixOS logo, nothing changes?" "no hover on the power logo"
ask "Over a workspace button, a rounded background (the focused one keeps its accent colour)?" "hover on workspaces"
ask "And no change over the time, the temperature or the battery?" "no hover on blocks without a click"
echo "  menu (text only) opens the launcher; powermenu (background only) has no action here, so it does not react."

echo "FR-BAR-06: auto (hand-run instance with its own config.json)"
mkdir -p "$OUT/auto-config/alkshell" "$OUT/auto-state"
printf '%s\n' '{ "version": 1, "monitors": { "default": { "visibility": "auto" } } }' >"$OUT/auto-config/alkshell/config.json"
unit_stop_ordered || stop_here
# As the unit: TZDIR from the user manager (a terminal may lack it, and Qt then warns about the time
# zone). ALKSHELL_DEBUG: the pointer and hidden-block lines.
tzdir=$(systemctl --user show-environment | sed -n 's/^TZDIR=//p')
env ${tzdir:+TZDIR="$tzdir"} ALKSHELL_DEBUG=1 XDG_CONFIG_HOME="$OUT/auto-config" XDG_STATE_HOME="$OUT/auto-state" "$pkg_bin" >"$OUT/auto.log" 2>&1 &
AUTO=$!
wait_shell || bad "the hand-run instance did not start: the checks below fail" "$(tail -5 "$OUT/auto.log")"
shown() { ipc shell status | jq --arg m "$MON" '.bars[] | select(.screen == $m) | .visible'; }
read -r _ X0 Y0 W H _ _ <<<"$(monitors | awk -v n="$MON" '$1 == n')"
move() { hyprctl dispatch "hl.dsp.cursor.move({ x = $1, y = $2 })" >/dev/null; wlrctl pointer move 1 0; wlrctl pointer move -1 0; sleepms 100; }
away() { move $((X0 + W / 2)) $((Y0 + H / 2)); }
away; sleepms 1500
[ "$(shown)" = false ] && ok "starts hidden" || bad "visible at start"
[ "$(reserved)" = 0 ] && ok "reserves no space" || bad "reserved top is $(reserved)"
edge=$(hyprctl -j layers | jq -c --arg m "$MON" '[.[$m].levels[][] | select(.namespace == "alkshell-bar-edge")][0] | [.x, .y, .w, .h]')
jq -e --argjson y "$Y0" '.[1] == $y and .[3] == 1' <<<"$edge" >/dev/null && ok "the edge strip is 1 px at the top: $edge" || bad "edge strip: $edge"

# A window right under the strip that records the mouse: a click on its first rows must reach it.
CLICKS=$OUT/clicks
: >"$CLICKS"
kill_sentinels # still on the empty workspace of the window title test
sleepms 500
kitty --class alkshell-sentinel-click -o window_padding_width=0 -o cursor_blink_interval=0 -e sh -c 'stty raw -echo; printf "\033[?1000h\033[?1006h"; exec cat >"$1"' _ "$CLICKS" >/dev/null 2>&1 &
SENTINELS+=("$!")
sleepms 1500
place click $((X0 + 100)) "$Y0" 500 300
click_at $((X0 + 300)) $((Y0 + 1)); sleepms 300
grep -q '\[<0;[0-9]*;1M' "$CLICKS" && ok "a click 1 px below the edge reaches the window (its first row)" || bad "the window did not get the click at y=$((Y0 + 1))" "$(cat -v "$CLICKS" | head -c 200)"

away; sleepms 1500
move $((X0 + W / 2)) "$Y0"; sleepms 300
[ "$(shown)" = true ] && ok "the pointer on the top edge shows the bar" || bad "the edge did not show the bar"
[ "$(reserved)" = 0 ] && ok "still reserves no space" || bad "reserved top is $(reserved)"
sleepms 1500
[ "$(shown)" = true ] && ok "it stays while the pointer is there (no flicker expected: watch it)" || bad "it hid with the pointer on the edge"
# Where the pointer and the surfaces are, and what the bar saw, for a failure here.
evidence() {
    echo "       cursor $(hyprctl cursorpos), layers $(hyprctl -j layers | jq -c --arg m "$MON" '[.[$m].levels[][] | select(.namespace | startswith("alkshell")) | [.namespace, .x, .y, .w, .h]]')"
    sed 's/\x1b\[[0-9;]*m//g' "$OUT/auto.log" | grep -E "\[bar\] (pointer|shown|hidden)" | tail -12 | sed 's/^/       /'
}
# The pointer resting (longer than hideDelay) over the bar at many points: 15 evenly spaced, the middle of
# each zone and the space between zones. Over a block counts as over the bar, and so does every gap.
zones=$(ipc shell status | jq -c --arg m "$MON" '.bars[] | select(.screen == $m) | .zones')
points=$( { for k in $(seq 1 15); do echo $((X0 + W * k / 16)); done
    jq -r --argjson x "$X0" '[.left, .center, .right] as $z | ($z[] | (.x + .width / 2)), ($z | [range(1; length) as $i | (($z[$i-1].x + $z[$i-1].width + $z[$i].x) / 2)][]) | . + $x | floor' <<<"$zones"; } | sort -n | uniq)
lost=()
for x in $points; do
    move "$x" $((Y0 + 20)); sleepms 1300
    [ "$(shown)" = true ] || { lost+=("$x"); evidence; move "$x" "$Y0"; sleepms 500; }
done
[ ${#lost[@]} -eq 0 ] && ok "and with the pointer resting over the bar, on blocks and between them ($(wc -w <<<"$points") points)" || bad "it hid with the pointer over the bar at x = ${lost[*]} (zones: $zones)"
move $((X0 + W / 2)) $((Y0 + 20)); sleepms 300
away; sleepms 500
[ "$(shown)" = true ] && ok "still shown 0.5 s after leaving" || bad "it hid at once"
sleepms 1200
[ "$(shown)" = false ] && ok "hidden hideDelay after leaving" || bad "it did not hide"
ipc bar open "" >/dev/null; ipc popout open date "" >/dev/null; sleepms 2000
[ "$(shown)" = true ] && ok "it does not hide with a popout open" || bad "it hid with the popout open"
ipc popout close >/dev/null; sleepms 1800
[ "$(shown)" = false ] && ok "and hides once it is closed" || bad "still shown after closing the popout"
ask "Did the bar appear and disappear cleanly, without flickering?" "auto: no flicker"
problems=$(sed 's/\x1b\[[0-9;]*m//g' "$OUT/auto.log" | grep -E '^\s*(WARN|ERROR)' | grep -v "Learn why" || true)
[ -z "$problems" ] && ok "no warnings or errors in the auto instance" || bad "warnings or errors in $OUT/auto.log" "$(head -5 <<<"$problems" | cut -c1-200)"
stop_auto
summary
