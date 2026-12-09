#!/usr/bin/env bash
# Local test of NFR-REC-01 (not part of `nix flake check`; needs the real alkshell.service, installed
# with the Home Manager module, which disables Quickshell's crash handler so systemd sees the crash).
# For SIGABRT and SIGKILL it sends the signal to the shell's main process and checks that:
#   - systemd restarts it (NRestarts +1, the unit is active again, Main PID changed),
#   - the journal has the crash,
#   - `alkshell ipc call shell status` answers after the restart,
#   - SIGABRT only: a coredump of the main PID was recorded (coredumpctl).
# Needs: systemctl, journalctl, coredumpctl, jq, alkshell in PATH.
# WARNING: it kills your running shell twice. The bar disappears briefly (RestartSec) and comes
# back. Run it only when that does not matter.
set -u

UNIT=alkshell.service
PASS=0
FAIL=0
ok() { PASS=$((PASS + 1)); echo "  ok   $1"; }
bad() { FAIL=$((FAIL + 1)); echo "  FAIL $1"; shift; for l in "$@"; do echo "       $l"; done; }

state=$(systemctl --user is-active "$UNIT")
if [ "$state" != active ]; then
    echo "$UNIT is $state; start it first." >&2
    exit 2
fi

# crash_case <signal name> <journal regex> <expect coredump: yes|no>
crash_case() {
    local sig=$1 pattern=$2 core=$3
    local pid before start after newpid i
    pid=$(systemctl --user show -p MainPID --value "$UNIT")
    before=$(systemctl --user show -p NRestarts --value "$UNIT")
    start=$(date '+%Y-%m-%d %H:%M:%S')
    echo "SIG$sig: main PID $pid, NRestarts $before; sending the signal"
    kill -"$sig" "$pid"

    after=$before
    for _ in $(seq 1 100); do
        after=$(systemctl --user show -p NRestarts --value "$UNIT")
        [ "$after" != "$before" ] && [ "$(systemctl --user is-active "$UNIT")" = active ] && break
        sleep 0.2
    done
    newpid=$(systemctl --user show -p MainPID --value "$UNIT")
    if [ "$after" -eq $((before + 1)) ]; then ok "SIG$sig: NRestarts went from $before to $after"; else bad "SIG$sig: NRestarts is $after (expected $((before + 1)))"; fi
    if [ "$(systemctl --user is-active "$UNIT")" = active ]; then ok "SIG$sig: the unit is active again"; else bad "SIG$sig: the unit did not come back" "$(systemctl --user status "$UNIT" --no-pager | head -8)"; fi
    if [ "$newpid" != "$pid" ] && [ "$newpid" != 0 ]; then ok "SIG$sig: Main PID changed ($pid -> $newpid)"; else bad "SIG$sig: Main PID is $newpid (was $pid)"; fi

    # The shell answers over IPC after the restart (polled, up to 10 s).
    local answered=0
    for i in $(seq 1 50); do
        if alkshell ipc call shell status 2>/dev/null | jq -e '.ok == true' >/dev/null 2>&1; then answered=1; break; fi
        sleep 0.2
    done
    if [ "$answered" = 1 ]; then ok "SIG$sig: shell status answers after the restart"; else bad "SIG$sig: shell status did not answer within 10 s"; fi

    sleep 1
    if journalctl --user -u "$UNIT" --since "$start" --no-pager 2>/dev/null | grep -qiE "$pattern"; then
        ok "SIG$sig: the journal records the crash"
    else
        bad "SIG$sig: no crash entry in the journal since $start" "journalctl --user -u $UNIT --since '$start'"
    fi
    if [ "$core" = yes ]; then
        if coredumpctl list --since "$start" --no-pager 2>/dev/null | grep -q "$pid"; then
            ok "SIG$sig: a coredump of PID $pid was recorded"
        else
            bad "SIG$sig: no coredump for PID $pid" "coredumpctl list --since '$start'" "(check systemd-coredump is enabled and the user may read it)"
        fi
    fi
}

crash_case ABRT "abort|SIGABRT|dumped core|Main process exited" yes
# Stay clear of the unit's start limit (5 starts in 10 s) between the two cases.
sleep 3
crash_case KILL "SIGKILL|killed|Main process exited" no

echo
echo "passed: $PASS, failed: $FAIL"
[ "$FAIL" -eq 0 ]
