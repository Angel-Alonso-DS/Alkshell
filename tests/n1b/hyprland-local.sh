#!/usr/bin/env bash
# N1b local tests for a running Hyprland session (run by the user, not part of `nix flake check`).
#
#   hyprland-local.sh [monitors|launch|all]     (default: all)
#
# monitors  FR-CORE-08, FR-CONF-11: creates a headless monitor with `hyprctl output create
#           headless`, checks that the running shell's assignment includes it (as `default`) with
#           the same PID, removes it and checks that it disappears. If `create headless` does not
#           work in this Hyprland, it stops with exit code 3: those tests become manual
#           (unplug DP-1).
# launch    FR-LAUN-07: a throwaway copy of the shell with the test harness runs as a transient
#           user service (same KillMode=control-group as the real unit); it launches a harmless
#           kitty window with launchEntry, the service is restarted and stopped, and the window
#           must survive both, be in `hyprctl clients` and live in its own cgroup. The real
#           alkshell unit and the real config and state are never touched.
#
# Everything created (headless output, transient service, window, temporary files) is removed
# on exit, also on failure. Needs: hyprctl, jq, systemctl, journalctl, kitty, uwsm.
set -u

HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
ROOT=$(cd "$HERE/../.." && pwd)
UNIT=${ALKSHELL_UNIT:-alkshell}
WHAT=${1:-all}
TMP=$(mktemp -d "${TMPDIR:-/tmp}/n1b-local.XXXXXX")
T0=$(date '+%Y-%m-%d %H:%M:%S')
PASS=0
FAIL=0
NEW_OUTPUT=""
TEST_UNIT=alkshell-n1b-test
APP_PID=""

ok() { PASS=$((PASS + 1)); echo "  ok   $1"; }
bad() { FAIL=$((FAIL + 1)); echo "  FAIL $1"; shift; for l in "$@"; do echo "       $l"; done; }
monitors() { hyprctl monitors all -j | jq -r '.[].name' | sort; }
main_pid() { systemctl --user show -p MainPID --value "$1"; }
status() { alkshell ipc call shell status; }

cleanup() {
    if [ -n "$NEW_OUTPUT" ] && monitors | grep -qx "$NEW_OUTPUT"; then
        hyprctl output remove "$NEW_OUTPUT" >/dev/null 2>&1
    fi
    systemctl --user stop "$TEST_UNIT.service" >/dev/null 2>&1
    systemctl --user reset-failed "$TEST_UNIT.service" >/dev/null 2>&1
    [ -n "$APP_PID" ] && kill "$APP_PID" 2>/dev/null
    rm -rf "$TMP"
}
trap cleanup EXIT

# Polls `$@` (a command) until it succeeds, up to 10 s.
wait_for() {
    local i
    for i in $(seq 1 100); do
        "$@" >/dev/null 2>&1 && return 0
        sleep 0.1
    done
    return 1
}

part_monitors() {
    echo "FR-CORE-08 / FR-CONF-11: headless monitor on the running shell (unit $UNIT)"
    local pid0 before after new s
    pid0=$(main_pid "$UNIT")
    if [ -z "$pid0" ] || [ "$pid0" = 0 ]; then
        echo "  the unit $UNIT is not running; start it first"
        return 2
    fi
    if ! status >"$TMP/status0.json" 2>&1 || ! jq -e '.monitors' "$TMP/status0.json" >/dev/null; then
        echo "  shell status has no monitor assignment: is the unit running N1b?"
        return 2
    fi
    before=$(jq -c '.monitors | keys' "$TMP/status0.json")
    echo "  PID $pid0, monitors before: $(monitors | tr '\n' ' ')| assignment: $before"
    after=$(monitors)
    hyprctl output create headless >"$TMP/create.out" 2>&1
    echo "  hyprctl output create headless -> $(cat "$TMP/create.out")"
    sleep 1
    new=$(comm -13 <(echo "$after") <(monitors) | head -1)
    if [ -z "$new" ]; then
        echo "  STOP: 'hyprctl output create headless' created no monitor in this Hyprland."
        echo "  The headless tests become manual (unplug and plug DP-1)."
        return 3
    fi
    NEW_OUTPUT=$new
    ok "headless monitor created: $new"
    if wait_for bash -c "alkshell ipc call shell status | jq -e --arg n '$new' '.monitors | has(\$n)'"; then
        ok "the assignment includes $new"
    else
        bad "the assignment does not include $new" "$(status | jq -c .monitors)"
    fi
    s=$(status)
    if jq -e --arg n "$new" '(.monitors[$n] | {visibility, hideDelay, height}) == (.config.monitors.default | {visibility, hideDelay, height})' <<<"$s" >/dev/null; then
        ok "$new uses the settings of default"
    else
        bad "$new does not use default" "$(jq -c --arg n "$new" '.monitors[$n]' <<<"$s")"
    fi
    if jq -e --argjson b "$before" --arg n "$new" '(.monitors | keys | sort) == (($b + [$n]) | sort)' <<<"$s" >/dev/null; then
        ok "the other monitors keep their assignment"
    else
        bad "unexpected assignment keys" "$(jq -c '.monitors | keys' <<<"$s")"
    fi
    [ "$(main_pid "$UNIT")" = "$pid0" ] && ok "PID unchanged after connecting ($pid0)" || bad "PID changed after connecting"

    hyprctl output remove "$new" >"$TMP/remove.out" 2>&1
    echo "  hyprctl output remove $new -> $(cat "$TMP/remove.out")"
    if wait_for bash -c "alkshell ipc call shell status | jq -e --arg n '$new' '.monitors | has(\$n) | not'"; then
        ok "$new disappeared from the assignment"
    else
        bad "$new is still in the assignment" "$(status | jq -c .monitors)"
    fi
    NEW_OUTPUT=""
    [ "$(status | jq -c '.monitors | keys')" = "$before" ] && ok "the assignment is back to $before" || bad "assignment differs from the start"
    [ "$(main_pid "$UNIT")" = "$pid0" ] && ok "PID unchanged after disconnecting ($pid0)" || bad "PID changed after disconnecting"
    if journalctl --user -u "$UNIT" --since "$T0" --no-pager | sed 's/\x1b\[[0-9;]*m//g' | grep -E 'monitors\] assignment changed' >"$TMP/changes.log"; then
        ok "journal records the assignment changes: $(wc -l <"$TMP/changes.log") lines"
    else
        bad "journal has no 'assignment changed' line"
    fi
}

part_launch() {
    echo "FR-LAUN-07: launchEntry survives a restart and a stop of the shell's unit"
    local qs data pid cg0 cg1 addr
    qs=$(grep -o '/nix/store/[^ "]*/bin/quickshell' "$(command -v alkshell)" | head -1)
    if [ -z "$qs" ] || [ ! -x "$qs" ]; then
        echo "  could not find the quickshell binary behind $(command -v alkshell)"
        return 2
    fi
    # Throwaway copy of the shell with the test harness (never part of the package).
    mkdir -p "$TMP/shell" "$TMP/data/applications" "$TMP/config/alkshell" "$TMP/state/alkshell"
    cp -r "$ROOT/shell/." "$TMP/shell/"
    chmod -R u+w "$TMP/shell"
    cp -r "$HERE/harness/." "$TMP/shell/"
    chmod -R u+w "$TMP/shell"
    cat >"$TMP/data/applications/alkshell-n1b-test.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=Alkshell N1b test
Exec=kitty --class alkshell-n1b-test sleep 600
EOF
    local kitty_dir
    kitty_dir=$(dirname "$(command -v kitty)")
    data=$TMP/data
    # shellcheck disable=SC2016  # $MAINPID is for systemd, not for this shell
    systemd-run --user --unit="$TEST_UNIT" --collect --quiet \
        -p "ExecStop=$qs kill --pid \$MAINPID" \
        -E XDG_CONFIG_HOME="$TMP/config" -E XDG_STATE_HOME="$TMP/state" \
        -E XDG_DATA_DIRS="$data:${XDG_DATA_DIRS:-/run/current-system/sw/share}" \
        -E PATH="$kitty_dir:/run/current-system/sw/bin" -E QT_QPA_PLATFORM=wayland -E QS_ICON_THEME=hicolor \
        "$qs" --no-color -p "$TMP/shell"
    if ! wait_for bash -c "[ \"\$(systemctl --user show -p MainPID --value $TEST_UNIT)\" != 0 ]"; then
        bad "the transient shell did not start" "$(journalctl --user -u "$TEST_UNIT" --no-pager | tail -5)"
        return 1
    fi
    pid=$(main_pid "$TEST_UNIT")
    ipc() { "$qs" ipc --pid "$(main_pid "$TEST_UNIT")" call "$@"; }
    wait_for bash -c "[ \"\$($qs ipc --pid $pid call harness session 2>/dev/null | jq -r .detected)\" = true ]"
    echo "  shell PID $pid, session: $(ipc harness session)"
    local i
    for i in $(seq 1 50); do [ "$(ipc harness launch alkshell-n1b-test)" = ok ] && break; sleep 0.1; done
    if wait_for bash -c "hyprctl clients -j | jq -e '.[] | select(.class == \"alkshell-n1b-test\")'"; then
        ok "the launched window is in hyprctl clients"
    else
        bad "no window with class alkshell-n1b-test" "$(journalctl --user -u "$TEST_UNIT" --no-pager | tail -5)"
        return 1
    fi
    APP_PID=$(hyprctl clients -j | jq -r '.[] | select(.class == "alkshell-n1b-test") | .pid' | head -1)
    cg0=$(cat "/proc/$APP_PID/cgroup")
    echo "  app PID $APP_PID, cgroup: $cg0"
    if grep -q "$TEST_UNIT.service" <<<"$cg0"; then
        bad "the app lives in the shell's cgroup"
    else
        ok "the app has a cgroup of its own (not $TEST_UNIT.service)"
    fi
    journalctl --user -u "$TEST_UNIT" --no-pager | sed 's/\x1b\[[0-9;]*m//g' | grep -E '\[exec\] (session|launch)' | sed 's/^/       journal: /'

    systemctl --user restart "$TEST_UNIT.service"
    wait_for bash -c "[ \"\$(systemctl --user show -p MainPID --value $TEST_UNIT)\" != $pid ] && [ \"\$(systemctl --user is-active $TEST_UNIT)\" = active ]"
    [ "$(systemctl --user is-active "$TEST_UNIT")" = active ] && ok "the shell unit restarted (new PID $(main_pid "$TEST_UNIT"))" || bad "the unit is not active after restart"
    kill -0 "$APP_PID" 2>/dev/null && ok "the app is alive after the restart" || bad "the app died on restart"
    hyprctl clients -j | jq -e '.[] | select(.class == "alkshell-n1b-test")' >/dev/null && ok "still in hyprctl clients after the restart" || bad "window gone after the restart"
    cg1=$(cat "/proc/$APP_PID/cgroup" 2>/dev/null)
    [ "$cg1" = "$cg0" ] && ok "same cgroup after the restart" || bad "cgroup changed" "$cg1"

    systemctl --user stop "$TEST_UNIT.service"
    sleep 1
    kill -0 "$APP_PID" 2>/dev/null && ok "the app is alive after stopping the unit" || bad "the app died when the unit stopped"
    hyprctl clients -j | jq -e '.[] | select(.class == "alkshell-n1b-test")' >/dev/null && ok "still in hyprctl clients after the stop" || bad "window gone after the stop"

    addr=$(hyprctl clients -j | jq -r '.[] | select(.class == "alkshell-n1b-test") | .address' | head -1)
    [ -n "$addr" ] && hyprctl dispatch closewindow "address:$addr" >/dev/null 2>&1
    sleep 1
    kill "$APP_PID" 2>/dev/null
    APP_PID=""
}

rc=0
case $WHAT in
monitors) part_monitors || rc=$? ;;
launch) part_launch || rc=$? ;;
all)
    part_monitors || rc=$?
    if [ "$rc" != 0 ]; then echo "  (monitors part ended with code $rc; running the launch part anyway)"; fi
    part_launch || rc=$?
    ;;
*) echo "usage: $0 [monitors|launch|all]"; exit 64 ;;
esac

echo
echo "passed: $PASS, failed: $FAIL (exit code of the run: $rc)"
[ "$FAIL" -eq 0 ] && [ "$rc" -eq 0 ]
