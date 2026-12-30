#!/usr/bin/env bash
# M0 stage 4, D5 / NFR-PERF-01 (M) — run it yourself, once per monitor setup.
#
#   d5.sh [runs]                 (default 3) samples in ONE process lifetime, GAP s apart
#   RESTART=1 d5.sh [runs]       RESTARTS THE SHELL (systemctl --user restart alkshell) before each run: restart, wait
#                                WAIT s, measure once; `runs` independent runs (default 3). Waybar is not touched.
#
# Compares the RSS (threshold: shell <= 1.5 x Waybar) and, without threshold, the Pss of the alkshell unit's
# process with those of Waybar in the same session. Condition: idle, no popout open, WAIT s (default 60)
# after the script starts (so run it a while after the shell and Waybar started), runs spaced GAP s (10).
# Both must be running. The shell's configuration is the one in use: say whether it is the default
# (equivalent to FR-BAR-02); the script prints `shell.status` so it can be checked. Output: $OUT/d5-<n>mon.txt
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=lib.sh
. "$HERE/lib.sh"
RUNS=${1:-3}; WAIT=${WAIT:-60}; GAP=${GAP:-10}
NMON=$(monitors | wc -l)
RESTART=${RESTART:-0}
if [ "$RESTART" = 1 ]; then F=$OUT/d5-restart-${NMON}mon.txt; else F=$OUT/d5-${NMON}mon.txt; fi
SPID=$(systemctl --user show alkshell -p MainPID --value)
# Waybar's PID without depending on the process name (on NixOS it is ".waybar-wrapped"). Sources, in order:
#   1. MainPID of waybar.service, if the unit is active;
#   2. the PID that owns the "waybar" layer-shell namespace (hyprctl layers);
#   3. a process whose /proc/<pid>/exe is a store binary named waybar or .waybar-wrapped.
# The first that answers is used; the others are only reported (and a disagreement is flagged).
is_waybar() { local e; e=$(readlink "/proc/$1/exe" 2>/dev/null); case "$(basename "${e:-x}")" in waybar | .waybar-wrapped | .waybar-*) return 0 ;; esac; return 1; }
find_waybar() {
    local u l x p
    u=$(systemctl --user show waybar -p MainPID --value 2>/dev/null); [ "${u:-0}" != 0 ] && is_waybar "$u" || u=""
    l=$(hyprctl layers -j 2>/dev/null | jq -r '[.. | objects | select(has("namespace") and .namespace == "waybar") | .pid] | first // empty'); [ -n "$l" ] && is_waybar "$l" || l=""
    x=""; for p in /proc/[0-9]*; do is_waybar "${p#/proc/}" && { x=${p#/proc/}; break; }; done
    WPID=${u:-${l:-$x}}
    if [ -n "$u" ]; then WWHY="MainPID of waybar.service"; elif [ -n "$l" ]; then WWHY="owner of the waybar layer-shell namespace"; elif [ -n "$x" ]; then WWHY="/proc/<pid>/exe is a waybar binary"; else WWHY=""; fi
    WCAND="unit=${u:-none} layer=${l:-none} exe-scan=${x:-none}"
    [ -n "$WPID" ] && [ "$(printf '%s\n' "$u" "$l" "$x" | grep -v '^$' | sort -u | wc -l)" -gt 1 ] && WCAND="$WCAND (DISAGREE)"
    return 0
}
find_waybar
[ "$SPID" != 0 ] && [ -n "$WPID" ] || { echo "the alkshell unit and waybar must both be running (shell $SPID, waybar ${WPID:-none}; candidates: $WCAND)" >&2; exit 2; }
ipc popout close >/dev/null 2>&1
rss() { awk '/^VmRSS:/ { print $2 }' "/proc/$1/status"; }
pss() { awk '/^Pss:/ { print $2 }' "/proc/$1/smaps_rollup"; }
med() { sort -n | awk '{ v[NR] = $1 } END { print v[int((NR + 1) / 2)] }'; }
{
    echo "host $(hostname), monitors: $NMON ($(monitors | cut -d' ' -f1 | tr '\n' ' '))"
    echo "shell pid $SPID: $(tr '\0' ' ' </proc/"$SPID"/cmdline | cut -c1-120)"; echo "waybar pid $WPID, chosen as: $WWHY; exe $(readlink /proc/$WPID/exe); candidates: $WCAND"
    echo "shell.status: $(ipc shell status | jq -c '{profile, config, modules, failedModules, bars}')"
    [ "$RESTART" = 1 ] && echo "RESTART=1: $RUNS independent runs (restart, wait $WAIT s, measure)" || echo "waiting $WAIT s before measuring"
} | tee "$F"
SR=() SP=() WR=() WP=()
sample() { SR+=("$(rss "$SPID")"); SP+=("$(pss "$SPID")"); WR+=("$(rss "$WPID")"); WP+=("$(pss "$WPID")")
    echo "run $1: shell pid $SPID RSS ${SR[-1]} kB, Pss ${SP[-1]} kB | waybar RSS ${WR[-1]} kB, Pss ${WP[-1]} kB | bars: $(ipc shell status | jq -c '[.bars[] | "\(.screen) \(.width)x\(.height)"]')" | tee -a "$F"; }
if [ "$RESTART" = 1 ]; then
    for i in $(seq 1 "$RUNS"); do
        systemctl --user restart alkshell
        for _ in $(seq 1 100); do ipc shell status 2>/dev/null | jq -e '.ok == true' >/dev/null 2>&1 && break; sleep 0.2; done
        SPID=$(systemctl --user show alkshell -p MainPID --value)
        echo "run $i: restarted, shell pid $SPID, waiting $WAIT s" | tee -a "$F"
        sleep "$WAIT"; sample "$i"
    done
else
    sleep "$WAIT"
    for i in $(seq 1 "$RUNS"); do sample "$i"; [ "$i" -lt "$RUNS" ] && sleep "$GAP"; done
fi
msr=$(printf '%s\n' "${SR[@]}" | med); msp=$(printf '%s\n' "${SP[@]}" | med)
mwr=$(printf '%s\n' "${WR[@]}" | med); mwp=$(printf '%s\n' "${WP[@]}" | med)
ratio=$(python3 -I -c "print(f'{$msr/$mwr:.2f}')"); pratio=$(python3 -I -c "print(f'{$msp/$mwp:.2f}')")
{
    echo "median of $RUNS: shell RSS $msr kB, Pss $msp kB | waybar RSS $mwr kB, Pss $mwp kB"
    echo "RSS ratio shell/waybar: $ratio (threshold 1.50) -> $(python3 -I -c "print('PASS' if $msr <= 1.5*$mwr else 'FAIL')")"
    echo "Pss ratio shell/waybar: $pratio (no threshold)"
} | tee -a "$F"
python3 -I -c "import sys; sys.exit(not $msr <= 1.5 * $mwr)"
