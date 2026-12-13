#!/usr/bin/env bash
# N3 stage A in the Hyprland session — run it yourself, once per machine.
#
#   indicators.sh
#
# It reads the journal and the kernel files, and asks you to look at the bar. On the laptop it asks you to
# press the brightness keys and to scroll over the module, so the brightness changes by your own hand.
# No sudo, no configuration change. Needs the alkshell unit running THIS checkout, with `cputemp`,
# `memory`, `cpu` (and `backlight` on the laptop) in its module lists.
HERE_N3=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
OUT=${OUT:-/tmp/alkshell-n3-local-$(hostname)}
# shellcheck source=../../m0/local/lib.sh
. "$HERE_N3/../../m0/local/lib.sh"
preflight || { summary; exit 1; }
ask() { local a; read -r -p "  $1 [y/n] " a </dev/tty; [ "$a" = y ] && ok "$2" || bad "$2"; }
MON=$(monitors | head -1 | cut -d' ' -f1)
S=$(ipc shell status)
C=$(ipc shell capabilities)
echo "  enabled modules: $(jq -c .modules <<<"$S")   capabilities.backlight: $(jq -c .capabilities.backlight <<<"$C")"
for m in cputemp memory cpu; do
    jq -e --arg m "$m" '.modules | index($m)' <<<"$S" >/dev/null && ok "module $m is loaded" || bad "module $m is not loaded (add it to monitors.*.modules)"
done
BL=$(ls /sys/class/backlight 2>/dev/null | head -1)
if [ -n "$BL" ]; then
    jq -e --arg d "$BL" '.capabilities.backlight == {available: true, device: $d}' <<<"$C" >/dev/null && ok "backlight capability: $BL" || bad "backlight capability does not report $BL"
else
    jq -e '.capabilities.backlight.available == false' <<<"$C" >/dev/null && ok "no backlight device: capability unavailable" || bad "no backlight device, but the capability says available"
fi

since=$(systemctl --user show alkshell -p ActiveEnterTimestamp --value)
J=$(journalctl --user -u alkshell --since "$since" -o cat --no-pager | sed 's/\x1b\[[0-9;]*m//g')
grep '\[adapter:cputemp\]' <<<"$J" | tail -2 | sed 's/^/  /'
grep -q '\[adapter:cputemp\] sensor ' <<<"$J" && ok "a temperature sensor was found" || bad "no temperature sensor line in the journal"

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
    grep -q '5%+' <<<"$W" && grep -q '5%-' <<<"$W" && ok "journal: brightnessctl ran with 5%+ and 5%-" || bad "journal: brightnessctl did not run in both directions" "$(head -4 <<<"$W")"
    echo "  brightness after the wheel: $(pct) %"
fi
summary
