#!/usr/bin/env bash
# N3 stage B in the Hyprland session — run it yourself, once per machine (~2 min).
#
#   session.sh
#
# Checks `bar.*` (the reserved space, popouts), the window title, `menu.activate` and FR-BAR-08 (no poll
# with the bar hidden for 60 s). DO NOT USE THE MACHINE while it runs: it hides and shows the bar, switches
# to an empty workspace and opens its own sentinel window. To see the polls it RESTARTS the alkshell unit
# with ALKSHELL_DEBUG=1 and restarts it again on exit. No sudo, no configuration change.
HERE_N3=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
OUT=${OUT:-/tmp/alkshell-n3-local-$(hostname)}
# shellcheck source=../../m0/local/lib.sh
. "$HERE_N3/../../m0/local/lib.sh"
preflight || { summary; exit 1; }
wait_shell() { local _; for _ in $(seq 1 50); do ipc shell status 2>/dev/null | jq -e '.bars | length > 0' >/dev/null 2>&1 && return 0; sleepms 200; done; return 1; }
debug_off() { systemctl --user unset-environment ALKSHELL_DEBUG; systemctl --user restart alkshell; }
trap 'debug_off; cleanup' EXIT
systemctl --user set-environment ALKSHELL_DEBUG=1
systemctl --user restart alkshell
wait_shell || { bad "the shell did not come back after the restart"; summary; exit 1; }
sleepms 3000
ask() { local a; read -r -p "  $1 [y/n] " a </dev/tty; [ "$a" = y ] && ok "$2" || bad "$2"; }
MON=$(hyprctl -j monitors | jq -r '.[] | select(.focused) | .name')
reserved() { hyprctl -j monitors | jq --arg m "$MON" '.[] | select(.name == $m) | .reserved[1]'; }
height=$(ipc shell status | jq --arg m "$MON" '.bars[] | select(.screen == $m) | .height')
echo "  monitor $MON, bar height $height, lists: $(ipc shell status | jq -c --arg m "$MON" '.monitors[$m].modules')"

echo "FR-BAR-06: bar.hide / show / toggle (the focused monitor)"
[ "$(reserved)" = "$height" ] && ok "visible: Hyprland reserves $height px" || bad "reserved top is $(reserved), expected $height"
ipc bar hide "" >/dev/null; sleepms 500
[ "$(reserved)" = 0 ] && ok "hide: the space is released" || bad "hide: reserved top is $(reserved)"
R=$(ipc popout open date "")
jq -e '.ok == false' <<<"$R" >/dev/null && ok "a popout does not open on a hidden bar: $(jq -r .error <<<"$R")" || bad "popout on a hidden bar: $R"
ipc -- bar show "" >/dev/null; sleepms 500
[ "$(reserved)" = "$height" ] && ok "show: it reserves $height px again" || bad "show: reserved top is $(reserved)"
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

echo "FR-BAR-09: menu.activate (no action configured by default)"
R=$(ipc menu activate)
jq -e '.ok == false' <<<"$R" >/dev/null && ok "answers ok false: $(jq -r .error <<<"$R")" || info "menu has an action configured: $R"
ask "Are the menu button (left) and the power menu button (far right) on the bar?" "menu and powermenu buttons"

echo "FR-BAR-08: 60 s with every bar hidden"
for m in $(hyprctl -j monitors | jq -r '.[].name'); do ipc bar hide "$m" >/dev/null; done
sleepms 1000; mark; sleepms 60000
n=$(logs | grep -c '\[poll\]')
[ "$n" -eq 0 ] && ok "no [poll] line in 60 s" || bad "$n [poll] lines with the bars hidden" "$(logs | grep '\[poll\]' | head -3)"
mark
for m in $(hyprctl -j monitors | jq -r '.[].name'); do ipc -- bar show "$m" >/dev/null; done
sleepms 3000
n=$(logs | grep -c '\[poll\]')
[ "$n" -ge 1 ] && ok "polling resumes when shown ($n lines in 3 s)" || bad "no [poll] line after showing the bars"
[ -n "$(log_problems)" ] && bad "warnings or errors in the log" "$(log_problems | head -5)" || ok "no warnings or errors since the mark"
summary
