#!/usr/bin/env bash
# N3 automated tests (T), on a headless sway with the real shell.
#
# Stage 0: FR-BAR-11 tooltip (forced appearance; the hover itself, the focus and the memory are
# Hyprland-only: tests/n3/local/tooltip.sh).
#
# Environment: QUICKSHELL, SHELL_DIR, COMPOSITOR=sway, SWAY, GRIM, FONTCONFIG_FILE (tests/lib.sh).
# Needs on PATH: bash, coreutils, jq, grep, sed, python3.
set -u

HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=../lib.sh
source "$HERE/../lib.sh"
if [ "$COMPOSITOR" != sway ]; then
    echo "skipped: needs COMPOSITOR=sway"
    exit 0
fi
clean() { sed 's/\x1b\[[0-9;]*m//g' "$LOG"; }
log_count() { clean | grep -cF -- "$1"; }
nowms() { python3 -I -c 'import time; print(int(time.monotonic()*1000))'; }
ready() { # waits until the bar exists
    local i
    for i in $(seq 1 100); do
        status 2>/dev/null | jq -e '.bars | length > 0' >/dev/null 2>&1 && return 0
        sleep 0.1
    done
    return 1
}

# A throwaway overlay: the real shell.qml plus the `harness` target (imports it needs included).
mkharness() {
    local d=$WORK/harness
    rm -rf "$d"
    mkdir -p "$d"
    python3 - "$SHELL_DIR" "$d" "$HERE" <<'PY'
import sys
shell, out, here = sys.argv[1:4]
s = open(shell + "/shell.qml").read()
s = s.replace("import Quickshell\n", "import Quickshell\nimport Quickshell.Io\n", 1)
s = s.replace('import "theme"\n', 'import "theme"\nimport "modules/Format.js" as Format\n', 1)
i = s.rindex("}")
s = s[:i].rstrip("\n") + "\n" + open(here + "/harness.qml").read() + "}\n"
# Fixture trees for /proc and /sys, when the test sets them.
start = "        Log.info(\"shell\", \"starting\");\n"
assert start in s
s = s.replace(start, "        Paths.proc = Quickshell.env(\"T_PROC\") || Paths.proc;\n        Paths.sys = Quickshell.env(\"T_SYS\") || Paths.sys;\n" + start, 1)
open(out + "/shell.qml", "w").write(s)
PY
    HARNESS_DIR=$d
}
mkharness
SHOT=$HERE/../m0/shot.py

# =========================================================================
echo "FR-BAR-11: tooltip of the time module"
# Fixed neighbours: the tooltip is placed when it appears and does not follow its block, and with the
# default lists `cpu` shows up 1 s after the start and moves the centre zone (38 px here).
printf '%s\n' '{ "version": 1, "monitors": { "default": { "modules": { "center": ["power", "time", "date"] } } } }' >"$WORK/config-tooltip.json"
start tooltip "$WORK/config-tooltip.json" - harness || exit 1
ready || bad "the bar did not come up"
S=$(ipc harness state time "")
check "the time block exposes a tooltip text" '.ok == true and (.tooltipText | test("^(0[1-9]|1[0-2]):[0-5][0-9] (AM|PM)$"))' "$S"
check "the tooltip is not shown before any hover" '.shown == false' "$S"
check "its popup is mapped from the start (transparent, nothing drawn)" '.mapped == true' "$S"
# The 12 h text, as Waybar's {:%I:%M %p}: zero-padded hour, 12 for midnight and noon.
check "19:55 -> 07:55 PM" '. == "07:55 PM"' "$(ipc harness format12 2026 12 11 19 55)"
check "00:05 -> 12:05 AM" '. == "12:05 AM"' "$(ipc harness format12 2026 12 11 0 5)"
check "12:00 -> 12:00 PM" '. == "12:00 PM"' "$(ipc harness format12 2026 12 11 12 0)"
check "13:07 -> 01:07 PM" '. == "01:07 PM"' "$(ipc harness format12 2026 12 11 13 7)"
check "09:30 -> 09:30 AM" '. == "09:30 AM"' "$(ipc harness format12 2026 12 11 9 30)"
check "a module without tooltip text is not asked for one" '.ok == false' "$(ipc harness hover date "")"

t0=$(nowms)
check "hover on time is accepted" '.ok == true' "$(ipc harness hover time "")"
sleep 0.2
check "200 ms after the hover the tooltip is still hidden (400 ms delay)" '.shown == false' "$(ipc harness state time "")"
T=""
for _ in $(seq 1 60); do
    if ipc harness state time "" | jq -e '.shown == true' >/dev/null; then T=$(($(nowms) - t0)); break; fi
    sleep 0.05
done
if [ -n "$T" ] && [ "$T" -ge 380 ] && [ "$T" -le 1500 ]; then ok "the tooltip is shown $T ms after the hover (>= 380, <= 1500 with IPC latency)"; else bad "the tooltip was shown after '$T' ms (expected 380-1500)"; fi
sleep 0.6
S=$(ipc harness state time "")
# The harness forces the hover without a pointer, so a minute that changes while the tooltip is up
# does not reach it (Block updates it only while really hovered): ask again.
if ! jq -e '.text == .tooltipText' <<<"$S" >/dev/null; then
    ipc harness hover time "" >/dev/null
    sleep 0.2
    S=$(ipc harness state time "")
fi
check "the tooltip text is the module's text" '.text == .tooltipText and (.text | test("^[0-9]{2}:[0-9]{2} (AM|PM)$"))' "$S"
grab "$W/tip.ppm"
BAR_H=$(jq -r .barHeight <<<"$S")
CX=$(jq -r '.barX + .button.x + .button.width / 2' <<<"$S")
TW=$(jq -r .width <<<"$S")
TH=$(jq -r .height <<<"$S")
G=$(python3 -I "$HERE/tooltip_shot.py" "$W/tip.ppm" "$BAR_H" "$CX" "$TW" "$TH" 6E8A86 0A131D)
echo "       tooltip window ${TW}x${TH}, button centre x=$CX, screenshot: $G"
check "something is drawn under the bar" '.empty == false' "$G"
check "centred under the time block (+-1.5 px)" '.centre_error <= 1.5' "$G"
check "the box is the window's size (+-1 px)" '(.box_width - '"$TW"' | fabs) <= 1 and (.box_height - '"$TH"' | fabs) <= 1' "$G"
check "2 px border in main-br (#6E8A86), left and top" '.left_border_ok == true and .top_border_ok == true' "$G"
check "solid background #0A131D inside" '.background_ok == true' "$G"
check "the text is drawn (interior pixels that are not background)" '.text_pixels >= 30' "$G"
check "one '[tooltip] shown' line in the log" '. == 1' "$(log_count '[tooltip] shown')"

check "leave is accepted" '.ok == true' "$(ipc harness leave time "")"
sleep 0.5
check "the tooltip is hidden after the pointer leaves" '.shown == false' "$(ipc harness state time "")"
check "and its popup stays mapped" '.mapped == true' "$(ipc harness state time "")"
grab "$W/gone.ppm"
check "nothing is drawn under the bar any more" '.empty == true' "$(python3 -I "$HERE/tooltip_shot.py" "$W/gone.ppm" "$BAR_H" "$CX" "$TW" "$TH" 6E8A86 0A131D)"
check "the one tooltip is reused: a second hover shows it again" '.ok == true' "$(ipc harness hover time "")"
for _ in $(seq 1 40); do ipc harness state time "" | jq -e '.shown == true' >/dev/null && break; sleep 0.05; done
check "second appearance" '.shown == true' "$(ipc harness state time "")"
check "two 'shown' and one 'hidden' lines in the log" '. == "2 1"' "\"$(log_count '[tooltip] shown') $(log_count '[tooltip] hidden')\""
ipc harness leave time "" >/dev/null
check "no warnings or errors (besides the grab one and ppd)" '.errors == []' "$(errors)"
stop

# shellcheck source=indicators.sh
source "$HERE/indicators.sh"
# shellcheck source=../m0/bus.sh
source "$HERE/../m0/bus.sh"
# shellcheck source=battery.sh
source "$HERE/battery.sh"
# shellcheck source=session.sh
source "$HERE/session.sh"
# shellcheck source=media.sh
source "$HERE/media.sh"

echo
echo "N3: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
