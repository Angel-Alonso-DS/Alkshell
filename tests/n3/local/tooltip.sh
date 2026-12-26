#!/usr/bin/env bash
# N3 stage 0, FR-BAR-11 pre-verification — run it yourself in the Hyprland session, once per machine.
#
#   tooltip.sh [cycles]        (default 300 cycles for the memory part)
#   MEM_ONLY=1 tooltip.sh 1000   only part d) (memory), e.g. to see whether the series levels off
#   MEM_ONLY=1 MEM_BLOCK=date tooltip.sh 1000   the same cursor movement over `date` (no tooltip): the control
#
# DO NOT USE THE MACHINE while it runs (~6 min with 300 cycles; ~45 min with 3000): it moves the cursor and activates a
# popout. It restores the cursor, the workspace and the active window at the end. No sudo, no config change;
# only sentinel windows (class alkshell-sentinel-*) are created, and only those are closed.
#
# Signals (not "no warnings"): the tooltip is detected on the screen itself (grim: pixels below the bar over
# the `time` block differ from a baseline taken with the pointer away) and, as a second signal, by the shell's
# own `[tooltip] shown` / `[tooltip] hidden` log lines. Needs the alkshell unit running THIS checkout.
#
#   a) appears after ~400 ms of hover (not at 250 ms, yes by 1000 ms) and disappears on leaving
#   b) the active window (Hyprland) is the same before, during and after
#   c) with the power popout open the grab holds while the pointer is over the bar: three cases (no hover,
#      hover on `date` = no tooltip, hover on `time` = tooltip) read the shell's own grab status, the popout's
#      pixels and the log; and what is active after the close is compared between them
#   e) the tooltip's popup stays mapped while hidden: it covers nothing (a click under the bar reaches the window below,
#      the zone is identical to the baseline); every appearance draws the same box as the first one OF ITS MINUTE, and
#      the box of one minute differs from the next one's (the text follows the clock; it can wait up to ~60 s for that)
#   d) RSS and Pss of the shell: idle, after 1 appearance, after N (3000 is accepted); median per block of 50 cycles,
#      slope over the second half, and the last 10 vs cycles 141-150
#      (the FR-MENU-09 method). With 3000 cycles on `time` it ends with the proposed FR-BAR-11 verdict (slope of
#      cycles 1501-3000 <= +0.5 kB/cycle, peak <= idle + 512 kB, after two gc <= idle + 256 kB, no warnings: see
#      tooltip_mem_verdict.py, which can re-process a saved series); with another count it only measures.
HERE_N3=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
OUT=${OUT:-/tmp/alkshell-n3-local-$(hostname)}
# shellcheck source=../../m0/local/lib.sh
. "$HERE_N3/../../m0/local/lib.sh"
CYCLES=${1:-300}
preflight || { summary; exit 1; }
# The monitor whose bar has a `time` block (MON=<connector> to choose another one).
MON=${MON:-$(ipc shell status | jq -r '[.bars[] | select(.blocks | map(.id) | index("time"))][0].screen // empty')}
MON=${MON:-$(monitors | head -1 | cut -d' ' -f1)}
read -r _ MX MY MW MH SC _ <<<"$(monitors | awk -v n="$MON" '$1 == n')"
PID=$(systemctl --user show alkshell -p MainPID --value)
pss() { awk '/^Pss:/ { print $2 }' "/proc/$PID/smaps_rollup"; }
rss() { awk '/^Rss:/ { print $2 }' "/proc/$PID/smaps_rollup"; }
shown_count() { logs | grep -c '\[tooltip\] shown'; }
hidden_count() { logs | grep -c '\[tooltip\] hidden'; }
active_addr() { hyprctl activewindow -j | jq -r '.address // "none"'; }

TRACE=$OUT/trace.txt; : >"$TRACE"
trace() { echo "$*" >>"$TRACE"; }
trace "monitors: $(hyprctl monitors -j | jq -c '.[] | {name, x, y, width, height, scale, transform, focused}')"
trace "script monitor $MON: x=$MX y=$MY logical ${MW}x${MH} scale $SC"
HY=$((MY + 21))        # inside the bar, vertically centred
AWAY_Y=$((MY + 420))   # well below the bar

# Logical x (global) of the centre of block $1, from the box the shell reports (`shell status`, `blocks`:
# the screen's own coordinates, so the monitor's offset is added here). Colours are not used: with
# the blocks of stage C, several blocks share a tone and the nearest one of that colour was not `time`.
block_x() {
    ipc shell status | jq -r --arg m "$MON" --arg id "$1" --argjson mx "$MX" '.bars[] | select(.screen == $m) | .blocks[] | select(.id == $id) | ($mx + .x + .width / 2 | round)'
}
# A second x inside the same block, a quarter of its width to the right of the centre: the memory cycles
# alternate the two (in sway, entering again at exactly the same point did not show the tooltip).
block_x2() {
    ipc shell status | jq -r --arg m "$MON" --arg id "$1" --argjson mx "$MX" '.bars[] | select(.screen == $m) | .blocks[] | select(.id == $id) | ($mx + .x + .width * 0.75 | round)'
}
trace "shell status blocks of $MON: $(ipc shell status | jq -c --arg m "$MON" '.bars[] | select(.screen == $m) | [.blocks[] | [.id, (.x | round), (.width | round)]]')"
TX=$(block_x time); DX=$(block_x date); TX2=$(block_x2 time); DX2=$(block_x2 date)
[ -n "$TX" ] && [ -n "$DX" ] || { echo "the shell reports no time or date block on $MON (is the bar visible?): see $TRACE"; exit 1; }
trace "time block centre x=$TX, date block centre x=$DX (global logical; monitor offset $MX,$MY)"
shot "$MON" "$OUT/bar.ppm"
SHOT_W=$(python3 -I -c "
d = open('$OUT/bar.ppm', 'rb').read(); print(d.split(None, 4)[1].decode())")
# Region (screenshot pixels) under the bar over the time block, where the tooltip appears.
RX0=$(python3 -I -c "print(round(($TX - $MX - 120) * $SC))")
RX1=$(python3 -I -c "print(round(($TX - $MX + 120) * $SC))")
RY0=$(python3 -I -c "print(round(46 * $SC))")
RY1=$(python3 -I -c "print(round(100 * $SC))")
[ "$RX0" -ge 0 ] && [ "$RX1" -lt "$SHOT_W" ] || { echo "the region under the time block (x=$TX) is not inside $MON (${SHOT_W} px wide): see $TRACE"; exit 1; }

# Moves the cursor and checks where it ended up (hyprctl cursorpos), tracing both.
hover() { # x y label
    hyprctl dispatch "hl.dsp.cursor.move({ x = $1, y = $2 })" >/dev/null; wlrctl pointer move 1 0; wlrctl pointer move -1 0
    sleepms 80
    local got; got=$(hyprctl cursorpos | tr -d ' ')
    trace "$3: asked $1,$2 -> cursor $got"
    python3 -I -c "
import sys
x, y = map(int, '$got'.split(',')); sys.exit(0 if abs(x - $1) <= 3 and abs(y - $2) <= 3 else 1)" || info "$3: the cursor is at $got, not at $1,$2 (FR-MENU-07 warps?)"
}
hover_fast() { hyprctl dispatch "hl.dsp.cursor.move({ x = $1, y = $2 })" >/dev/null; wlrctl pointer move 1 0; wlrctl pointer move -1 0; }
away() { hover "$TX" "$AWAY_Y" away; }
diff_now() { shot "$MON" "$OUT/now.ppm"; region_diff "$OUT/base.ppm" "$OUT/now.ppm" "$RX0" "$RX1" "$RY0" "$RY1"; }
THRESH=300   # differing pixels that count as "a tooltip is on the screen"

echo "monitor $MON, scale $SC, time block at x=$TX (date x=$DX), region px x $RX0-$RX1 y $RY0-$RY1 of ${SHOT_W} px, shell pid $PID"
enter_empty_ws
sentinel A && place A $((MX + 60)) $((MY + 120)) 400 300 || { echo "sentinel did not start"; exit 1; }
focus_sentinel A
A0=$(active_addr)
away; sleepms 600; shot "$MON" "$OUT/base.ppm"; mark

if [ -z "${MEM_ONLY:-}" ]; then
echo "a) hover"
# The clock starts BEFORE the cursor moves (the first version took t0 after hover(), which spends ~180 ms
# on its cursorpos check and trace: its "250 ms" screenshot really landed at ~470 ms, after the 400 ms delay).
t0=$(nowms); W0=$(date +%s.%N)
hover_fast "$TX" "$HY"
while [ $(( $(nowms) - t0 )) -lt 150 ]; do :; done
shot "$MON" "$OUT/now.ppm"; E1=$(( $(nowms) - t0 ))   # the capture takes ~40 ms: it ends before 400 ms if E1 is below ~350
d250=$(region_diff "$OUT/base.ppm" "$OUT/now.ppm" "$RX0" "$RX1" "$RY0" "$RY1")
trace "a) hover time: first capture finished $E1 ms after the cursor move (diff $d250 px); cursorpos $(hyprctl cursorpos | tr -d ' ') (asked $TX,$HY)"
if [ "$E1" -ge 380 ]; then info "the first capture ended $E1 ms after the move (>= 380): too late to judge the delay; see the log delay below"
elif [ "$d250" -lt "$THRESH" ]; then ok "a) ${E1} ms after the move: no tooltip on the screen (diff $d250 px)"
else bad "a) tooltip on the screen ${E1} ms after the move (diff $d250 px)"; fi
T=""
for _ in $(seq 1 60); do
    d=$(diff_now)
    [ "$d" -ge "$THRESH" ] && { T=$(( $(nowms) - t0 )); break; }
done
[ -n "$T" ] && ok "tooltip on the screen $T ms after the move (400 ms delay + grim latency; diff $d px)" || bad "the tooltip never appeared on the screen (last diff $d px)"
# The component's own delay, from the journal: the [tooltip] shown line against the wall clock taken before the move.
WS=$(journalctl --user -u alkshell --after-cursor "$CURSOR" -o short-unix --no-pager 2>/dev/null | grep -m1 '\[tooltip\] shown' | awk '{print $1}')
if [ -n "$WS" ]; then
    DL=$(python3 -I -c "print(round(($WS - $W0) * 1000))")
    trace "a) [tooltip] shown in the journal $DL ms after the move"
    [ "$DL" -ge 380 ] && [ "$DL" -le 700 ] && ok "log: [tooltip] shown $DL ms after the cursor move (400 ms delay; 380-700 accepted)" || bad "log: [tooltip] shown $DL ms after the cursor move (expected 380-700)"
else bad "no [tooltip] shown line with a timestamp in the journal"; fi
cp "$OUT/now.ppm" "$OUT/tooltip-visible.ppm"; REF_MIN=$(date +%M)   # the first appearance: the reference box
[ "$(shown_count)" -ge 1 ] && ok "log: [tooltip] shown" || bad "no [tooltip] shown line in the log"
A1=$(active_addr)
[ "$A1" = "$A0" ] && ok "b) active window unchanged while the tooltip is visible ($A0)" || bad "b) active window changed: $A0 -> $A1"
away; sleepms 400
d=$(diff_now)
[ "$d" -lt "$THRESH" ] && ok "after leaving: the tooltip is gone from the screen (diff $d px)" || bad "tooltip still on the screen after leaving (diff $d px)"
[ "$(hidden_count)" -ge 1 ] && ok "log: [tooltip] hidden" || bad "no [tooltip] hidden line in the log"
A2=$(active_addr)
[ "$A2" = "$A0" ] && ok "b) active window unchanged after it disappears" || bad "b) active window changed: $A0 -> $A2"
hyprctl -j clients | jq -e --arg a "$A0" '.[] | select(.address == $a) | .focusHistoryID == 0' >/dev/null && ok "b) the sentinel is still first in the focus history" || bad "b) the sentinel is not first in the focus history"

echo "c) the popout's grab with the pointer over the bar"
# Three cases with the same steps: no hover (control), hover on `date` (no tooltip) and hover on `time` (tooltip).
# Signals: shell status popout.grab (requested/active), the popout's pixels on the screen (against base.ppm),
# the log since BEFORE the opening (the mark of the first version came after the open line, so open_state
# always said "closed": that was the false failure). The popout closes by IPC at the end of each case, so the
# only close line expected is reason=ipc.
C_ACTIVE=()
c_case() { # label x (empty: no hover) [rest_x rest_y: where the cursor rests before opening and during the close]
    local label=$1 x=$2 grab geo gx gy gw gh px
    focus_sentinel A; hover "${3:-$TX}" "${4:-$AWAY_Y}" "c) $label rest"; sleepms 300
    mark
    ipc popout open power "$MON" >/dev/null; wait_open || { bad "c) $label: the power popout did not open"; return; }
    sleepms 300
    geo=$(logs | sed -n 's/.*geometry id=power .*popout=\([0-9.]*\),\([0-9.]*\),\([0-9.]*\),\([0-9.]*\)$/\1 \2 \3 \4/p' | tail -1)
    read -r gx gy gw gh <<<"$geo"
    [ -n "$x" ] && hover "$x" "$HY" "c) $label"
    sleepms 1500
    grab=$(ipc shell status | jq -c '.popout.grab // "none"')
    [ "$grab" = '{"requested":true,"active":true}' ] && ok "c) $label: the grab is requested and active after 1.5 s ($grab)" || bad "c) $label: grab is $grab"
    [ "$(open_state)" = open ] && ok "c) $label: the log says the popout is still open" || bad "c) $label: the log says it closed" "$(logs | grep '\[popout\]' | tail -3)"
    log_has '\[popout\] close id=' && bad "c) $label: a close line appeared before the IPC close" "$(logs | grep 'close id=' | tail -2)" || ok "c) $label: no close line before the IPC close"
    shot "$MON" "$OUT/c-$label.ppm"
    px=$(python3 -I -c "
x0 = max(0, round(($gx - $MX) * $SC)); print(x0, round(($gx - $MX + $gw) * $SC) - 1, round(($gy - $MY) * $SC), round(($gy - $MY + $gh) * $SC) - 1)")
    # shellcheck disable=SC2086
    d=$(region_diff "$OUT/base.ppm" "$OUT/c-$label.ppm" $px)
    [ "$d" -gt 5000 ] && ok "c) $label: the popout is drawn on the screen ($d px differ from the baseline, region $px)" || bad "c) $label: the popout is not on the screen ($d px, region $px)"
    d=$(region_diff "$OUT/base.ppm" "$OUT/c-$label.ppm" "$RX0" "$RX1" "$RY0" "$RY1")
    info "c) $label: pixels differing in the tooltip region (it overlaps the popout when both are drawn): $d"
    log_has '\[tooltip\] shown' && info "c) $label: the tooltip was shown under the grab" || info "c) $label: no tooltip under the grab"
    [ -n "$x" ] && hover "${3:-$TX}" "${4:-$AWAY_Y}" "c) $label back to rest"
    ipc popout close >/dev/null; wait_closed; sleepms 600
    C_ACTIVE+=("$label:$(active_addr)")
    info "c) $label: after the IPC close the active window is $(active_class) (sentinel was $A0), cursor $(hyprctl cursorpos | tr -d ' ')"
    log_has '\[popout\] close id=power .*reason=ipc' && ok "c) $label: closed with reason=ipc (the one close line)" || bad "c) $label: no reason=ipc close line"
}
c_case control ""
# Same control with the cursor resting ON the sentinel: if the window stays active here but not in the first
# control, what is active after an IPC close is decided by what is under the cursor (nothing, on the empty
# desktop), not by the popout or the tooltip.
c_case control-on-window "" $((MX + 200)) $((MY + 250))
c_case hover-date "$DX"
c_case hover-time "$TX"
info "c) active window after each IPC close: ${C_ACTIVE[*]}"
[ "$(printf '%s\n' "${C_ACTIVE[@]}" | grep -E '^(control|hover-date|hover-time):' | cut -d: -f2 | sort -u | wc -l)" -eq 1 ] && ok "c) the active window after the close is the same without hover, over date and over time" || bad "c) the active window after the close differs between the cases (${C_ACTIVE[*]})"

echo "e) the hidden tooltip (its popup stays mapped): it covers nothing, receives nothing, leaves nothing"
BARH=$(ipc shell status | jq -r --arg m "$MON" '.bars[] | select(.screen == $m) | .height | round')
# The popup rests under the left end of the bar while nothing is requested (the zone LX0-LX1 x LY0-LY1), and
# it appears under the block (the zone RX0-RX1 x RY0-RY1). Both are compared with the baseline: no blur, shadow
# or leftover, so zero differing pixels.
LX1=$(python3 -I -c "print(round(48 * $SC))"); LY0=$(python3 -I -c "print(round($BARH * $SC))"); LY1=$(python3 -I -c "print(round(($BARH + 40) * $SC))")
focus_sentinel A; away; sleepms 1200
shot "$MON" "$OUT/hidden.ppm"
d=$(region_diff "$OUT/base.ppm" "$OUT/hidden.ppm" "$RX0" "$RX1" "$RY0" "$RY1")
[ "$d" -eq 0 ] && ok "e) hidden: the zone under the time block is identical to the baseline" || bad "e) hidden: $d pixels differ from the baseline under the time block (blur, shadow or leftover?)"
d=$(region_diff "$OUT/base.ppm" "$OUT/hidden.ppm" 0 "$LX1" "$LY0" "$LY1")
[ "$d" -eq 0 ] && ok "e) hidden: the zone where the popup rests (left end, under the bar) is identical to the baseline" || bad "e) hidden: $d pixels differ from the baseline where the popup rests"
# A window right under the bar that records the mouse (as session.sh): clicks in both zones must reach it.
CLICKS=$OUT/clicks-tooltip; : >"$CLICKS"
kill_sentinels; sleepms 500
kitty --class alkshell-sentinel-click -o window_padding_width=0 -o cursor_blink_interval=0 -e sh -c 'stty raw -echo; printf "\033[?1000h\033[?1006h"; exec cat >"$1"' _ "$CLICKS" >/dev/null 2>&1 &
SENTINELS+=("$!")
sleepms 1500
place click "$MX" $((MY + BARH)) $((TX - MX + 200)) 300
click_at $((MX + 8)) $((MY + BARH + 6)); sleepms 300
click_at "$TX" $((MY + BARH + 6)); sleepms 300
N=$(grep -oE '\[<0;[0-9]+;[0-9]+M' "$CLICKS" | wc -l)
[ "$N" -eq 2 ] && ok "e) hidden: a click where the popup rests and another under the time block both reach the window below" || bad "e) hidden: the window below got $N of 2 clicks" "$(cat -v "$CLICKS" | head -c 200)"
kill_sentinels; sleepms 600; sentinel A && place A $((MX + 60)) $((MY + 120)) 400 300 && focus_sentinel A; away; sleepms 600

echo "e) every appearance draws its own text, with nothing left of the previous one"
# The text of `time` is the clock, so it is judged against appearances of the SAME minute. The first capture of each
# minute is that minute's reference ($OUT/ref-MM.ppm); every later capture of the minute must equal it (no leftover
# of a previous tooltip, the same box). A capture is discarded only if the minute changed while it was taken.
# The first version compared everything with the first appearance of section a) and skipped every capture of a later
# minute, while the verdict only asked for one equal comparison: a run that crossed a minute early verified almost
# nothing and still printed ok; and a tooltip whose text never updated would have passed too. Now the verdict needs
# several equal comparisons and, between the references of two different minutes, a difference (the text follows
# the clock). If the run saw a single minute, it waits for the next one (up to ~60 s) to take the second reference.
# Between appearances of `time`, the tooltips of other blocks are shown, to catch leftovers.
rm -f "$OUT"/ref-*.ppm
EQ=0; SKIP=0; BADN=0; CALLS=0; MINUTES=()
time_again() { # x label
    CALLS=$((CALLS + 1))
    local m0 m1 d ref
    m0=$(date +%M)
    hover_fast "$1" "$HY"; sleepms 750; shot "$MON" "$OUT/again.ppm"; m1=$(date +%M)
    away; sleepms 500
    if [ "$m0" != "$m1" ]; then SKIP=$((SKIP + 1)); trace "e) $2: the minute changed during the capture ($m0 -> $m1), discarded"; return; fi
    ref=$OUT/ref-$m1.ppm
    if [ ! -e "$ref" ]; then cp "$OUT/again.ppm" "$ref"; MINUTES+=("$m1"); trace "e) $2: reference of minute $m1"; return; fi
    d=$(region_diff "$ref" "$OUT/again.ppm" "$RX0" "$RX1" "$RY0" "$RY1")
    if [ "$d" -eq 0 ]; then EQ=$((EQ + 1)); else BADN=$((BADN + 1)); info "e) $2: $d pixels of the box differ from the reference of minute $m1 (saved in $OUT/again-bad.ppm)"; cp "$OUT/again.ppm" "$OUT/again-bad.ppm"; fi
}
for i in 1 2 3; do time_again "$TX" "time, same x"; time_again "$TX2" "time, other x"; done
# The blocks with a tooltip (FR-BAR-11) must draw one, and the ones without must draw nothing; only the blocks this
# machine shows are visited (shell status), so a desktop skips `battery` and a laptop without ppd skips `power`.
SEEN=0
for id in memory power network bluetooth audio battery cputemp cpu backlight; do
    OX=$(block_x "$id"); [ -n "$OX" ] || { info "e) $id: not on this bar, skipped"; continue; }
    hover_fast "$OX" "$HY"; sleepms 750; shot "$MON" "$OUT/other-$id.ppm"; away; sleepms 500
    # The tooltip is centred under its block; `time`'s own zone is not under these blocks.
    d=$(region_diff "$OUT/base.ppm" "$OUT/other-$id.ppm" $(python3 -I -c "print(round(($OX - $MX - 60) * $SC), round(($OX - $MX + 60) * $SC), $RY0, $RY1)"))
    case $id in
        cputemp|cpu|backlight)
            [ "$d" -lt "$THRESH" ] && ok "e) $id: no tooltip drawn ($d px), as it has no text" || bad "e) $id: $d px drawn under a block with no tooltip" ;;
        *)
            SEEN=$((SEEN + 1))
            [ "$d" -ge "$THRESH" ] && ok "e) $id: its tooltip is drawn ($d px)" || bad "e) $id: no tooltip drawn ($d px; saved in $OUT/other-$id.ppm)" ;;
    esac
    time_again "$TX" "time after $id"
done
info "e) $SEEN blocks with a new tooltip visited"
if [ "${#MINUTES[@]}" -lt 2 ]; then
    info "e) one minute seen so far (${MINUTES[*]:-none}): waiting for the next one to check that the text follows the clock"
    first=$(date +%M); while [ "$(date +%M)" = "$first" ]; do sleep 1; done; sleepms 1500
    time_again "$TX" "time, next minute"; time_again "$TX2" "time, next minute, other x"; time_again "$TX" "time, next minute"
fi
# The text follows the clock: the references of two different minutes are not the same picture.
STALE=0
for ((i = 1; i < ${#MINUTES[@]}; i++)); do
    d=$(region_diff "$OUT/ref-${MINUTES[i - 1]}.ppm" "$OUT/ref-${MINUTES[i]}.ppm" "$RX0" "$RX1" "$RY0" "$RY1")
    trace "e) references of minutes ${MINUTES[i - 1]} and ${MINUTES[i]} differ by $d px"
    [ "$d" -ge 20 ] || { STALE=$((STALE + 1)); info "e) the references of minutes ${MINUTES[i - 1]} and ${MINUTES[i]} differ by only $d px: stale text?"; }
done
[ "$BADN" -eq 0 ] && [ "$EQ" -ge 3 ] && ok "e) $EQ later appearances equal the reference of their own minute (references: ${MINUTES[*]}; discarded: $SKIP of $CALLS)" || bad "e) $BADN appearances differ from their minute's reference, $EQ equal (at least 3 needed), $SKIP discarded of $CALLS"
[ "${#MINUTES[@]}" -ge 2 ] && [ "$STALE" -eq 0 ] && ok "e) the time tooltip changes with the minute (${MINUTES[*]})" || bad "e) the text did not follow the clock: ${#MINUTES[@]} minute(s) seen, $STALE pair(s) with the same picture"

fi   # MEM_ONLY

echo "d) memory"
away; sleepms 1500; mark
echo "idle $(rss) $(pss)" >"$OUT/mem-summary.txt"
info "idle: RSS $(rss) kB, Pss $(pss) kB"
MEMX=$TX; MEMX2=$TX2
[ "${MEM_BLOCK:-time}" = date ] && { MEMX=$DX; MEMX2=$DX2; }   # control: the same movement where there is no tooltip
F=$OUT/tooltip-series${MEM_BLOCK:+-$MEM_BLOCK}.txt; : >"$F"
for n in $(seq 1 "$CYCLES"); do
    X=$MEMX; [ $((n % 2)) -eq 0 ] && X=$MEMX2   # two x inside the block, alternating
    hover_fast "$X" "$HY"; sleepms 560; hover_fast "$X" "$AWAY_Y"; sleepms 200
    echo "$n $(pss) $(rss)" >>"$F"
    [ "$n" -eq 1 ] && { info "after 1 appearance: RSS $(rss) kB, Pss $(pss) kB"; echo "after1 $(rss) $(pss)" >>"$OUT/mem-summary.txt"; }
done
sleepms 500
N=$(shown_count)
if [ "$MEMX" = "$DX" ]; then info "control over date: $N [tooltip] shown lines (expected 0)"
elif [ "$N" -eq "$CYCLES" ]; then ok "log: $N [tooltip] shown lines for $CYCLES cycles"; else bad "log: $N [tooltip] shown lines for $CYCLES cycles (some hovers did not show it)"; fi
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
    # Shape of the series: median per block of 50 cycles and least-squares slope over the second half.
    blocks = [(a, min(a + 49, n)) for a in range(1, n + 1, 50)]
    print(f"  INFO {name} per 50 cycles: " + " ".join(f"{a}-{b}:{statistics.median_low(col(i, a, b))}" for a, b in blocks))
    h = [r for r in rows if r[0] > n // 2]
    mx = sum(r[0] for r in h) / len(h); my = sum(r[i] for r in h) / len(h)
    sl = sum((r[0] - mx) * (r[i] - my) for r in h) / sum((r[0] - mx) ** 2 for r in h)
    print(f"  INFO {name}: slope over cycles {n // 2 + 1}-{n}: {sl:.2f} kB/cycle")
PY
# A cycle with no tooltip: was there a request (the pointer entered) and was it cancelled before the delay (the
# pointer left too early: the script's timing), or no request at all (the component or the compositor)?
journalctl --user -u alkshell --after-cursor "$CURSOR" -o short-unix --no-pager 2>/dev/null | sed 's/\x1b\[[0-9;]*m//g' |
    python3 -I -c '
import sys, re
ev = [(float(m.group(1)), m.group(2)) for m in (re.match(r"(\d+\.\d+) .*\[tooltip\] (request|cancelled|shown|hidden)", l) for l in sys.stdin) if m]
if not any(k == "request" for _, k in ev):
    print("  INFO no [tooltip] request lines: the unit has no ALKSHELL_DEBUG=1, so misses cannot be classified"); sys.exit()
cyc, cur = [], None
for t, k in ev:
    if k == "request": cur = {"req": t, "end": None, "shown": False}; cyc.append(cur)
    elif cur and k == "shown": cur["shown"] = True
    elif cur and k == "cancelled": cur["end"] = t
miss = [c for c in cyc if not c["shown"]]
print(f"  INFO {len(cyc)} requests, {len(miss)} without shown")
for c in miss[:10]:
    print("  INFO miss: request at %.3f, cancelled %s" % (c["req"], "after %d ms" % round((c["end"] - c["req"]) * 1000) if c["end"] else "never"))
'
# Garbage not yet collected or a leak: force the JavaScript collector (target `debug`, only with ALKSHELL_DEBUG=1
# in the unit) and read the Pss again. Back near the idle level: garbage. Still up: retained by something.
sleepms 1000
P0=$(pss); R0=$(rss)
if ipc debug collect 2>/dev/null | jq -e '.ok == true' >/dev/null 2>&1; then
    ipc debug collect >/dev/null 2>&1; sleepms 1500
    IDLE_P=$(awk '$1 == "idle" { print $3 }' "$OUT/mem-summary.txt")
    info "after the series: Pss $P0 kB, RSS $R0 kB; after two collections: Pss $(pss) kB, RSS $(rss) kB (idle was Pss $IDLE_P kB)"
    echo "afterseries $R0 $P0" >>"$OUT/mem-summary.txt"; echo "aftergc $(rss) $(pss)" >>"$OUT/mem-summary.txt"
else
    info "no gc: the target debug does not answer (the unit needs ALKSHELL_DEBUG=1)"
fi
echo "idle/after1 in $OUT/mem-summary.txt; series in $F"
probs=$(log_problems); [ -z "$probs" ] && ok "no warnings or errors in the log since the last mark" || bad "log has problems" "$(echo "$probs" | head -5)"
# FR-BAR-11 memory verdict (proposed): 3000 cycles on `time`; slope of the second half, peak and level after two gc
# (tooltip_mem_verdict.py, which can also re-process a saved run) and no warnings. Other cycle counts, and the
# control over `date`, are only measured: the thresholds come from the 3000-cycle series.
if [ "$CYCLES" -ge 3000 ] && [ "${MEM_BLOCK:-time}" = time ]; then
    python3 -I "$HERE_N3/tooltip_mem_verdict.py" "$F" "$OUT/mem-summary.txt" "$CYCLES"; VR=$?
    [ "$VR" -eq 0 ] && [ -z "$probs" ] && ok "memory verdict (FR-BAR-11): the three memory conditions hold and the log has no warnings" || bad "memory verdict (FR-BAR-11): memory conditions rc=$VR, log problems: $([ -z "$probs" ] && echo none || echo yes)"
else
    info "memory verdict (FR-BAR-11): only with 3000 cycles on time (this run: $CYCLES cycles, block ${MEM_BLOCK:-time})"
fi
kill_sentinels
summary
