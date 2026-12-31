#!/usr/bin/env bash
# M0 stage 2 automated tests (T, M): popouts, the power module and its popout, the `popout` IPC
# target and the per-module action, with the real shell on a headless sway and a private D-Bus
# with a dbusmock power-profiles-daemon (tests/m0/bus.sh).
#
# Environment: QUICKSHELL, SHELL_DIR, COMPOSITOR=sway, SWAY, GRIM, FONTCONFIG_FILE (tests/lib.sh).
# Needs on PATH: bash, coreutils, jq, grep, sed, python3 with python-dbusmock and dbus-python,
# dbus (dbus-daemon, dbus-monitor) and systemd (busctl).
#
# Not covered here (Hyprland only, stage 4): FR-MENU-02..05 and 07 with the real focus grab and
# keyboard, and the click-on-another-module case of FR-MENU-17. The headless sway has no pointer
# and no hyprland_focus_grab_v1: the controller logic is exercised through the `harness` target
# (tests/m0/popouts-fixtures/harness.qml).
set -u

HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=../lib.sh
source "$HERE/../lib.sh"
# shellcheck source=bus.sh
source "$HERE/bus.sh"
if [ "$COMPOSITOR" != sway ]; then
    echo "skipped: needs COMPOSITOR=sway"
    exit 0
fi
clean() { sed 's/\x1b\[[0-9;]*m//g' "$LOG"; }
log_has() { clean | grep -qF -- "$1"; }
log_count() { clean | grep -cF -- "$1"; }
shot() { python3 -I "$HERE/shot.py" "$@"; }
mock_profile() { ctl get | jq -r .ActiveProfile; }
mock_is() { [ "$(mock_profile)" = "$1" ]; }
caps_ready() { ipc shell capabilities | jq -e '.capabilities.power.ready == true'; }
# Popout events in order: "open power HEADLESS-1", "close power HEADLESS-1 replaced", ...
events() { clean | sed -nE 's/.*\[popout\] (open|close) id=([^ ]+) monitor=([^ ]+)( reason=(.*))?$/\1 \2 \3 \5/p' | sed 's/ *$//'; }
# Largest number of popouts open at once in the event list (must be 1).
max_open() { events | awk '$1=="open"{n++; if(n>m)m=n} $1=="close"{n--} END{print m+0}'; }
popout() { ipc harness popout; }
tap() { ipc harness tap "$1" "${2:-}"; }
# Waits for the bar and the power module (the mock answered) in the instance just started.
ready() {
    poll 10 caps_ready || bad "the power adapter did not become ready"
    poll 10 bash -c "XDG_RUNTIME_DIR=$RUNTIME $QUICKSHELL ipc --pid $PID call shell status | jq -e '.modules | index(\"power\")'" || true
}
# Waits for a popout window to be up: `harness popout` is not null.
open_wait() { poll 5 bash -c "XDG_RUNTIME_DIR=$RUNTIME $QUICKSHELL ipc --pid $PID call harness popout | jq -e '. != null'"; }

# A throwaway overlay: the real shell.qml plus the `harness` target, a second popout `test` in the
# registry and its file.
mkharness() {
    local d=$WORK/harness
    rm -rf "$d"
    mkdir -p "$d/popouts"
    python3 - "$SHELL_DIR" "$d" "$HERE" <<'PY' || exit 2
import sys
shell, out, here = sys.argv[1:4]
s = open(shell + "/shell.qml").read()
s = s.replace("import Quickshell\n", "import Quickshell\nimport Quickshell.Io\n", 1)
i = s.rindex("}")
s = s[:i].rstrip("\n") + "\n" + open(here + "/popouts-fixtures/harness.qml").read()
open(out + "/shell.qml", "w").write(s)
r = open(shell + "/popouts/registry.js").read()
power = 'power: { file: "PowerPopout.qml", module: "power", width: 260 },'
r = r.replace(power, power + '\n    test: { file: "TestPopout.qml", module: "test", width: 180 },\n    broken: { file: "Broken.qml", module: "broken", width: 180 },')
assert "TestPopout" in r
open(out + "/popouts/registry.js", "w").write(r)
PY
    cp "$HERE/popouts-fixtures/TestPopout.qml" "$HERE/popouts-fixtures/Broken.qml" "$d/popouts/"
    # The fake clock replaces services/Clock.qml; "no" keeps the real one (one test uses it).
    if [ "${FAKE_CLOCK:-yes}" = yes ]; then
        mkdir -p "$d/services"
        cp "$HERE/popouts-fixtures/Clock.qml" "$d/services/"
    fi
    HARNESS_DIR=$d
}
mkharness
setnow() { ipc harness setNow "$1" >/dev/null; }
# Expected weeks (Monday first, 0 outside the month) and the English month name, from Python's calendar.
cal_weeks() { python3 -I -c 'import calendar,json,sys; print(json.dumps(calendar.monthcalendar(int(sys.argv[1]), int(sys.argv[2]))))' "$1" "$2"; }
cal_name() { python3 -I -c 'import calendar,sys; print(calendar.month_name[int(sys.argv[1])])' "$1"; }
# The calendar popout, as shown: the content description.
cal() { ipc harness popout | jq -c .rows; }
close_wait() { poll 5 bash -c "XDG_RUNTIME_DIR=$RUNTIME $QUICKSHELL ipc --pid $PID call harness popout | jq -e '. == null'"; }

# A configuration file in $WORK: cfg <name> <json>
cfg() { printf '%s\n' "$2" >"$WORK/$1.json"; echo "$WORK/$1.json"; }

# =========================================================================
echo "FR-MENU-11 / FR-POL-03: with ppd the power module loads; without it, no module, a warning, the rest loads"
up main full
start gate - - harness || exit 1
ready
S=$(status)
check "power is loaded next to the other modules" '.modules | index("power") != null and index("time") != null' "$S"
check "no capability warning with ppd" '[.errors[] | select(.code == "capability-missing" and .module == "power")] | length == 0' "$(errors_raw)"
stop
up none none
start nogate - - harness || exit 1
sleep 1
S=$(status)
check "without ppd: power is not loaded, the rest is" '(.modules | index("power")) == null and (.modules | index("time")) != null and (.modules | index("battery")) != null' "$S"
check "without ppd: one capability-missing warning for power" '[.errors[] | select(.code == "capability-missing" and .module == "power")] | length == 1 and .[0].level == "warn"' "$(errors_raw)"
check "without ppd: the bar exists" '.bars | length == 1' "$S"
R=$(ipc popout open power "")
check "without ppd: popout open power is refused" '.ok == false and (.error | contains("not available"))' "$R"
expect "without ppd: nothing was opened" test -z "$(events)"
stop

# =========================================================================
echo "FR-MENU-01: open and close are logged (info, id and monitor); exec action runs and opens nothing"
up main full
start events - - harness || exit 1
ready
R=$(ipc popout open power "")
check "open by IPC answers ok with the monitor" '.ok == true and .id == "power" and .monitor == "HEADLESS-1"' "$R"
expect "the open event is in the log" log_has "[popout] open id=power monitor=HEADLESS-1"
open_wait || bad "the popout window did not appear"
P=$(popout)
check "the popout window exists and shows the power list" '.id == "power" and .title == "Power" and (.rows | length) == 3' "$P"
R=$(ipc popout close)
check "close by IPC" '.ok == true and .closed == true' "$R"
expect "the close event is in the log with its reason" log_has "[popout] close id=power monitor=HEADLESS-1 reason=ipc"
check "closed: the popout does not exist" '. == null' "$(popout)"
R=$(ipc popout close)
check "closing with nothing open is not an error" '.ok == true and .closed == false' "$R"
stop
C=$(cfg exec '{ "version": 1, "modules": { "power": { "action": { "type": "exec", "argv": ["echo", "hello"] } } } }')
start exec "$C" - harness || exit 1
ready
tap power >/dev/null
sleep 0.5
expect "exec action: run is in the execution log" log_has '[exec] run ["systemd-run","--user","--quiet","--collect","--wait","--expand-environment=no","--","env","--","echo","hello"]'
check "exec action: no popout" '. == null' "$(popout)"
expect "exec action: no open event" test -z "$(events)"
stop

# =========================================================================
echo "FR-MENU-17 (IPC part): one popout open at a time, also across outputs"
start single - - harness || exit 1
ready
ipc popout open power "" >/dev/null
ipc popout open test "" >/dev/null
ipc popout open power "" >/dev/null
check "A then B then A: close of the current one comes first" '. == "open power HEADLESS-1\nclose power HEADLESS-1 replaced\nopen test HEADLESS-1\nclose test HEADLESS-1 replaced\nopen power HEADLESS-1"' "$(events | jq -Rs 'rtrimstr("\n")')"
check "never more than one open" '. == 1' "$(max_open)"
ipc popout close >/dev/null
R=$(ipc popout open power HEADLESS-1)
check "an explicit monitor is accepted" '.ok == true and .monitor == "HEADLESS-1"' "$R"
N=$(events | wc -l)
R=$(ipc popout open power NO-SUCH-OUTPUT)
check "an unknown monitor is refused" '.ok == false and (.error | contains("NO-SUCH-OUTPUT"))' "$R"
R=$(ipc popout open nothing "")
check "an unknown id is refused" '.ok == false and (.error | contains("unknown popout"))' "$R"
expect "refused calls changed nothing" test "$N" -eq "$(events | wc -l)"
R=$(ipc popout toggle power "")
check "toggle closes the open one" '.ok == true and .closed == true' "$R"
R=$(ipc popout toggle power "")
check "toggle opens it again" '.ok == true and .id == "power"' "$R"
stop


# =========================================================================
echo "FR-MENU-08: geometry by screenshot, +-1 px (popout 260 px wide, bar 1272 px wide at x = 4)"
# Left of the popout, in screen pixels, for a bar window of width W (the window starts at x = 4).
popout_box() { # <output> -> JSON bbox of the non-black pixels below the bar
    local f=$WORK/shot-$1.ppm
    WAYLAND_DISPLAY=$WAYLAND_SOCK "$GRIM" -o "$1" -t ppm "$f" && shot bbox "$f" 42
}
within() { jq -e --argjson want "$2" --argjson tol 1 "($1) as \$v | (\$v - \$want | fabs) <= \$tol" <<<"$3" >/dev/null 2>&1; }
# The geometry and colour checks are about the `power` block: its M0 neighbours are fixed here, so they
# do not move with the default lists (nor while an indicator changes width).
M0=$(cfg m0 '{ "version": 1, "monitors": { "default": { "modules": { "center": ["power", "time", "date"] } } } }')
start geo "$M0" - harness || exit 1
ready
ipc popout open power "" >/dev/null
open_wait
sleep 0.5
B=$(popout_box HEADLESS-1)
check "no button: hangs from the bottom edge of the bar (top at y = 42)" '.y0 >= 41 and .y0 <= 43' "$B"
check "no button: 260 px wide" '(.x1 - .x0 + 1) >= 259 and (.x1 - .x0 + 1) <= 261' "$B"
check "no button: centred on the monitor (1280 px: left at 510)" '.x0 >= 509 and .x0 <= 511' "$B"
ipc popout close >/dev/null
BTN=$(ipc harness button power "")
tap power >/dev/null
open_wait
sleep 0.5
B=$(popout_box HEADLESS-1)
# Centre of the button in screen pixels: bar window left (4) + x + width / 2; popout left = centre - 130.
WANT=$(jq -n --argjson b "$BTN" '4 + $b.x + $b.width / 2 - 130 | floor')
check "with button: centred under the button (left at $WANT)" ".x0 >= $WANT - 1 and .x0 <= $WANT + 1 and .y0 >= 41 and .y0 <= 43" "$B"
ipc popout close >/dev/null
stop

C=$(cfg left '{ "version": 1, "monitors": { "default": { "modules": { "left": ["power"], "center": ["time"], "right": ["battery"] } } } }')
start edge-left "$C" - harness || exit 1
ready
tap power >/dev/null
open_wait
sleep 0.5
check "button at the left edge: the popout is moved in, 4 px from the screen edge" '.x0 >= 3 and .x0 <= 5' "$(popout_box HEADLESS-1)"
stop
C=$(cfg right '{ "version": 1, "monitors": { "default": { "modules": { "left": ["workspaces"], "center": ["time"], "right": ["battery", "power"] } } } }')
start edge-right "$C" - harness || exit 1
ready
tap power >/dev/null
open_wait
sleep 0.5
B=$(popout_box HEADLESS-1)
check "button at the right edge: the popout is moved in, 4 px from the screen edge (right pixel 1275)" '.x1 >= 1274 and .x1 <= 1276' "$B"
stop
C=$(cfg wide '{ "version": 1, "popouts": { "power": { "width": 300 } } }')
start width "$C" - harness || exit 1
ready
ipc popout open power "" >/dev/null
open_wait
check "popouts.power.width is applied" '.width == 300' "$(popout)"
sleep 0.3
check "...and drawn" '(.x1 - .x0 + 1) >= 299 and (.x1 - .x0 + 1) <= 301' "$(popout_box HEADLESS-1)"
stop

echo "FR-MENU-08 / FR-MENU-17 with two outputs"
SWAYSOCK=$(ls "$SWAY_RUN"/sway-ipc.*.sock | head -1)
SWAYMSG=$(dirname "$SWAY")/swaymsg
SWAYSOCK=$SWAYSOCK "$SWAYMSG" create_output >/dev/null
SWAYSOCK=$SWAYSOCK "$SWAYMSG" output HEADLESS-2 mode 1024x600 position 1280 0 >/dev/null
start two - - harness || exit 1
ready
poll 5 bash -c "XDG_RUNTIME_DIR=$RUNTIME $QUICKSHELL ipc --pid $PID call shell status | jq -e '.bars | length == 2'" || bad "the second bar did not appear"
ipc popout open power HEADLESS-1 >/dev/null
open_wait
ipc popout open power HEADLESS-2 >/dev/null
sleep 0.5
check "opening on the other output closes the first (replaced), then opens" '. == "open power HEADLESS-1\nclose power HEADLESS-1 replaced\nopen power HEADLESS-2"' "$(events | jq -Rs 'rtrimstr("\n")')"
check "never two open" '. == 1' "$(max_open)"
check "the open popout is the one of HEADLESS-2" '.monitor == "HEADLESS-2"' "$(popout)"
B2=$(popout_box HEADLESS-2)
check "no button on output 2 (1024 px wide, bar 1016): centred, left at 4 + 508 - 130 = 382" '.x0 >= 381 and .x0 <= 383 and .y0 >= 41 and .y0 <= 43' "$B2"
check "output 1 shows no popout" '.empty == true' "$(popout_box HEADLESS-1)"
ipc popout close >/dev/null
tap power HEADLESS-2 >/dev/null
open_wait
sleep 0.5
BTN=$(ipc harness button power HEADLESS-2)
WANT=$(jq -n --argjson b "$BTN" '4 + $b.x + $b.width / 2 - 130 | floor')
check "with button on output 2: centred under the button (left at $WANT)" ".x0 >= $WANT - 1 and .x0 <= $WANT + 1" "$(popout_box HEADLESS-2)"
stop
SWAYSOCK=$SWAYSOCK "$SWAYMSG" output HEADLESS-2 unplug >/dev/null


# =========================================================================
echo "FR-BAR-05: colour of the power block and its dividers (+-2 per channel)"
start colours "$M0" - harness || exit 1
ready
sleep 0.5
grab "$WORK/bar.ppm"
ALL=$(shot runs "$WORK/bar.ppm" 8 68DDDD 2)
check "one accent (#68DDDD) block on the bar: a body wider than 20 px, dividers around it" '[.[] | select(.[1] - .[0] + 1 >= 20)] | length == 1 and (.[-1][1] - .[0][0] + 1) <= 90' "$ALL"
X0=$(jq '.[0][0]' <<<"$ALL")
X1=$(jq '.[-1][1]' <<<"$ALL")
check "right of the block: the next block's colour, tone c (#1C2D3E)" '. == true' "$(shot runs "$WORK/bar.ppm" 8 1C2D3E 2 | jq -c --argjson x $((X1 + 4)) 'any(.[]; .[0] <= $x and .[1] >= $x)')"
check "left of the block: the bar background, #0A131D at 80% over black (about 8,15,23)" '.[0] >= 6 and .[0] <= 10 and .[1] >= 13 and .[1] <= 17 and .[2] >= 21 and .[2] <= 25' "$(shot px "$WORK/bar.ppm" $((X0 - 4)) 8)"
DARK=false
for y in 14 16 18 20 22 24 26 28; do
    shot runs "$WORK/bar.ppm" $y 0A131D 2 | jq -e --argjson a "$X0" --argjson b "$X1" 'any(.[]; .[0] >= $a and .[1] <= $b)' >/dev/null && DARK=true
done
check "the logo is drawn in the dark text colour (#0A131D) inside the block" '. == true' "$DARK"
stop
C=$(cfg tones '{ "version": 1, "modules": { "time": { "tone": "accent" } } }')
start tone "$C" - harness || exit 1
ready
check "tone accent is accepted by the schema" '.config.modules.time.tone == "accent"' "$(status)"
check "tone accent raises no warning" '[.errors[] | select(.code == "invalid")] | length == 0' "$(errors_raw)"
stop

# =========================================================================
echo "FR-MENU-13 / FR-POL-02, 03, 04: the power popout against the mock ppd"
up main full
start power - - harness || exit 1
ready
ipc popout open power "" >/dev/null
open_wait
P=$(popout)
check "lists the policies of the system, the active one marked (power-saver)" '[.rows[] | .policy] == ["power-saver","normal","performance"] and [.rows[] | select(.active) | .policy] == ["power-saver"]' "$P"
check "labels are the English UI text" '[.rows[] | .label] == ["Power saver","Normal","Performance"]' "$P"
check "the keyboard cursor starts on the active policy" '[.rows[] | select(.selected) | .policy] == ["power-saver"]' "$P"
ipc harness key Down >/dev/null
check "Down moves the cursor to normal" '[.rows[] | select(.selected) | .policy] == ["normal"]' "$(ipc harness popout | jq -c .)"
check "...without changing the active policy yet" '[.rows[] | select(.active) | .policy] == ["power-saver"]' "$(ipc harness popout)"
M=$(mon_size)
ipc harness key Return >/dev/null
poll 5 mock_is balanced && ok "Return applies it: the mock received normal (balanced)" || bad "the mock did not receive the policy" "ActiveProfile: $(mock_profile)"
expect "...through a bus Set call" test "$(sets_since "$M")" -ge 1
poll 5 bash -c "XDG_RUNTIME_DIR=$RUNTIME $QUICKSHELL ipc --pid $PID call harness popout | jq -e '[.rows[] | select(.active) | .policy] == [\"normal\"]'" && ok "the mark follows: normal is active" || bad "the mark did not move to normal" "$(popout)"
ctl set-active performance
poll 5 bash -c "XDG_RUNTIME_DIR=$RUNTIME $QUICKSHELL ipc --pid $PID call harness popout | jq -e '[.rows[] | select(.active) | .policy] == [\"performance\"]'" && ok "a change made outside the shell shows in the mark (performance)" || bad "the mark did not follow the mock" "$(popout)"
ipc harness key Down >/dev/null
ipc harness key Down >/dev/null
check "the cursor does not wrap past the last policy" '[.rows[] | select(.selected) | .policy] == ["performance"]' "$(popout)"
ctl drop performance
poll 5 bash -c "XDG_RUNTIME_DIR=$RUNTIME $QUICKSHELL ipc --pid $PID call harness popout | jq -e '[.rows[] | .policy] == [\"power-saver\",\"normal\"]'" && ok "a policy the system stops offering disappears from the list" || bad "performance is still listed" "$(popout)"
check "...and the active mark is not on a policy that is not listed" '[.rows[] | select(.active)] | length == 0 or ([.[].policy] | all(. != "performance"))' "$(popout)"
ipc harness key Escape >/dev/null
expect "Escape closes (logic)" log_has "[popout] close id=power monitor=HEADLESS-1 reason=escape"
stop

# =========================================================================
echo "FR-MENU-01 / 04 (controller logic): toggle on the module, second tap closes, third opens"
up main full
start taps - - harness || exit 1
ready
tap power >/dev/null
tap power >/dev/null
tap power >/dev/null
check "open, close by the second tap (reason toggle), open again" '. == "open power HEADLESS-1\nclose power HEADLESS-1 toggle\nopen power HEADLESS-1"' "$(events | jq -Rs 'rtrimstr("\n")')"
ipc popout close >/dev/null

echo "FR-MENU-05 / 06 (controller logic, no grab, no active window): nothing to restore, no error"
expect "info at open: no active window, nothing will be restored" log_has "[focus] no active window when the popout opened; nothing will be restored"
ipc popout open power "" >/dev/null
ipc harness grabCleared >/dev/null
sleep 0.5
expect "grab-cleared closes with its reason" log_has "[popout] close id=power monitor=HEADLESS-1 reason=grab-cleared"
expect "after 150 ms the restore step finds nothing saved and says so (info)" log_has "[focus] grab cleared; no saved window, nothing restored"
check "no warning and no error in the shell log" '.log | length == 0' "$(errors_raw | jq -c "$NO_SERVICES")"
expect "the toplevel manager was initialised at startup" log_has "[focus] toplevel manager initialized"
expect "...and the old once-per-boot note is gone" test "$(log_count '[focus] no focus grab was active')" -eq 0
check "the focus capability is published, grab not active" '.capabilities.focus.available == true and .capabilities.focus.grabActive == false and .capabilities.focus.activeWindow == false' "$(ipc shell capabilities)"
stop

# =========================================================================
echo "FR-MENU-09: a popout that cannot be created does not take the shell down"
start broken - - harness || exit 1
ready
R=$(ipc popout open broken "")
sleep 0.8
expect "the failure is logged as an error" grep -q "ERROR.*\[popout\] cannot create the popout window" <<<"$(clean)"
alive && ok "the shell is alive" || bad "the shell died"
check "no popout is left open" '. == null' "$(popout)"
expect "the open is closed with reason error" log_has "[popout] close id=broken monitor=HEADLESS-1 reason=error"
R=$(ipc popout open power "")
check "a working popout still opens afterwards" '.ok == true' "$R"
open_wait && ok "...and its window appears" || bad "the window did not appear"
stop

# =========================================================================
echo "FR-MENU-10: an action with error: on stdout is an error, exit code 4 is no connection"
STUB_BIN=$ROOT/tests/n1b/bin
C=$(cfg err '{ "version": 1, "modules": { "power": { "action": { "type": "exec", "argv": ["hyprctl", "dispatch", "err"] } } } }')
start act-err "$C" - harness || exit 1
ready
tap power >/dev/null
sleep 0.5
expect "the program and arguments are logged" log_has '[exec] run ["hyprctl","dispatch","err"]'
expect "error: on stdout is logged as an error" grep -q 'ERROR.*\[hyprland\] hyprctl dispatch \["err"\]: error: invalid dispatcher' <<<"$(clean)"
stop
C=$(cfg noconn '{ "version": 1, "modules": { "power": { "action": { "type": "exec", "argv": ["hyprctl", "dispatch", "noconn"] } } } }')
start act-noconn "$C" - harness || exit 1
ready
tap power >/dev/null
sleep 0.5
expect "exit code 4 is logged as no connection" grep -q 'ERROR.*\[hyprland\] hyprctl dispatch \["noconn"\]: no connection to Hyprland' <<<"$(clean)"
stop
C=$(cfg plain '{ "version": 1, "modules": { "power": { "action": { "type": "exec", "argv": ["false"] } } } }')
start act-plain "$C" - harness || exit 1
ready
tap power >/dev/null
sleep 0.5
expect "any other exec action goes through systemd-run (no hyprctl rule)" log_has '[exec] run ["systemd-run","--user","--quiet","--collect","--wait","--expand-environment=no","--","env","--","false"]'
stop
STUB_BIN=

# =========================================================================
echo "Schema: modules.<id>.action"
C=$(cfg noargv '{ "version": 1, "modules": { "power": { "action": { "type": "exec" } }, "time": { "action": { "type": "popout" } } } }')
start schema "$C" - harness || exit 1
ready
S=$(status)
E=$(errors_raw)
check "type exec without argv: the action is dropped" '(.config.modules.power.action // null) == null' "$S"
check "...with a warning naming the path and the reason" '.errors[] | select(.code == "invalid" and .path == "modules.power.action") | (.message | contains("requires a non-empty argv"))' "$E"
check "type popout on a module without a popout: discarded with a warning" '.errors[] | select(.code == "action-discarded" and .module == "time") | .path == "modules.time.action"' "$E"
tap time >/dev/null
tap power >/dev/null
expect "the discarded action does nothing; power keeps its default (popout)" test "$(events)" = "open power HEADLESS-1"
stop
C=$(cfg emptyargv '{ "version": 1, "modules": { "power": { "action": { "type": "exec", "argv": [] } } } }')
start schema2 "$C" - harness || exit 1
ready
check "an empty argv is invalid; the action is dropped" '(.config.modules.power.action // null) == null and ([.errors[] | select(.code == "invalid")] | length) >= 1' "$(errors_raw | jq -c '. + {config: ('"$(status | jq -c .config)"')}')"
stop
C=$(cfg okargv '{ "version": 1, "modules": { "power": { "action": { "type": "exec", "argv": ["echo", "x"] } } } }')
start schema3 "$C" - harness || exit 1
ready
check "exec with a valid argv is accepted without warnings" '.config.modules.power.action == {type:"exec",argv:["echo","x"]}' "$(status)"
check "...no issues" '[.errors[] | select(.code == "invalid")] | length == 0' "$(errors_raw)"
stop

# =========================================================================
echo "Calendar popout (date module): grid, names, navigation, today"
up main full
start cal - - harness || exit 1
ready
# Month grids: a month that starts on Sunday, one that starts on Monday, February of a leap year,
# and December (for the year change). The oracle is Python's calendar (Monday first).
for c in "2026-11-15 2026 11 starts on Sunday" "2026-06-10 2026 6 starts on Monday" "2028-02-10 2028 2 leap February (29 days)" "2026-12-10 2026 12 December"; do
    set -- $c
    setnow "${1}T12:00:00"
    ipc popout open date "" >/dev/null
    open_wait
    check "$2-$3 ($4 ${5:-} ${6:-} ${7:-}): every day sits where the Monday-first calendar puts it" ".weeks == $(cal_weeks "$2" "$3")" "$(cal)"
    check "...the shown month is $(cal_name "$3") $2 (frame title)" ".title == \"$(cal_name "$3") $2\"" "$(popout)"
    check "...weekday names are Mo Tu We Th Fr Sa Su" '.weekdays == ["Mo","Tu","We","Th","Fr","Sa","Su"]' "$(cal)"
    ipc popout close >/dev/null
    close_wait
done
setnow "2026-12-10T12:00:00"
ipc popout open date "" >/dev/null
open_wait
check "opens on the current month and marks today (10 December 2026)" '.year == 2026 and .month == 11 and .today == {year:2026,month:11,day:10} and .todayShown == true' "$(cal)"
ipc harness key Right >/dev/null
check "Right: next month across the year change (January 2027)" ".year == 2027 and .month == 0 and .weeks == $(cal_weeks 2027 1) and .todayShown == false" "$(cal)"
check "...frame title follows" '.title == "January 2027"' "$(popout)"
ipc harness key Left >/dev/null
ipc harness key Left >/dev/null
check "Left twice: November 2026" ".year == 2026 and .month == 10 and .weeks == $(cal_weeks 2026 11)" "$(cal)"
ipc harness key Return >/dev/null
check "Enter returns to the current month" '.year == 2026 and .month == 11 and .todayShown == true' "$(cal)"
for i in $(seq 1 12); do ipc harness key Left >/dev/null; done
check "twelve Lefts: December 2025" ".year == 2025 and .month == 11 and .weeks == $(cal_weeks 2025 12)" "$(cal)"
ipc harness key Return >/dev/null
ALL=true
for m in $(seq 1 12); do
    ipc harness key Right >/dev/null
    want=$(cal_name $(( ((11 + m) % 12) + 1 )))
    [ "$(popout | jq -r .title | sed 's/ [0-9]*$//')" = "$want" ] || { ALL=false; echo "       month $m: got $(popout | jq -r .title), want $want"; }
done
check "the twelve month names are in English, one after the other" '. == true' "$ALL"
ipc harness key Escape >/dev/null
expect "Escape closes, with its event" log_has "[popout] close id=date monitor=HEADLESS-1 reason=escape"
ipc popout open date "" >/dev/null
open_wait
check "reopened: it shows the current month again" '.year == 2026 and .month == 11' "$(cal)"
ipc popout close >/dev/null

echo "Calendar: today changes at midnight while the popout is open"
setnow "2026-12-31T23:59:00"
ipc popout open date "" >/dev/null
open_wait
check "before midnight: today is 31 December 2026 and is in the grid" '.today == {year:2026,month:11,day:31} and .todayShown == true' "$(cal)"
setnow "2027-01-01T00:00:00"
sleep 0.3
check "after midnight: today is 1 January 2027; the open month (December) no longer shows it" '.today == {year:2027,month:0,day:1} and .todayShown == false and .month == 11' "$(cal)"
ipc harness key Right >/dev/null
check "January 2027 now shows the new today" '.todayShown == true and .month == 0' "$(cal)"
ipc popout close >/dev/null
stop

echo "Calendar: names do not depend on the locale of the unit"
EXTRA_ENV+=(LANG=es_ES.UTF-8 LC_ALL=es_ES.UTF-8)
start cal-es - - harness || exit 1
ready
setnow "2026-03-05T12:00:00"
ipc popout open date "" >/dev/null
open_wait
check "with LANG/LC_ALL es_ES: English names and Monday first" '.title == "March 2026" and .weekdays == ["Mo","Tu","We","Th","Fr","Sa","Su"]' "$(popout | jq -c '{title} + .rows')"
stop
EXTRA_ENV=(DBUS_SYSTEM_BUS_ADDRESS="$ADDR")

echo "Calendar: the real clock (no fake) gives the system date"
FAKE_CLOCK=no mkharness
start cal-real - - harness || exit 1
ready
ipc popout open date "" >/dev/null
open_wait
Y=$(date +%Y) M=$(date +%-m) D=$(date +%-d)
check "today is the system date ($Y-$M-$D)" ".today == {year:$Y,month:$((M - 1)),day:$D} and .todayShown == true" "$(cal)"
stop
mkharness

echo "Calendar: FR-MENU-01 (events), click path, FR-MENU-17 (IPC), FR-MENU-08 (geometry)"
start calev - - harness || exit 1
ready
tap date >/dev/null
open_wait
expect "a click on the date module opens its popout (default action), with the event" log_has "[popout] open id=date monitor=HEADLESS-1"
sleep 0.5
BTN=$(ipc harness button date "")
B=$(popout_box HEADLESS-1)
WANT=$(jq -n --argjson b "$BTN" '4 + $b.x + $b.width / 2 - 140 | floor')
check "centred under the date button (left at $WANT), 280 px wide, hanging from the bar" ".x0 >= $WANT - 1 and .x0 <= $WANT + 1 and (.x1 - .x0 + 1) >= 279 and (.x1 - .x0 + 1) <= 281 and .y0 >= 41 and .y0 <= 43" "$B"
# FR-MENU-08 by the shell's own geometry line (global coordinates): the popout's centre minus the module's
# centre, +-1 px; the popout inside the monitor.
GEO=$(clean | sed -n 's/.*\[popout\] geometry id=date monitor=HEADLESS-1 module=\([0-9.,-]*\) popout=\([0-9.,-]*\)$/\1 \2/p' | tail -1)
MONW=$(ipc shell status | jq '.bars[0].width + 8')
echo "       geometry line: $GEO (monitor width $MONW)"
check "geometry line: popout centre == module centre (+-1 px) and inside the monitor" '.dx >= -1 and .dx <= 1 and .inside == true' "$(echo "$GEO" | awk -F'[ ,]' -v w="$MONW" '{ mx=$1+$3/2; px=$5+$7/2; printf "{\"dx\": %s, \"inside\": %s}\n", px-mx, ($5 >= 0 && $5+$7 <= w) ? "true" : "false" }')"
expect "FR-COMP-10: the popout was open 300 ms without the grab: a warning with id and monitor, no compositor branch" log_has "[popout] the focus grab is not active 300 ms after opening id=date monitor=HEADLESS-1"
check "shell status reports the open popout with its grab (requested after the first frame; not active under sway)" '.popout == {id: "date", monitor: "HEADLESS-1", grab: {requested: true, active: false}}' "$(ipc shell status)"
tap date >/dev/null
expect "the second click closes it (toggle)" log_has "[popout] close id=date monitor=HEADLESS-1 reason=toggle"
close_wait
check "shell status: no popout once closed" '.popout == null' "$(ipc shell status)"
ipc popout close >/dev/null
ipc popout open power "" >/dev/null
ipc popout open date "" >/dev/null
ipc popout open power "" >/dev/null
check "power, calendar, power: each opening closes the one before" '. == "open power HEADLESS-1\nclose power HEADLESS-1 replaced\nopen date HEADLESS-1\nclose date HEADLESS-1 replaced\nopen power HEADLESS-1"' "$(events | tail -n 5 | jq -Rs 'rtrimstr("\n")')"
check "never more than one open" '. == 1' "$(max_open)"
stop

# =========================================================================
echo "FR-MENU-09: 300 open/close cycles per popout; no warnings. The Pss series and the (b2) medians are informational (the memory criterion is measured on the real shell, tests/m0/local/memory.sh)"
pss() { awk '/^Pss:/ { print $2 }' "/proc/$PID/smaps_rollup"; }
# Median of the numbers on stdin (for an even count, the mean of the two middle ones, rounded down).
median() { sort -n | awk '{ v[NR] = $1 } END { print int((v[int((NR + 1) / 2)] + v[int(NR / 2) + 1]) / 2) }'; }
cycles() { # <popout id>
    local id=$1 n early=() late=() series=() E L
    start "cycles-$id" - - harness || exit 1
    ready
    for n in $(seq 1 300); do
        ipc popout open "$id" "" >/dev/null
        ipc popout close >/dev/null
        if [ "$n" -ge 141 ]; then series+=("$(pss)"); fi
        if [ "$n" -ge 141 ] && [ "$n" -le 150 ]; then early+=("${series[-1]}"); fi
        if [ "$n" -ge 291 ]; then late+=("${series[-1]}"); fi
    done
    E=$(printf '%s\n' "${early[@]}" | median)
    L=$(printf '%s\n' "${late[@]}" | median)
    echo "       $id: median Pss kB, cycles 141-150: $E, cycles 291-300: $L, difference: $((L - E))"
    echo "       $id: Pss per cycle 141-300: ${series[*]}"
    echo "       $id: (b2) difference of medians $((L - E)) kB (informational here; limit 512 kB on the real shell)"
    check "$id: no warnings or errors in the shell log" '.log | length == 0' "$(errors_raw)"
    expect "$id: 300 opens and 300 closes were logged" test "$(events | grep -c '^open')" -eq 300 -a "$(events | grep -c '^close')" -eq 300
    expect "$id: never more than one open" test "$(max_open)" -eq 1
    check "$id: closed at the end, no popout exists" '. == null' "$(popout)"
    stop
}
cycles power
cycles date

echo "  summary"
echo
echo "M0 popouts: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
