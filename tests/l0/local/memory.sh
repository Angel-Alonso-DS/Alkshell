#!/usr/bin/env bash
# FR-LAUN-11 (2), method M, in your session: the FR-MENU-09 criterion for the launcher. Run it when closing L0.
#
#   systemctl --user restart alkshell   # yourself: the criterion asks for a shell just started
#   bash tests/l0/local/memory.sh       # over an hour; DO NOT USE THE MACHINE meanwhile
#   CYCLES=200 bash tests/l0/local/memory.sh   # a short run to try the script: never judged, so it fails
#
# It does not start, stop or restart anything: it only calls `launcher open` and `launcher close` over IPC and
# reads /proc. Each opening takes the keyboard (the popout's grab). Series and verdict: as
# tests/m0/local/memory.sh, with tests/m0/local/memory_verdict.py.
set -u
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
CYCLES=${CYCLES:-20000}
OUT=${OUT:-/tmp/alkshell-l0-memory-$(hostname)}
MIN_AGE=30
mkdir -p "$OUT"
die() { echo "$*" >&2; exit 2; }
for t in alkshell systemctl journalctl python3 awk; do command -v "$t" >/dev/null || die "$t not found"; done
systemctl --user is-active --quiet alkshell || die "the alkshell unit is not active"
PID=$(systemctl --user show alkshell -p MainPID --value)
AGE=$(ps -o etimes= -p "$PID" | tr -d ' ')
[ "$AGE" -ge "$MIN_AGE" ] || { echo "waiting until the shell is $MIN_AGE s old"; sleep $((MIN_AGE - AGE)); }
START=$(date '+%Y-%m-%d %H:%M:%S')
journalctl --user _PID="$PID" -o cat --no-pager | grep -q 'open id=launcher' && die "the launcher was already opened: restart the unit first"

pss() { awk '/^Pss:/ { print $2 }' "/proc/$PID/smaps_rollup"; }
uss() { awk '/^Private_(Clean|Dirty):/ { s += $2 } END { print s }' "/proc/$PID/smaps_rollup"; }
# Pss without files: every mapping except those backed by a file with a path (memfd and /dev/shm stay in).
nofile() {
    awk '/^[0-9a-f]+-[0-9a-f]+ / { file = $6 ~ /^\// && $6 !~ /^\/(memfd:|dev\/shm\/)/; next }
         /^Pss:/ && !file { s += $2 } END { print s }' "/proc/$PID/smaps"
}

F=$OUT/memory-launcher.txt
: >"$F"
echo "shell pid $PID, $CYCLES cycles, series $F"
rejected=0
for n in $(seq 1 "$CYCLES"); do
    alkshell ipc call launcher open "" 2>/dev/null | grep -q '"ok":true' || rejected=$((rejected + 1))
    alkshell ipc call launcher close >/dev/null 2>&1
    extra=""
    [ $((n % 50)) -ne 0 ] || extra=" $(nofile)"
    echo "$n $(pss) $(uss)$extra" >>"$F"
    if [ $((n % 500)) -eq 0 ]; then
        echo "  $n/$CYCLES"
        [ "$(systemctl --user show alkshell -p MainPID --value)" = "$PID" ] || die "FAIL the shell restarted at cycle $n"
    fi
done
fail=0
[ "$(systemctl --user show alkshell -p MainPID --value)" = "$PID" ] && echo "  ok   the same shell process ran every cycle" || { echo "  FAIL the shell restarted"; fail=1; }
python3 -I "$HERE/../../m0/local/memory_verdict.py" "$F" "$rejected" || fail=1
problems=$(journalctl --user -u alkshell --since "$START" -o cat --no-pager | sed 's/\x1b\[[0-9;]*m//g' | grep -E '^\s*(WARN|ERROR)' | grep -vE 'quickshell\.dbus|Learn why' | head -5)
[ -z "$problems" ] && echo "  ok   no warnings or errors in the log" || { echo "  FAIL the log has problems:"; echo "$problems"; fail=1; }
exit "$fail"
