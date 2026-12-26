# Stage A: the polled indicators (FR-BAR-04, FR-BAR-08), sourced by run.sh. /proc and /sys are
# fixture trees and brightnessctl is a stub; the real kernel files are never read or written.

# /proc and a laptop-like /sys under $1. Totals: 1000 ticks, 600 idle.
fixtures() {
    local d=$1
    rm -rf "$d"
    mkdir -p "$d/proc" "$d/sys/class/hwmon/hwmon0" "$d/sys/class/hwmon/hwmon3" "$d/sys/class/backlight/acme_bl"
    printf 'cpu  300 0 100 600 0 0 0 0 0 0\ncpu0 300 0 100 600 0 0 0 0 0 0\n' >"$d/proc/stat"
    printf 'MemTotal:       16000000 kB\nMemFree:         1000000 kB\nMemAvailable:    9600000 kB\n' >"$d/proc/meminfo"
    echo nvme >"$d/sys/class/hwmon/hwmon0/name"
    echo Composite >"$d/sys/class/hwmon/hwmon0/temp1_label"
    echo 99000 >"$d/sys/class/hwmon/hwmon0/temp1_input"
    echo k10temp >"$d/sys/class/hwmon/hwmon3/name"
    echo Tctl >"$d/sys/class/hwmon/hwmon3/temp1_label"
    echo 43625 >"$d/sys/class/hwmon/hwmon3/temp1_input"
    echo Tccd1 >"$d/sys/class/hwmon/hwmon3/temp3_label"
    echo 51000 >"$d/sys/class/hwmon/hwmon3/temp3_input"
    echo 200 >"$d/sys/class/backlight/acme_bl/max_brightness"
    echo 100 >"$d/sys/class/backlight/acme_bl/brightness"
}
module() { ipc harness module "$1" ""; }
# Waits until `jq -e <filter>` holds for module $1 (up to 15 s).
wait_module() {
    local i
    for i in $(seq 1 150); do
        module "$1" | jq -e "$2" >/dev/null 2>&1 && return 0
        sleep 0.1
    done
    return 1
}
shows() { # description id filter
    if wait_module "$2" "$3"; then ok "$1"; else bad "$1" "filter: $3" "module: $(module "$2")"; fi
}
glyph() { python3 -c "print(chr(0x$1))"; }
polls() { log_count "[poll] $1"; }

STUB_BIN=$WORK/stubs
mkdir -p "$STUB_BIN"
cat >"$STUB_BIN/brightnessctl" <<STUB
#!$(command -v bash)
echo "\$*" >>"$WORK/brightnessctl.log"
# The last argument is 5%+ or 5%-: 10 of the fixture's 200.
f=\$T_SYS/class/backlight/acme_bl/brightness
case \${!#} in
    *+) echo \$((\$(cat "\$f") + 10)) >"\$f" ;;
    *-) echo \$((\$(cat "\$f") - 10)) >"\$f" ;;
esac
STUB
chmod +x "$STUB_BIN/brightnessctl"
cat >"$WORK/config-indicators.json" <<'JSON'
{ "version": 1, "monitors": { "default": { "modules": { "left": [], "center": ["cputemp", "memory", "cpu"], "right": ["backlight"] } } } }
JSON
F=$WORK/fx
fixtures "$F"
EXTRA_ENV=(T_PROC="$F/proc" T_SYS="$F/sys")

echo "Modules share the shell's singletons: the configured theme reaches their text"
cat >"$WORK/config-theme.json" <<'JSON'
{ "version": 1, "theme": { "font": { "size": 22 }, "colors": { "foreground": "#FF0000" } },
  "monitors": { "default": { "modules": { "left": [], "center": ["time"], "right": [] } } } }
JSON
start theme "$WORK/config-theme.json" - harness || exit 1
ready || bad "the bar did not come up"
shows "theme.font.size and theme.colors.foreground apply inside a module" time '.fontSize == 22 and .color == "#ff0000"'
stop

echo "FR-BAR-04: cputemp, memory, cpu and backlight from fixture trees"
start indicators "$WORK/config-indicators.json" - harness || exit 1
ready || bad "the bar did not come up"
shows "cputemp: the k10temp/Tctl sensor, one decimal" cputemp ".shown and .text == \"$(glyph F10C3) 43.6°C\" and .level == \"normal\" and .tone == \"a\""
shows "memory: 1 - MemAvailable/MemTotal" memory ".shown and .text == \"$(glyph F061A) 40%\" and .tone == \"b\""
shows "memory tooltip: used and total in GiB, no decimals (6.10 of 15.26)" memory '.tooltipText == "Memory: 6/15 GiB"'
shows "cpu: hidden until two samples; no time passed between them here" cpu '.shown == false'
printf 'cpu  350 0 150 600 100 0 0 0 0 0\n' >"$F/proc/stat"
# 200 more ticks, 100 of them idle (iowait): 50 %. The next regular poll comes within 10 s.
shows "cpu: usage between two samples, iowait counted as idle" cpu ".shown and .text == \"$(glyph F035B) 50%\" and .tone == \"c\""
shows "backlight: brightness/max_brightness and its icon" backlight ".shown and .text == \"$(glyph E3CE) 50%\" and .tone == \"b\""
check "shell capabilities publishes the backlight device" '.capabilities.backlight == {available: true, device: "acme_bl"}' "$(ipc shell capabilities)"

echo "FR-BAR-04: levels (cputemp 65/80, memory and cpu 75/90)"
echo 70000 >"$F/sys/class/hwmon/hwmon3/temp1_input"
printf 'MemTotal:       16000000 kB\nMemAvailable:    3200000 kB\n' >"$F/proc/meminfo"
shows "cputemp warning changes the icon only (style.css)" cputemp ".text == \"$(glyph F0E03) 70.0°C\" and .level == \"normal\""
shows "memory warning" memory ".text == \"$(glyph F0027) 80%\" and .level == \"warning\""
shows "memory tooltip follows the reading" memory '.tooltipText == "Memory: 12/15 GiB"'
check "cputemp and cpu have no tooltip" '.tooltipText == ""' "$(module cputemp)"
check "cpu has no tooltip" '.tooltipText == ""' "$(module cpu)"
echo 80000 >"$F/sys/class/hwmon/hwmon3/temp1_input"
printf 'MemTotal:       16000000 kB\nMemAvailable:    1600000 kB\n' >"$F/proc/meminfo"
shows "cputemp critical" cputemp ".text == \"$(glyph F0E01) 80.0°C\" and .level == \"critical\""
shows "memory critical" memory '.level == "critical"'

echo "FR-BAR-04: the wheel runs brightnessctl through Exec"
: >"$WORK/brightnessctl.log"
check "half a notch does nothing" '.ok == true' "$(ipc harness wheel backlight 60 "")"
sleep 0.3
expect "no command after half a notch" test ! -s "$WORK/brightnessctl.log"
ipc harness wheel backlight 60 "" >/dev/null
shows "a whole notch up: 5%+, and the new value is shown at once" backlight '.text | endswith(" 55%")'
ipc harness wheel backlight -120 "" >/dev/null
shows "one notch down: 5%-" backlight '.text | endswith(" 50%")'
expect "the commands are those of the reference" test "$(cat "$WORK/brightnessctl.log")" = "$(printf -- '-e4 -n2 set 5%%+\n-e4 -n2 set 5%%-')"
expect "FR-MENU-10: and the shell logs program and arguments of both" bash -c 'grep -qF "run [\"brightnessctl\",\"-e4\",\"-n2\",\"set\",\"5%+\"]" "$0" && grep -qF "run [\"brightnessctl\",\"-e4\",\"-n2\",\"set\",\"5%-\"]" "$0"' "$LOG"

# Small deltas (a touchpad): the angle is accumulated, a step per 120 in the direction of the sum.
: >"$WORK/brightnessctl.log"
for _ in $(seq 1 7); do ipc harness wheel backlight 15 "" >/dev/null; done
sleep 0.3
expect "7 events of 15 up: no command yet" test ! -s "$WORK/brightnessctl.log"
ipc harness wheel backlight 15 "" >/dev/null
sleep 0.3
expect "the 8th completes 120: exactly one 5%+" test "$(cat "$WORK/brightnessctl.log")" = "-e4 -n2 set 5%+"
for _ in $(seq 1 8); do ipc harness wheel backlight -15 "" >/dev/null; done
sleep 0.3
expect "8 events of 15 down: exactly one 5%- more" test "$(cat "$WORK/brightnessctl.log")" = "$(printf -- '-e4 -n2 set 5%%+\n-e4 -n2 set 5%%-')"

echo "FR-BAR-04: a write by another program is picked up (file watch)"
t0=$(nowms)
echo 180 >"$F/sys/class/backlight/acme_bl/brightness"
shows "90% after an external write" backlight '.text | endswith(" 90%")'
dt=$(($(nowms) - t0))
[ "$dt" -lt 2000 ] && ok "in $dt ms (less than 2 s; the poll is every 5 s)" || bad "the external write was shown after $dt ms"

echo "FR-BAR-08: every poll is logged at debug level (that they stop with the bar hidden: session.sh)"
for m in cputemp memory cpu backlight; do
    expect "$m: poll lines in the log" test "$(polls $m)" -ge 1
done
expect "they are debug lines" grep -qE 'DEBUG.*\[poll\] memory' <<<"$(clean)"
check "no warnings or errors" '.errors == []' "$(errors)"
stop

echo "FR-CORE-05 / FR-BAR-08: nothing is polled for modules that are not enabled"
cat >"$WORK/config-none.json" <<'JSON'
{ "version": 1, "monitors": { "default": { "modules": { "left": [], "center": ["time"], "right": [] } } } }
JSON
start none "$WORK/config-none.json" - harness || exit 1
ready || bad "the bar did not come up"
sleep 1
check "no poll line" '. == 0' "$(log_count '[poll] ')"
check "and no sensor search" '. == 0' "$(log_count '[adapter:cputemp]')"
stop

echo "FR-CAP-01 / FR-MENU-11: without a sensor or a backlight"
F2=$WORK/fx-desktop
fixtures "$F2"
rm -rf "$F2/sys/class/backlight" "$F2/sys/class/hwmon/hwmon3"
EXTRA_ENV=(T_PROC="$F2/proc" T_SYS="$F2/sys")
start absent "$WORK/config-indicators.json" - harness || exit 1
ready || bad "the bar did not come up"
shows "memory still shows" memory '.shown'
shows "cputemp is hidden" cputemp '.shown == false'
shows "backlight is not loaded" backlight '.shown == false and .text == null'
sleep 2.5
check "the capability says so" '.capabilities.backlight.available == false' "$(ipc shell capabilities)"
E=$(ipc shell errors)
check "missing hardware is not a problem: nothing in shell errors for it (FR-MENU-11)" '[.errors[] | select(.module == "backlight" or .module == "cputemp")] == [] and [.log[] | select(.module == "module:backlight" or .module == "adapter:cputemp")] == []' "$E"
expect "it is logged at info level: the backlight" grep -qE 'INFO.*\[module:backlight\] not loaded: this machine has no backlight' <<<"$(clean)"
expect "it is logged at info level: the sensor" grep -qE 'INFO.*\[adapter:cputemp\] no temperature sensor' <<<"$(clean)"
stop

echo "FR-BAR-02 / FR-MENU-11: default lists on a desktop (no battery, backlight) show no warning for it"
EXTRA_ENV=(T_PROC="$F2/proc" T_SYS="$F2/sys")
# The default lists without the modules of services this environment lacks (media.sh has them).
printf '%s\n' '{ "version": 1, "monitors": { "default": { "modules": { "right": ["backlight", "battery", "fade-out", "powermenu"], "center": ["cputemp", "memory", "cpu", "fade-out", "power", "fade-in", "time", "date"] } } } }' >"$WORK/config-desktop.json"
start desktop "$WORK/config-desktop.json" - harness || exit 1
ready || bad "the bar did not come up"
sleep 2.5
# `power` needs power-profiles-daemon, which this environment lacks: that warning (a missing
# service) is the only one.
check "the only problem is the missing power-profiles-daemon" '.errors | map(.module) == ["power"]' "$(errors_raw)"
check "so the indicator counts 1" '.bars[0].indicator.count == 1' "$(status)"
stop
EXTRA_ENV=(T_PROC="$F/proc" T_SYS="$F/sys")
cat >"$WORK/config-wrong-sensor.json" <<'JSON'
{ "version": 1, "modules": { "cputemp": { "sensor": { "chip": "k10temp", "label": "Nope" } } } }
JSON
start wrong-sensor "$WORK/config-wrong-sensor.json" - harness || exit 1
ready || bad "the bar did not come up"
sleep 1
check "a configured sensor that does not exist is a warning" '[.log[] | select(.module == "adapter:cputemp" and .level == "warn")] | length == 1' "$(ipc shell errors)"
stop

echo "Debug messages are off unless ALKSHELL_DEBUG=1"
EXTRA_ENV=(T_PROC="$F/proc" T_SYS="$F/sys" ALKSHELL_DEBUG=)
start quiet "$WORK/config-indicators.json" - harness || exit 1
ready || bad "the bar did not come up"
shows "the indicators work without them" memory '.shown'
check "no poll line" '. == 0' "$(log_count '[poll]')"
check "no debug line at all from the shell" '. == 0' "$(clean | grep -cE 'DEBUG.*qml: \[')"
stop

echo "FR-BAR-04: the sensor is configurable (modules.cputemp.sensor)"
fixtures "$F"
EXTRA_ENV=(T_PROC="$F/proc" T_SYS="$F/sys")
jq '. + {modules: {cputemp: {sensor: {chip: "k10temp", label: "Tccd1"}}}}' "$WORK/config-indicators.json" >"$WORK/config-sensor.json"
start sensor "$WORK/config-sensor.json" - harness || exit 1
ready || bad "the bar did not come up"
shows "the configured label is read" cputemp '.text | endswith(" 51.0°C")'
stop
jq '. + {modules: {cputemp: {sensor: {chip: "k10temp"}}}}' "$WORK/config-indicators.json" >"$WORK/config-sensor-half.json"
start sensor-half "$WORK/config-sensor-half.json" - harness || exit 1
ready || bad "the bar did not come up"
check "chip without label is rejected with a warning" '[.errors[] | select(.code == "invalid")] | length == 1' "$(errors)"
shows "and the known sensors are used" cputemp '.text | endswith(" 43.6°C")'
stop
EXTRA_ENV=()
STUB_BIN=
