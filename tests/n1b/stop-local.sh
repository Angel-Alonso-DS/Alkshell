#!/usr/bin/env bash
# Local test of the unit's ExecStop (needs a systemd user manager; not part of `nix flake check`).
# Two transient user services run a throwaway copy of the shell with the test harness (offscreen):
#   A has ExecStop=<quickshell> kill --pid $MAINPID, exactly as the Home Manager module sets it;
#   B is the same shell without ExecStop: the control, and "another instance" that must not be touched.
# `systemctl --user stop A` must write A's pending launcher.history, end without errors and leave B
# alone. Stopping B without ExecStop shows what is lost without it. Your real alkshell unit is not
# touched. Everything is removed on exit.
set -u

HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
ROOT=$(cd "$HERE/../.." && pwd)
if [ -z "${QUICKSHELL:-}" ]; then
    QUICKSHELL=$(nix build --inputs-from "$ROOT" nixpkgs#quickshell --no-link --print-out-paths)/bin/quickshell || exit 2
fi
TMP=$(mktemp -d "${TMPDIR:-/tmp}/n1b-stop.XXXXXX")
UA=alkshell-n1b-stop-a
UB=alkshell-n1b-stop-b
PASS=0
FAIL=0
ok() { PASS=$((PASS + 1)); echo "  ok   $1"; }
bad() { FAIL=$((FAIL + 1)); echo "  FAIL $1"; shift; for l in "$@"; do echo "       $l"; done; }
cleanup() {
    systemctl --user stop "$UA.service" "$UB.service" >/dev/null 2>&1
    systemctl --user reset-failed "$UA.service" "$UB.service" >/dev/null 2>&1
    rm -rf "$TMP"
}
trap cleanup EXIT

mkdir -p "$TMP/shell" "$TMP/a/state" "$TMP/b/state" "$TMP/a/config" "$TMP/b/config"
cp -r "$ROOT/shell/." "$TMP/shell/"
chmod -R u+w "$TMP/shell"
cp -r "$HERE/harness/." "$TMP/shell/"
chmod -R u+w "$TMP/shell"

launch() { # name unit [extra systemd-run args...]
    local n=$1 u=$2
    shift 2
    systemd-run --user --unit="$u" --quiet "$@" \
        -E XDG_CONFIG_HOME="$TMP/$n/config" -E XDG_STATE_HOME="$TMP/$n/state" -E XDG_CACHE_HOME="$TMP/$n/cache" \
        -E QT_QPA_PLATFORM=offscreen \
        "$QUICKSHELL" --no-color -p "$TMP/shell"
}
pid_of() { systemctl --user show -p MainPID --value "$1"; }
ipc() { local pid=$1; shift; "$QUICKSHELL" ipc --pid "$pid" call "$@"; }
wait_ipc() {
    local i
    for i in $(seq 1 100); do ipc "$1" shell status >/dev/null 2>&1 && return 0; sleep 0.1; done
    return 1
}

# shellcheck disable=SC2016  # $MAINPID is for systemd, not for this shell
launch a "$UA.service" -p "ExecStop=$QUICKSHELL kill --pid \$MAINPID"
launch b "$UB.service"
PA=$(pid_of "$UA.service")
PB=$(pid_of "$UB.service")
wait_ipc "$PA" && wait_ipc "$PB" || { bad "the instances did not start" "$(journalctl --user -u "$UA.service" --no-pager | tail -3)"; exit 1; }
echo "  A (ExecStop) PID $PA, B (control, no ExecStop) PID $PB"
systemctl --user show -p ExecStop --value "$UA.service" | sed 's/^/       unit A ExecStop: /' | cut -c1-200

echo "systemctl --user stop A, right after a launcher.history change (inside the 500 ms delay)"
ipc "$PA" harness setKey launcher.history '{"a":1}' >/dev/null
T=$(date +%s%N)
systemctl --user stop "$UA.service"
echo "  stop returned in $((($(date +%s%N) - T) / 1000000)) ms"
sleep 0.5
if jq -e '.launcher.history.a == 1' "$TMP/a/state/alkshell/state.json" >/dev/null 2>&1; then
    ok "the pending launcher.history was written on stop"
else
    bad "the pending launcher.history was lost on stop" "$(cat "$TMP/a/state/alkshell/state.json" 2>&1)"
fi
kill -0 "$PA" 2>/dev/null && bad "A's process is still alive" || ok "A's process ended"
if systemctl --user is-failed "$UA.service" >/dev/null 2>&1; then
    bad "unit A is in failed state" "$(systemctl --user status "$UA.service" --no-pager 2>&1 | head -8)"
else
    ok "unit A ended without errors (not failed)"
fi
J=$(journalctl --user -u "$UA.service" --no-pager | sed 's/\x1b\[[0-9;]*m//g')
if grep -qiE 'failed|SIGKILL|timed out|code=killed|status=[1-9]' <<<"$J"; then
    bad "A's journal mentions a failure" "$(grep -iE 'failed|SIGKILL|timed out|code=killed|status=[1-9]' <<<"$J")"
else
    ok "A's journal has no failure, kill or timeout line"
fi
echo "       A's journal (last lines):"
tail -6 <<<"$J" | cut -c1-200 | sed 's/^/       | /'

ipc "$PB" shell status >/dev/null 2>&1 && [ "$(pid_of "$UB.service")" = "$PB" ] && ok "B (another instance of the same shell) is untouched" || bad "B was affected by stopping A"

echo "control: systemctl --user stop B (no ExecStop)"
ipc "$PB" harness setKey launcher.history '{"b":1}' >/dev/null
systemctl --user stop "$UB.service"
sleep 0.5
if jq -e '.launcher.history.b == 1' "$TMP/b/state/alkshell/state.json" >/dev/null 2>&1; then
    bad "without ExecStop the pending change was written (the control proves nothing)"
else
    ok "without ExecStop the pending change is lost: ExecStop is what saves it"
fi

echo
echo "passed: $PASS, failed: $FAIL"
[ "$FAIL" -eq 0 ]
