#!/usr/bin/env bash
# Local test of NFR-REC-01 (not part of `nix flake check`; needs the real alkshell.service, installed
# with the Home Manager module). It sends SIGABRT to the shell's main process and checks that:
#   - systemd restarts it (NRestarts +1, the unit is active again),
#   - the journal has the crash,
#   - a coredump was recorded (coredumpctl).
# WARNING: it kills your running shell. The bar disappears for about a second (RestartSec) and
# comes back. Run it only when that does not matter.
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
pid=$(systemctl --user show -p MainPID --value "$UNIT")
before=$(systemctl --user show -p NRestarts --value "$UNIT")
start=$(date '+%Y-%m-%d %H:%M:%S')
echo "main PID $pid, NRestarts $before; sending SIGABRT"
kill -ABRT "$pid"

after=$before
for _ in $(seq 1 100); do
    after=$(systemctl --user show -p NRestarts --value "$UNIT")
    [ "$after" != "$before" ] && [ "$(systemctl --user is-active "$UNIT")" = active ] && break
    sleep 0.2
done
newpid=$(systemctl --user show -p MainPID --value "$UNIT")
if [ "$after" -eq $((before + 1)) ]; then ok "NRestarts went from $before to $after"; else bad "NRestarts is $after (expected $((before + 1)))"; fi
if [ "$(systemctl --user is-active "$UNIT")" = active ] && [ "$newpid" != "$pid" ]; then ok "the unit is active again (new PID $newpid)"; else bad "the unit did not come back" "$(systemctl --user status "$UNIT" --no-pager | head -8)"; fi

sleep 1
if journalctl --user -u "$UNIT" --since "$start" --no-pager 2>/dev/null | grep -qiE "abort|SIGABRT|dumped core|Main process exited"; then
    ok "the journal records the crash"
else
    bad "no crash entry in the journal since $start" "journalctl --user -u $UNIT --since '$start'"
fi
if coredumpctl list --since "$start" --no-pager 2>/dev/null | grep -q "$pid"; then
    ok "a coredump of PID $pid was recorded"
else
    bad "no coredump for PID $pid" "coredumpctl list --since '$start'" "(check systemd-coredump is enabled and the user may read it)"
fi

echo
echo "passed: $PASS, failed: $FAIL"
[ "$FAIL" -eq 0 ]
