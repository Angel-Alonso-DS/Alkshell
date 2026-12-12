#!/usr/bin/env bash
# N3 stage 0, FR-BAR-11 pre-verification — run it yourself in the Hyprland session, once per machine.
#
#   tooltip.sh [cycles]        (default 300 cycles for the memory part)
#
# DO NOT USE THE MACHINE while it runs (~6 min with 300 cycles): it moves the cursor and activates a
# popout. It restores the cursor, the workspace and the active window at the end. No sudo, no config change;
# only sentinel windows (class alkshell-sentinel-*) are created, and only those are closed.
#
# Signals (not "no warnings"): the tooltip is detected on the screen itself (grim: pixels below the bar over
# the `time` block differ from a baseline taken with the pointer away) and, as a second signal, by the shell's
# own `[tooltip] shown` / `[tooltip] hidden` log lines. Needs the alkshell unit running THIS checkout.
#
#   a) appears after ~400 ms of hover (not at 250 ms, yes by 1000 ms) and disappears on leaving
#   b) the active window (Hyprland) is the same before, during and after
#   c) with the power popout open the grab holds (the popout stays open, nothing closes it)
#   d) RSS and Pss of the shell: idle, after 1 appearance, after N; median of the last 10 vs cycles 141-150
#      (the FR-MENU-09 method). No pass/fail on memory: the threshold is proposed from both machines' data.
HERE_N3=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
OUT=${OUT:-/tmp/alkshell-n3-local-$(hostname)}
# shellcheck source=../../m0/local/lib.sh
. "$HERE_N3/../../m0/local/lib.sh"
CYCLES=${1:-300}
MON=${MON:-$(monitors | head -1 | cut -d' ' -f1)}
read -r _ MX MY _ _ SC _ <<<"$(monitors | awk -v n="$MON" '$1 == n')"
preflight || { summary; exit 1; }
PID=$(systemctl --user show alkshell -p MainPID --value)
pss() { awk '/^Pss:/ { print $2 }' "/proc/$PID/smaps_rollup"; }
rss() { awk '/^Rss:/ { print $2 }' "/proc/$PID/smaps_rollup"; }
shown_count() { logs | grep -c '\[tooltip\] shown'; }
hidden_count() { logs | grep -c '\[tooltip\] hidden'; }
active_addr() { hyprctl activewindow -j | jq -r '.address // "none"'; }

TX=$(module_x time "$MON") || { echo "could not find the time block on $MON (is the bar visible?)"; exit 1; }
HY=$((MY + 21))        # inside the bar, vertically centred
AWAY_Y=$((MY + 420))   # well below the bar
# Region (screenshot pixels) under the bar over the time block, where the tooltip appears.
RX0=$(python3 -I -c "print(max(0, round(($TX - $MX - 120) * $SC)))")
RX1=$(python3 -I -c "print(round(($TX - $MX + 120) * $SC))")
RY0=$(python3 -I -c "print(round(46 * $SC))")
RY1=$(python3 -I -c "print(round(100 * $SC))")
hover() { hyprctl dispatch "hl.dsp.cursor.move({ x = $1, y = $2 })" >/dev/null; wlrctl pointer move 1 0; wlrctl pointer move -1 0; }
away() { hover "$TX" "$AWAY_Y"; }
diff_now() { shot "$MON" "$OUT/now.ppm"; region_diff "$OUT/base.ppm" "$OUT/now.ppm" "$RX0" "$RX1" "$RY0" "$RY1"; }
THRESH=300   # differing pixels that count as "a tooltip is on the screen"

echo "monitor $MON, scale $SC, time block at x=$TX, region px x $RX0-$RX1 y $RY0-$RY1, shell pid $PID"
enter_empty_ws
sentinel A && place A $((MX + 60)) $((MY + 120)) 400 300 || { echo "sentinel did not start"; exit 1; }
focus_sentinel A
A0=$(active_addr)
away; sleepms 600; shot "$MON" "$OUT/base.ppm"; mark

echo "a) hover"
hover "$TX" "$HY"; t0=$(nowms)
sleepms 250; d250=$(diff_now)
[ "$d250" -lt "$THRESH" ] && ok "250 ms after entering: no tooltip on the screen (diff $d250 px)" || bad "tooltip already on the screen at 250 ms (diff $d250 px)"
T=""
for _ in $(seq 1 60); do
    d=$(diff_now)
    [ "$d" -ge "$THRESH" ] && { T=$(( $(nowms) - t0 )); break; }
done
[ -n "$T" ] && ok "tooltip on the screen $T ms after entering (400 ms delay + grim latency; diff $d px)" || bad "the tooltip never appeared on the screen (last diff $d px)"
cp "$OUT/now.ppm" "$OUT/tooltip-visible.ppm"
[ "$(shown_count)" -ge 1 ] && ok "log: [tooltip] shown" || bad "no [tooltip] shown line in the log"
A1=$(active_addr)
[ "$A1" = "$A0" ] && ok "b) active window unchanged while the tooltip is visible ($A0)" || bad "b) active window changed: $A0 -> $A1"
away; sleepms 400
d=$(diff_now)
[ "$d" -lt "$THRESH" ] && ok "after leaving: the tooltip is gone from the screen (diff $d px)" || bad "tooltip still on the screen after leaving (diff $d px)"
[ "$(hidden_count)" -ge 1 ] && ok "log: [tooltip] hidden" || bad "no [tooltip] hidden line in the log"
A2=$(active_addr)
[ "$A2" = "$A0" ] && ok "b) active window unchanged after it disappears" || bad "b) active window changed: $A0 -> $A2"
# Keyboard focus: a key typed now must reach the sentinel's terminal, i.e. the focused client is still A.
hyprctl -j clients | jq -e --arg a "$A0" '.[] | select(.address == $a) | .focusHistoryID == 0' >/dev/null && ok "b) the sentinel is still first in the focus history" || bad "b) the sentinel is not first in the focus history"

echo "c) tooltip hover with the power popout open"
ipc popout open power "$MON" >/dev/null; wait_open || bad "c) the power popout did not open"
mark
hover "$TX" "$HY"; sleepms 1200
d=$(diff_now); info "tooltip pixels with the popout open: $d (informational: under a grab the pointer may not reach the bar)"
sleepms 300
[ "$(open_state)" = open ] && ok "c) the popout is still open after 1.5 s of hover over the time block" || bad "c) the popout closed during the hover"
log_has '\[popout\] close id=' && bad "c) a [popout] close line appeared during the hover" || ok "c) no close line in the log"
shot "$MON" "$OUT/popout-open-hover.ppm"
away; sleepms 300
ipc popout close >/dev/null; wait_closed
A3=$(active_addr)
info "active window after the popout closed: $A3 (the popout restores the focus itself; expected $A0)"

echo "d) memory"
away; sleepms 1500; mark
echo "idle $(rss) $(pss)" >"$OUT/mem-summary.txt"
info "idle: RSS $(rss) kB, Pss $(pss) kB"
F=$OUT/tooltip-series.txt; : >"$F"
for n in $(seq 1 "$CYCLES"); do
    hover "$TX" "$HY"; sleepms 560; away; sleepms 200
    echo "$n $(pss) $(rss)" >>"$F"
    [ "$n" -eq 1 ] && { info "after 1 appearance: RSS $(rss) kB, Pss $(pss) kB"; echo "after1 $(rss) $(pss)" >>"$OUT/mem-summary.txt"; }
done
sleepms 500
N=$(shown_count)
[ "$N" -eq "$CYCLES" ] && ok "log: $N [tooltip] shown lines for $CYCLES cycles" || bad "log: $N [tooltip] shown lines for $CYCLES cycles (some hovers did not show it)"
python3 -I - "$F" "$CYCLES" <<'PY'
import sys, statistics
rows = [tuple(map(int, l.split())) for l in open(sys.argv[1])]
col = lambda i, a, b: [r[i] for r in rows if a <= r[0] <= b]
n = int(sys.argv[2])
for name, i in (("Pss", 1), ("RSS", 2)):
    if n < 150:
        print(f"  INFO {name}: fewer than 150 cycles, no 141-150 comparison"); continue
    e, l = statistics.median_low(col(i, 141, 150)), statistics.median_low(col(i, n - 9, n))
    v = [r[i] for r in rows if r[0] >= 141]
    print(f"  INFO {name}: median 141-150 {e} kB, median {n-9}-{n} {l} kB, diff {l - e} kB; range from 141: {min(v)}-{max(v)} kB")
PY
echo "idle/after1 in $OUT/mem-summary.txt; series in $F"
probs=$(log_problems); [ -z "$probs" ] && ok "no warnings or errors in the log since the last mark" || bad "log has problems" "$(echo "$probs" | head -5)"
kill_sentinels
summary
