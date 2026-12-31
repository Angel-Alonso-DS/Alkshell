#!/usr/bin/env bash
# N3 stage A in the Hyprland session — run it yourself, once per machine.
#
#   indicators.sh
#
# It reads the journal and the kernel files, and asks you to look at the bar. On the laptop it asks you to
# press the brightness keys and to scroll over the module, so the brightness changes by your own hand.
# It runs with the default module lists (no `settings` needed). To see the polls it RESTARTS the alkshell
# unit with ALKSHELL_DEBUG=1 (systemctl --user set-environment) and, on exit, unsets the variable and
# restarts it again. No sudo, no configuration change. Needs the unit running THIS checkout.
HERE_N3=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
OUT=${OUT:-/tmp/alkshell-n3-local-$(hostname)}
# shellcheck source=../../m0/local/lib.sh
. "$HERE_N3/../../m0/local/lib.sh"
# shellcheck source=../../stop-ordered.sh
. "$(dirname "${BASH_SOURCE[0]}")/../../stop-ordered.sh"
require_hyprland_057
exec > >(tee "$OUT/indicators.log") 2>&1
preflight || { summary; exit 1; }
# Another bar on top of ours would take the wheel and the eyes.
hyprctl -j layers | jq -e '[.[].levels[][] | select(.namespace == "waybar")] | length > 0' >/dev/null && { echo "  Waybar is running: close it for this test."; exit 1; }
# What the shell says it shows, and the bar as it is, for a failure.
evidence() {
    echo "       $(date +%T) zones: $(ipc shell status | jq -c --arg m "$MON" '.bars[] | select(.screen == $m) | .zones')"
    echo "       capabilities: $(ipc shell capabilities | jq -c '.capabilities.backlight')"
    hyprctl -j layers | jq -r --arg m "$MON" '.[$m].levels[][] | select(.namespace == "alkshell-bar") | "\(.x),\(.y) \(.w)x\(.h)"' | { read -r geo && grim -g "$geo" "$OUT/indicators-$1.png" && echo "       screenshot: $OUT/indicators-$1.png"; }
}
# Waits until the restarted shell answers and its bar exists.
wait_shell() { local _; for _ in $(seq 1 50); do ipc shell status 2>/dev/null | jq -e '.bars | length > 0' >/dev/null 2>&1 && return 0; sleepms 200; done; return 1; }
if systemctl --user show alkshell -p Environment --value | grep -q 'ALKSHELL_DEBUG=1'; then
    info "the unit already sets ALKSHELL_DEBUG=1 (programs.alkshell.debug): the default (off) is not checked"
else
    echo "debug messages off by default (12 s)"
    mark; sleepms 12000
    n=$(logs | grep -c '\[poll\]')
    [ "$n" -eq 0 ] && ok "no [poll] line in 12 s without ALKSHELL_DEBUG" || bad "$n [poll] lines without ALKSHELL_DEBUG"
fi
debug_off() { systemctl --user unset-environment ALKSHELL_DEBUG; unit_restart_ordered || stop_here; }
trap 'debug_off; cleanup' EXIT
systemctl --user set-environment ALKSHELL_DEBUG=1
restarted=$(date '+%Y-%m-%d %H:%M:%S')
unit_restart_ordered || stop_here
wait_shell || { bad "the shell did not come back after the restart"; summary; exit 1; }
sleepms 3000   # the second cpu sample and the hardware detection
ask() { local a; read -r -p "  $1 [y/n] " a </dev/tty; [ "$a" = y ] && ok "$2" || bad "$2"; }
MON=$(monitors | head -1 | cut -d' ' -f1)
S=$(ipc shell status)
C=$(ipc shell capabilities)
echo "  enabled modules: $(jq -c .modules <<<"$S")   capabilities.backlight: $(jq -c .capabilities.backlight <<<"$C")"
for m in cputemp memory cpu; do
    jq -e --arg m "$m" '.modules | index($m)' <<<"$S" >/dev/null && ok "module $m is loaded (default lists)" || bad "module $m is not loaded (does config.json set its own lists?)"
done
BL=$(ls /sys/class/backlight 2>/dev/null | head -1)
if [ -n "$BL" ]; then
    jq -e --arg d "$BL" '.capabilities.backlight == {available: true, device: $d}' <<<"$C" >/dev/null && ok "backlight capability: $BL" || bad "backlight capability does not report $BL"
else
    jq -e '.capabilities.backlight.available == false' <<<"$C" >/dev/null && ok "no backlight device: capability unavailable" || bad "no backlight device, but the capability says available"
fi

E=$(ipc shell errors)
jq -e '.errors == []' <<<"$E" >/dev/null && ok "shell errors is empty" || bad "shell errors lists problems" "$(jq -c '.errors[]' <<<"$E" | head -5)"
jq -e '[.bars[].indicator.visible] | any | not' <<<"$(ipc shell status)" >/dev/null && ok "no problems indicator on any bar" || bad "the problems indicator is shown"

J=$(journalctl --user -u alkshell --since "$restarted" -o cat --no-pager | sed 's/\x1b\[[0-9;]*m//g')
grep -E '\[adapter:(cputemp|battery)\]|this machine has no' <<<"$J" | head -6 | sed 's/^/  /'
grep -q '\[adapter:cputemp\] sensor ' <<<"$J" && ok "a temperature sensor was found" || bad "no temperature sensor line in the journal"

BAT=$(ls -d /sys/class/power_supply/BAT* 2>/dev/null | head -1)
if [ -n "$BAT" ]; then
    jq -e '.modules | index("battery")' <<<"$S" >/dev/null && ok "module battery is loaded" || bad "module battery is not loaded"
    grep -q 'no battery on this machine' <<<"$J" && bad "the log says there is no battery, on a machine with one" || ok "no \"no battery\" line in the journal"
    f=$FAIL
    ask "Is the battery shown on the bar, with about $(cat "$BAT/capacity") %?" "the battery module is shown"
    [ "$FAIL" = "$f" ] || evidence battery
fi

echo "FR-BAR-08: the polls in the journal (12 s)"
mark; sleepms 12000
P=$(logs)
for m in cputemp memory cpu ${BL:+backlight}; do
    n=$(grep -c "\[poll\] $m" <<<"$P")
    [ "$n" -ge 1 ] && ok "$m: $n poll line(s), debug level reaches the journal" || bad "$m: no [poll] line in 12 s"
done

echo "Values (compare with the bar of $MON)"
command -v sensors >/dev/null && sensors 2>/dev/null | grep -E "Tctl|Package id 0" | sed 's/^/  sensors: /'
python3 -I - <<'PY'
m = dict(l.split(":") for l in open("/proc/meminfo"))
t, a = (int(m[k].split()[0]) for k in ("MemTotal", "MemAvailable"))
print(f"  memory used: {round(100 * (1 - a / t))} %")
PY
ask "Do temperature (within a few degrees), memory and CPU on the bar look right?" "values on the bar"
[ -n "$(log_problems)" ] && bad "warnings or errors in the log" "$(log_problems | head -5)" || ok "no warnings or errors since the mark"

if [ -n "$BL" ]; then
    pct() { python3 -I -c "print(round(100*int(open('/sys/class/backlight/$BL/brightness').read())/int(open('/sys/class/backlight/$BL/max_brightness').read())))"; }
    echo "Backlight (now $(pct) %)"
    ask "Press a brightness KEY a few times. Does the bar follow at once (not ~5 s later)?" "a change made with the keys shows at once (file watch)"
    echo "  brightness after the keys: $(pct) %"
    mark
    ask "Scroll the wheel (or two fingers) UP and then DOWN over the brightness module. Does it go up and down, and the bar follow?" "the wheel changes the brightness"
    W=$(logs | grep -F 'brightnessctl')
    grep -q '5%+' <<<"$W" && grep -q '5%-' <<<"$W" && ok "journal: brightnessctl ran with 5%+ and 5%-" || bad "journal: brightnessctl did not run in both directions ($(grep -c . <<<"$W") brightnessctl lines since the question)" "$(head -4 <<<"$W")"
    grep -q '5%+' <<<"$W" && grep -q '5%-' <<<"$W" || evidence backlight
    echo "  brightness after the wheel: $(pct) %"
fi
summary
