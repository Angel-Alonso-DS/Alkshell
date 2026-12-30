#!/usr/bin/env bash
# M0 stage 4d, FR-MENU-09 (M) on the RUNNING shell (the alkshell unit). It uses only IPC (no synthetic keys
# or clicks), but each opening activates the popout's focus grab, which takes the keyboard, and each closing
# may restore the focus and move the cursor. DO NOT USE THE MACHINE while it runs (~15-20 min).
#
#   memory.sh [runs] [cycles]        (default 3 runs of 300 cycles, power and date)
#
# Criterion (b2), applied to the Pss: the median of cycles 291-300 exceeds the median of cycles 141-150 by
# less than 512 kB. USS (Private_Clean + Private_Dirty) is informational. Reports per run: both medians,
# difference, pass/fail, min-max and the number of jumps > 5 MB between consecutive cycles (Pss and USS).
# Series in $OUT/memory-<popout>-<run>.txt (cycle pss uss). Needs the preflight green.
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=lib.sh
. "$HERE/lib.sh"
RUNS=${1:-3}; CYCLES=${2:-300}
MON=${MON:-$(monitors | head -1 | cut -d' ' -f1)}
preflight || { summary; exit 1; }
PID=$(systemctl --user show alkshell -p MainPID --value)
pss() { awk '/^Pss:/ { print $2 }' "/proc/$PID/smaps_rollup"; }
uss() { awk '/^Private_(Clean|Dirty):/ { s += $2 } END { print s }' "/proc/$PID/smaps_rollup"; }
echo "shell pid $PID, monitor $MON, $RUNS runs x $CYCLES cycles"
for id in power date; do
    for r in $(seq 1 "$RUNS"); do
        F=$OUT/memory-$id-$r.txt; : >"$F"
        ipc popout close >/dev/null; mark
        for n in $(seq 1 "$CYCLES"); do
            ipc popout open "$id" "$MON" >/dev/null
            ipc popout close >/dev/null
            echo "$n $(pss) $(uss)" >>"$F"
        done
        sleepms 500
        python3 -I - "$F" "$id" "$r" <<'PY' || bad "$id run $r: criterion (b2) not met, or the series is too short to judge it"
import sys, statistics
rows = [tuple(map(int, l.split())) for l in open(sys.argv[1])]
col = lambda i, a, b: [r[i] for r in rows if a <= r[0] <= b]
def jumps(v): return sum(1 for a, b in zip(v, v[1:]) if abs(b - a) > 5000)
p, u = [r[1] for r in rows if r[0] >= 141], [r[2] for r in rows if r[0] >= 141]
e, l = statistics.median_low(col(1, 141, 150)), statistics.median_low(col(1, 291, 300))
ue, ul = statistics.median_low(col(2, 141, 150)), statistics.median_low(col(2, 291, 300))
print(f"  {sys.argv[2]:5} run {sys.argv[3]}: Pss median 141-150 {e}, 291-300 {l}, diff {l - e} kB -> {'PASS' if l - e < 512 else 'FAIL'} (b2) | Pss {min(p)}-{max(p)}, jumps>5MB {jumps(p)} | USS median {ue} -> {ul} (diff {ul - ue}), {min(u)}-{max(u)}, jumps>5MB {jumps(u)}")
sys.exit(0 if l - e < 512 else 1)
PY
        probs=$(log_problems); [ -z "$probs" ] && ok "$id run $r: no warnings or errors in the log" || bad "$id run $r: log has problems" "$(echo "$probs" | head -5)"
        info "series: $F"
    done
done
summary
