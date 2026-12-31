#!/usr/bin/env bash
# M0 stage 4d, FR-MENU-09 (M) on the alkshell unit. RESTARTS THE SHELL (in order, stop-ordered.sh: Hyprland
# 0.57.x only) before each popout. It uses only IPC (no synthetic keys or clicks), but each opening activates
# the popout's focus grab, which takes the keyboard, and each closing may restore the focus and move the
# cursor. DO NOT USE THE MACHINE while it runs (~90 min).
#
#   memory.sh                  power and date, 20000 cycles each
#   CYCLES=200 memory.sh       a short run to try the script: it is never judged, so it fails
#
# Criterion, per popout, on a shell just started, on the Pss without files (sampled every 50 cycles): its slope
# between cycles 4000 and 20000 is at most 0.2 kB per cycle; the mean of the last 250 cycles exceeds that of the
# first 250 by at most 8192 kB; every opening is accepted ("ok":true); and the shell's log has no warnings
# (from the first cycle on). The verdict is in memory_verdict.py, which can re-process a saved series and records
# why the limits are these. Series in $OUT/memory-<popout>.txt (cycle pss uss [nofile]). Needs the preflight
# green.
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=lib.sh
. "$HERE/lib.sh"
# shellcheck source=../../stop-ordered.sh
. "$HERE/../../stop-ordered.sh"
require_hyprland_057
CYCLES=${CYCLES:-20000}
MON=${MON:-$(monitors | head -1 | cut -d' ' -f1)}
preflight || { summary; exit 1; }
# If the script is interrupted between a stop and its start, the unit is started again (a no-op otherwise).
trap 'systemctl --user start alkshell; cleanup' EXIT
pss() { awk '/^Pss:/ { print $2 }' "/proc/$PID/smaps_rollup"; }
uss() { awk '/^Private_(Clean|Dirty):/ { s += $2 } END { print s }' "/proc/$PID/smaps_rollup"; }
# Pss without files: every mapping except those backed by a file with a path (memfd and /dev/shm stay in).
nofile() {
    awk '/^[0-9a-f]+-[0-9a-f]+ / { file = $6 ~ /^\// && $6 !~ /^\/(memfd:|dev\/shm\/)/; next }
         /^Pss:/ && !file { s += $2 } END { print s }' "/proc/$PID/smaps"
}
alive() { systemctl --user is-active --quiet alkshell && [ "$(unit_pid)" = "$PID" ]; }
for id in power date; do
    unit_restart_ordered || stop_here
    for _ in $(seq 1 100); do ipc shell status 2>/dev/null | jq -e '.ok == true' >/dev/null 2>&1 && break; sleepms 100; done
    sleepms 30000
    PID=$(unit_pid)
    echo "$id: shell pid $PID, monitor $MON, $CYCLES cycles"
    F=$OUT/memory-$id.txt; : >"$F"
    mark
    rejected=0
    for n in $(seq 1 "$CYCLES"); do
        ipc popout open "$id" "$MON" 2>/dev/null | grep -q '"ok":true' || rejected=$((rejected + 1))
        ipc popout close >/dev/null
        extra=""
        [ $((n % 50)) -ne 0 ] || extra=" $(nofile)"
        echo "$n $(pss) $(uss)$extra" >>"$F"
        [ $((n % 500)) -ne 0 ] || alive || break
    done
    sleepms 500
    alive && ok "$id: the same shell process ran every cycle" || bad "$id: the shell stopped or restarted"
    python3 -I "$HERE/memory_verdict.py" "$F" "$rejected" || bad "$id: criterion not met"
    probs=$(log_problems); [ -z "$probs" ] && ok "$id: no warnings or errors in the log" || bad "$id: log has problems" "$(echo "$probs" | head -5)"
    info "series: $F"
done
summary
