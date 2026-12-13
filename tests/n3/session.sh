# `bar show` needs `--`: Quickshell's CLI reads a bare `show` as its own `ipc show` subcommand.
# Stage B: the session modules (FR-BAR-04), the bar's visibility (FR-BAR-06, FR-BAR-09), polling with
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
bar_visible() { status | jq '.bars[] | select(.screen == "HEADLESS-1") | .visible'; }

echo "FR-BAR-02 / 04: default lists and the session modules"
start session - - harness || exit 1
ready || bad "the bar did not come up"
check "default lists" '.config.monitors.default.modules.left == ["menu","workspaces","window"] and .config.monitors.default.modules.right == ["backlight","battery","powermenu"]' "$(status)"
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

echo "FR-BAR-09: menu.activate without an action"
R=$(ipc menu activate)
check "answers ok false" '.ok == false and (.error | test("not configured"))' "$R"

echo "FR-BAR-06: bar.hide / show / toggle"
check "visible at start, reserving its height" ". == 42" "$(reserved)"
check "hide" '. == {ok: true, monitor: "HEADLESS-1", visible: false}' "$(ipc bar hide "")"
sleep 0.5
check "status says hidden" '. == false' "$(bar_visible)"
check "the space is released" '. == 0' "$(reserved)"
check "hide again changes nothing" '.ok and .visible == false' "$(ipc bar hide HEADLESS-1)"
check "a popout cannot be opened on a hidden bar" '.ok == false and (.error | test("hidden"))' "$(ipc popout open date "")"
check "toggle shows it" '.ok and .visible == true' "$(ipc bar toggle "")"
sleep 0.5
check "and it reserves its height again" '. == 42' "$(reserved)"
check "an unknown monitor is an error" '.ok == false' "$(ipc bar toggle NOPE-1)"
check "that changes nothing" '. == true' "$(bar_visible)"
check "hiding the bar closes its popout" '.ok' "$(ipc popout open date "")"
sleep 0.5
ipc bar hide "" >/dev/null
sleep 0.3
check "no popout left" '.popout == null' "$(status)"
expect "with its reason in the log" grep -q '\[popout\] close id=date monitor=HEADLESS-1 reason=bar-hidden' <<<"$(clean)"
ipc -- bar show "" >/dev/null
stop

printf '%s\n' '{ "version": 1, "monitors": { "default": { "visibility": "onDemand" } }, "modules": { "menu": { "action": { "type": "exec", "argv": ["touch", "'"$WORK"'/menu-ran"] } } } }' >"$WORK/config-ondemand.json"
echo "FR-BAR-06: onDemand starts hidden; FR-BAR-09: menu.activate runs the configured action"
start ondemand "$WORK/config-ondemand.json" - harness || exit 1
ready || bad "the bar did not come up"
check "starts hidden" '. == false' "$(bar_visible)"
check "and reserves nothing" '. == 0' "$(reserved)"
check "show" '.ok and .visible' "$(ipc -- bar show "")"
sleep 0.5
check "shown" '. == 42' "$(reserved)"
check "menu.activate" '. == {ok: true}' "$(ipc menu activate)"
poll 3 test -e "$WORK/menu-ran" && ok "the action ran" || bad "the action did not run"
stop

echo "FR-BAR-08: with the bar hidden for 60 s there is no poll"
fixtures "$F"
EXTRA_ENV=(T_PROC="$F/proc" T_SYS="$F/sys")
start hidden "$WORK/config-indicators.json" - harness || exit 1
ready || bad "the bar did not come up"
sleep 2
for m in cputemp memory cpu backlight; do expect "$m polls while the bar is shown" test "$(polls $m)" -ge 1; done
ipc bar hide "" >/dev/null
sleep 1
before=$(log_count '[poll] ')
sleep 60
check "no poll line in 60 s with the bar hidden" ". == $before" "$(log_count '[poll] ')"
ipc -- bar show "" >/dev/null
sleep 2
expect "polling resumes when it is shown" test "$(log_count '[poll] ')" -ge $((before + 4))
shows "with fresh values" memory '.shown'
check "no warnings or errors" '.errors == []' "$(errors)"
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
check "and the window title" '.shown and .text == "Desktop"' "$(ipc harness module window HEADLESS-2)"
check "not the main bar's modules" '.ok == false' "$(ipc harness module powermenu HEADLESS-2)"
check "and the main bar has no usb" '.ok == false' "$(ipc harness module usb HEADLESS-1)"
check "bar.hide acts on one monitor only" '.monitor == "HEADLESS-2"' "$(ipc bar hide HEADLESS-2)"
check "the other stays shown" '[.bars[] | {(.screen): .visible}] | add == {"HEADLESS-1": true, "HEADLESS-2": false}' "$(status)"
stop
sway output HEADLESS-2 unplug >/dev/null
