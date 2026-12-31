# the bar hidden (FR-BAR-08) and the desktop's secondary bar (FR-BAR-03). Sourced by run.sh.

# A window of its own, to be the focused one: title in $1. Sets APP (its PID).
window() {
    local d=$WORK/app
    mkdir -p "$d" "$d/run"
    chmod 700 "$d/run"
    cat >"$d/shell.qml" <<'QML'
import QtQuick
import Quickshell

ShellRoot {
    FloatingWindow {
        title: Quickshell.env("T_TITLE")
        implicitWidth: 300
        implicitHeight: 200
    }
}
QML
    env -i PATH="$PATH" HOME="$d" XDG_RUNTIME_DIR="$d/run" WAYLAND_DISPLAY="$WAYLAND_SOCK" QT_QPA_PLATFORM=wayland \
        QT_QUICK_BACKEND=software T_TITLE="$1" "$QUICKSHELL" --no-color -p "$d" >"$d/log" 2>&1 &
    APP=$!
    PIDS+=("$APP")
}
close_window() { kill "$APP" 2>/dev/null; wait "$APP" 2>/dev/null; }
sway() { SWAYSOCK=$(ls "$SWAY_RUN"/sway-ipc.*.sock | head -1) "$(dirname "$SWAY")/swaymsg" "$@"; }
# Top of the usable area of the first output: the bar's height while it reserves space.
reserved() { sway -t get_workspaces -r | jq '[.[] | select(.output == "HEADLESS-1")][0].rect.y'; }
# Qt's scene warnings are not in `shell errors`: look for them in the instance's own log.
no_loops() { expect "no binding loop while the bar is hidden and shown ($1)" bash -c '! grep -q "Binding loop" "$1"' _ "$LOG"; }
bar_visible() { status | jq '.bars[] | select(.screen == "HEADLESS-1") | .visible'; }

echo "FR-BAR-02 / 04: default lists and the session modules"
fixtures "$F"
N3_HERE=$HERE
HERE=$N3_HERE/../m0 # bus.sh looks for ctl.py there
up session ppd
HERE=$N3_HERE
EXTRA_ENV+=(T_PROC="$F/proc" T_SYS="$F/sys")
start session - - harness || exit 1
ready || bad "the bar did not come up"
check "default lists" '.config.monitors.default.modules | .left == ["menu","workspaces","window"] and .center == ["cputemp","memory","cpu","fade-out","power","fade-in","time","date","network","bluetooth"] and .right == ["mpris","audio","backlight","battery","fade-out","notifications","powermenu"]' "$(status)"
TONES='.date == "b" and .time == "c" and .power == "accent" and .menu == "none" and .window == "none" and .powermenu == "none"'
for _ in $(seq 1 50); do status | jq -e ".bars[0].blocks | map({(.id): .tone}) | add | $TONES" >/dev/null 2>&1 && break; sleep 0.1; done
check "each block in shell status carries its tone" "$TONES" "$(status | jq -c '.bars[0].blocks | map({(.id): .tone}) | add')"
shows "menu shows its glyph" menu ".shown and .text == \"$(glyph F40E)\""
shows "powermenu shows its glyph, in the accent colour" powermenu ".shown and .text == \"$(glyph 23FB)\" and .color == \"#68dddd\""
shows "window says Desktop without a window" window '.shown and .text == "Desktop"'
window 'Alkshell test <b>window</b>'
shows "window shows the focused window's title, as plain text" window '.text == "Alkshell test <b>window</b>"'
close_window
shows "and Desktop again when it closes" window '.text == "Desktop"'
window "$(printf 'x%.0s' $(seq 1 60))"
shows "a long title is cut to 50 characters, the last one an ellipsis" window '(.text | length) == 50 and (.text | endswith("…"))'
close_window
EXTRA_ENV=()

echo "FR-BAR-05: groups and dividers with the default lists"
block() { ipc harness block "$1" "${2:-}"; }
dividers() { check "$1: $3 | $4" ".open == \"$(printf '%b' "$3")\" and .close == \"$(printf '%b' "$4")\"" "$(block "$2")"; }
printf 'cpu  600 0 200 1200 0 0 0 0 0 0\n' >"$F/proc/stat" # cpu shows from its second sample
wait_module cpu '.shown' || bad "cpu did not show"
dividers "a flat block has none" menu "" ""
dividers "cputemp opens the centre group" cputemp '\uE0B6' ""
dividers "memory, same group" memory '\uE0B6' ""
dividers "cpu closes it before the fade-out" cpu '\uE0B6' '\u2593\u2592'
dividers "the power logo alone between the two cuts" power '\\uE0B6' '\\uE0B4'
dividers "time opens with the fade-in" time '\u2592\u2593' ""
dividers "date, same group: U+E0B4 between them" date '\uE0B4' '\uE0B4'
dividers "no battery: its fade-out goes with it" backlight '\uE0B6' '\uE0B4'
check "menu has no background" '.background == "#00000000"' "$(block menu)"
check "no warning for the reserved words" '.errors | map(select(.code == "unknown-module")) == []' "$(errors_raw)"

echo "Hover (style.css, module by module): only blocks a click does something on"
over_block() { ipc harness pointer "$1" "$2" "" >/dev/null; }
over_block date true
check "date (popout): the text changes" '.color == "#bfcdedeb"' "$(ipc harness module date "")"
check "and the background does not" '.highlighted and .background == "#122131" and .radius == 0' "$(block date)"
over_block date false
check "back to normal" '.color == "#dbf7f5"' "$(ipc harness module date "")"
over_block menu true
check "menu (opens the launcher): the text changes" '.highlighted and .background == "#00000000"' "$(block menu)"
over_block menu false
over_block power true
check "the power logo does not change" '.highlighted == false and .background == "#68dddd"' "$(block power)"
over_block power false

echo "FR-BAR-04 / FR-BAR-09: menu.activate without an action opens the launcher, and closes it"
check "opens the launcher" '.ok == true and .id == "launcher"' "$(ipc menu activate)"
check "it is open" '.popout.id == "launcher"' "$(status)"
check "again closes it" '.ok == true and .closed == true' "$(ipc menu activate)"

echo "FR-BAR-06: bar.close / open / toggle"
check "visible at start, reserving its height" ". == 42" "$(reserved)"
check "close" '. == {ok: true, monitor: "HEADLESS-1", visible: false}' "$(ipc bar close "")"
sleep 0.5
check "status says hidden" '. == false' "$(bar_visible)"
check "the space is released" '. == 0' "$(reserved)"
check "close again changes nothing" '.ok and .visible == false' "$(ipc bar close HEADLESS-1)"
check "a popout cannot be opened on a hidden bar" '.ok == false and (.error | test("hidden"))' "$(ipc popout open date "")"
check "toggle shows it" '.ok and .visible == true' "$(ipc bar toggle "")"
sleep 0.5
check "and it reserves its height again" '. == 42' "$(reserved)"
check "an unknown monitor is an error" '.ok == false' "$(ipc bar toggle NOPE-1)"
check "that changes nothing" '. == true' "$(bar_visible)"
check "hiding the bar closes its popout" '.ok' "$(ipc popout open date "")"
sleep 0.5
ipc bar close "" >/dev/null
sleep 0.3
check "no popout left" '.popout == null' "$(status)"
expect "with its reason in the log" grep -q '\[popout\] close id=date monitor=HEADLESS-1 reason=bar-hidden' <<<"$(clean)"
ipc bar open "" >/dev/null
no_loops "close, open, toggle"
stop
unset DBUS_SYSTEM_BUS_ADDRESS
EXTRA_ENV=()

echo "FR-BAR-05: without power-profiles-daemon the two cuts around the logo are dropped"
start noppd - - harness || exit 1
ready || bad "the bar did not come up"
sleep 1.5
check "no power block" '.shown == false' "$(ipc harness module power "")"
check "cpu does not close the group" '.close == ""' "$(ipc harness block cpu "")"
check "and time joins it with the normal divider" ".open == \"$(printf '%b' '\\uE0B6')\"" "$(ipc harness block time "")"
stop

printf '%s\n' '{ "version": 1, "monitors": { "default": { "visibility": "onDemand" } }, "modules": { "menu": { "action": { "type": "exec", "argv": ["touch", "'"$WORK"'/menu-ran"] } }, "powermenu": { "action": { "type": "exec", "argv": ["true"] } } } }' >"$WORK/config-ondemand.json"
echo "FR-BAR-06: onDemand starts hidden; FR-BAR-09: menu.activate runs the configured action"
start ondemand "$WORK/config-ondemand.json" - harness || exit 1
ready || bad "the bar did not come up"
check "starts hidden" '. == false' "$(bar_visible)"
check "and reserves nothing" '. == 0' "$(reserved)"
check "open" '.ok and .visible' "$(ipc bar open "")"
sleep 0.5
check "shown" '. == 42' "$(reserved)"
check "menu.activate" '. == {ok: true}' "$(ipc menu activate)"
ipc harness pointer menu true "" >/dev/null
check "with an action menu changes its text" '.color == "#bfcdedeb"' "$(ipc harness module menu "")"
check "and not its background" '.background == "#00000000"' "$(ipc harness block menu "")"
ipc harness pointer powermenu true "" >/dev/null
check "powermenu takes the hover background, rounded" '.background == "#16283a" and .radius == 16' "$(ipc harness block powermenu "")"
check "and keeps its accent glyph" '.color == "#68dddd"' "$(ipc harness module powermenu "")"
poll 3 test -e "$WORK/menu-ran" && ok "the action ran" || bad "the action did not run"
no_loops "onDemand"
stop

echo "FR-BAR-06: auto"
printf '%s\n' '{ "version": 1, "monitors": { "default": { "visibility": "auto", "hideDelay": 800 } } }' >"$WORK/config-auto.json"
start auto "$WORK/config-auto.json" - harness || exit 1
ready || bad "the bar did not come up"
over() { ipc harness pointer "$1" "$2" "" >/dev/null; }
check "starts hidden" '. == false' "$(bar_visible)"
check "a popout cannot be opened on it" '.ok == false' "$(ipc popout open date "")"
over edge true
sleep 0.4
check "the pointer on the top edge shows it" '. == true' "$(bar_visible)"
check "without reserving space" '. == 0' "$(reserved)"
sleep 1.2
check "and it stays while the pointer is on the edge" '. == true' "$(bar_visible)"
over bar true
over edge false
sleep 1.2
check "or over the bar" '. == true' "$(bar_visible)"
over bar false
sleep 0.3
check "still shown before hideDelay" '. == true' "$(bar_visible)"
sleep 1
check "hidden hideDelay after the pointer left" '. == false' "$(bar_visible)"
check "bar.open shows it" '.ok and .visible' "$(ipc bar open "")"
sleep 1.4
check "and it hides again after hideDelay" '. == false' "$(bar_visible)"
ipc bar open "" >/dev/null
check "with a popout open" '.ok' "$(ipc popout open date "")"
sleep 1.6
check "it does not hide" '. == true' "$(bar_visible)"
ipc popout close >/dev/null
sleep 1.4
check "and hides once it is closed" '. == false' "$(bar_visible)"
check "bar.toggle shows it" '.visible' "$(ipc bar toggle "")"
check "bar.close hides it at once" '.visible == false' "$(ipc bar close "")"
no_loops "auto"
stop

echo "FR-BAR-08: with the bar hidden for 60 s there is no poll"
fixtures "$F"
EXTRA_ENV=(T_PROC="$F/proc" T_SYS="$F/sys")
start hidden "$WORK/config-indicators.json" - harness || exit 1
ready || bad "the bar did not come up"
sleep 2
for m in cputemp memory cpu backlight; do expect "$m polls while the bar is shown" test "$(polls $m)" -ge 1; done
ipc bar close "" >/dev/null
sleep 1
before=$(log_count '[poll] ')
sleep 60
check "no poll line in 60 s with the bar hidden" ". == $before" "$(log_count '[poll] ')"
ipc bar open "" >/dev/null
sleep 2
expect "polling resumes when it is shown" test "$(log_count '[poll] ')" -ge $((before + 4))
shows "with fresh values" memory '.shown'
check "no warnings or errors" '.errors == []' "$(errors)"
no_loops "hidden for 60 s"
stop
EXTRA_ENV=()

echo "FR-BAR-03: the desktop's secondary bar comes from config.json"
sway create_output >/dev/null
sway output HEADLESS-2 mode 900x600 position 1280 0 >/dev/null
printf '%s\n' '{ "version": 1, "monitors": { "HEADLESS-2": { "modules": { "left": ["workspaces"], "center": ["window"], "right": ["monitor", "usb"] } } } }' >"$WORK/config-secondary.json"
start secondary "$WORK/config-secondary.json" - harness || exit 1
ready || bad "the bars did not come up"
for m in monitor:F0379 usb:F02CA; do
    check "the secondary bar has ${m%:*}" ".shown and .text == \"$(glyph ${m#*:})\"" "$(ipc harness module "${m%:*}" HEADLESS-2)"
done
check "monitor has no background" '.background == "#00000000" and .open == ""' "$(ipc harness block monitor HEADLESS-2)"
check "and the window title" '.shown and .text == "Desktop"' "$(ipc harness module window HEADLESS-2)"
check "not the main bar's modules" '.ok == false' "$(ipc harness module powermenu HEADLESS-2)"
check "and the main bar has no usb" '.ok == false' "$(ipc harness module usb HEADLESS-1)"
check "bar.close acts on one monitor only" '.monitor == "HEADLESS-2"' "$(ipc bar close HEADLESS-2)"
check "the other stays shown" '[.bars[] | {(.screen): .visible}] | add == {"HEADLESS-1": true, "HEADLESS-2": false}' "$(status)"
check "bar.open shows it again" '.visible' "$(ipc bar open HEADLESS-2)"
sleep 0.5
no_loops "two monitors"
stop
sway output HEADLESS-2 unplug >/dev/null

echo "FR-CONF-11: a monitor is unplugged and plugged back with the tooltip hidden and shown"
# As the unit: a crash ends the process (with Quickshell's handler it would relaunch itself, same PID).
EXTRA_ENV=(QS_DISABLE_CRASH_HANDLER=1)
start hotplug "$WORK/config-tooltip.json" - harness || exit 1
ready || bad "the bar did not come up"
STARTED=$(awk '{print $22}' "/proc/$PID/stat")
bar_count() { status | jq '.bars | length' 2>/dev/null; }
wait_bars() { local i; for i in $(seq 1 100); do [ "$(bar_count)" = "$1" ] && return 0; sleep 0.1; done; return 1; }
same_process() { [ "$(awk '{print $22}' "/proc/$PID/stat" 2>/dev/null)" = "$STARTED" ]; }
for state in hidden shown; do
    before=$(sway -t get_outputs -r | jq -r '.[].name' | sort)
    sway create_output >/dev/null
    out=$(comm -13 <(echo "$before") <(sway -t get_outputs -r | jq -r '.[].name' | sort) | head -1)
    sway output "$out" mode 900x600 position 1280 0 >/dev/null
    expect "a bar appears on the new monitor (tooltip $state)" wait_bars 2
    if [ "$state" = shown ]; then
        ipc harness hover time "$out" >/dev/null
        for _ in $(seq 1 40); do ipc harness state time "$out" | jq -e '.shown == true' >/dev/null && break; sleep 0.05; done
        check "its tooltip is up before the monitor goes" '.shown == true and .mapped == true' "$(ipc harness state time "$out")"
    fi
    sway output "$out" unplug >/dev/null
    expect "the bar of the unplugged monitor goes away (tooltip $state)" wait_bars 1
    expect "the shell is still the same process" same_process
    check "shell status answers with the remaining bar" '[.bars[].screen] == ["HEADLESS-1"]' "$(status)"
    expect "no crash line in the log" bash -c '! sed "s/\x1b\[[0-9;]*m//g" "$1" | grep -qiE "segmentation|sigsegv|crashed"' _ "$LOG"
done
ipc harness hover time HEADLESS-1 >/dev/null
for _ in $(seq 1 40); do ipc harness state time HEADLESS-1 | jq -e '.shown == true' >/dev/null && break; sleep 0.05; done
check "the tooltip of the remaining bar still works" '.shown == true' "$(ipc harness state time HEADLESS-1)"
sleep 0.3
check "no warnings or errors" '.errors == []' "$(errors)"
# The unit stops the shell with `quickshell kill`, with a tooltip up and two monitors.
sway create_output >/dev/null
sway output "$(sway -t get_outputs -r | jq -r '.[].name' | sort -V | tail -1)" mode 900x600 position 1280 0 >/dev/null
wait_bars 2
XDG_RUNTIME_DIR=$RUNTIME "$QUICKSHELL" kill --pid "$PID" >/dev/null
for _ in $(seq 1 100); do kill -0 "$PID" 2>/dev/null || break; sleep 0.1; done
if kill -0 "$PID" 2>/dev/null; then bad "the shell did not stop with quickshell kill"; stop; else
    wait "$PID"
    RC=$?
    check "quickshell kill with a tooltip up ends the shell with exit code 0" ". == 0" "$RC"
fi
EXTRA_ENV=()
sway -t get_outputs -r | jq -r '.[].name | select(. != "HEADLESS-1")' | while read -r o; do sway output "$o" unplug >/dev/null; done
