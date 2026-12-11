#!/usr/bin/env bash
# M0 stage 1 automated tests (T): power adapter, `power` IPC target and the power part of
# `shell capabilities`, with real instances on the offscreen platform against a dbusmock
# power-profiles-daemon on a private bus (S6, variant V-A).
#
# Environment: QUICKSHELL, SHELL_DIR (see tests/lib.sh).
# Needs on PATH: bash, coreutils, jq, grep, sed, dbus (dbus-daemon, dbus-monitor), systemd (busctl)
# and python3 with python-dbusmock and dbus-python.
set -u

HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=../lib.sh
source "$HERE/../lib.sh"
clean() { sed 's/\x1b\[[0-9;]*m//g' "$LOG"; }
ctl() { python3 "$HERE/ctl.py" "$@"; }
# poll <seconds> <command...>: succeeds as soon as the command does.
poll() {
    local t=$1 i
    shift
    for i in $(seq 1 $((t * 10))); do
        "$@" >/dev/null 2>&1 && return 0
        sleep 0.1
    done
    return 1
}
mock_profile() { ctl get | jq -r .ActiveProfile; }
mock_is() { [ "$(mock_profile)" = "$1" ]; }
policy_is() { [ "$(power_get)" = "$1" ]; }
caps_ready() { caps | jq -e '.ready == true'; }
list_is() { ipc power list | jq -e --argjson e "$1" '.policies == $e'; }
log_has() { clean | grep -qF -- "$1"; }
power_get() { ipc power get | jq -r '.policy // "error"'; }
caps() { ipc shell capabilities | jq -c .capabilities.power; }
# Bus traffic: size of the monitor log, and what came after a given size.
mon_size() { wc -c <"$MON"; }
mon_since() { tail -c +$(($1 + 1)) "$MON"; }
calls_since() { mon_since "$1" | grep '^method call' | grep -vcE 'member=(Hello|AddMatch|BecomeMonitor)'; }
sets_since() { mon_since "$1" | grep -c 'member=Set$'; }

# up <name> <mock>: a private bus (a custom configuration with the socket under the work dir),
# a bus monitor and, unless <mock> is "none", the mock ppd (ActiveProfile power-saver; with
# "noperf" it has no performance profile). Sets ADDR and MON.
up() {
    local name=$1 mock=$2 d=$WORK/bus-$1 i
    mkdir -p "$d"
    cat >"$d/bus.conf" <<EOF
<!DOCTYPE busconfig PUBLIC "-//freedesktop//DTD D-Bus Bus Configuration 1.0//EN"
 "http://www.freedesktop.org/standards/dbus/1.0/busconfig.dtd">
<busconfig>
  <type>session</type>
  <listen>unix:path=$d/sock</listen>
  <auth>EXTERNAL</auth>
  <policy context="default">
    <allow send_destination="*" eavesdrop="true"/>
    <allow eavesdrop="true"/>
    <allow own="*"/>
  </policy>
</busconfig>
EOF
    dbus-daemon --config-file="$d/bus.conf" --nofork --print-address >"$d/addr" 2>"$d/daemon.log" &
    PIDS+=("$!")
    for i in $(seq 1 50); do [ -s "$d/addr" ] && break; sleep 0.1; done
    ADDR=$(head -1 "$d/addr")
    export DBUS_SYSTEM_BUS_ADDRESS=$ADDR
    EXTRA_ENV=(DBUS_SYSTEM_BUS_ADDRESS="$ADDR")
    MON=$d/monitor.log
    dbus-monitor --address "$ADDR" >"$MON" 2>&1 &
    PIDS+=("$!")
    sleep 0.3
    [ "$mock" = none ] && return 0
    python3 -m dbusmock --system -t upower_power_profiles_daemon -p '{"ActiveProfile":"power-saver"}' >"$d/mock.log" 2>&1 &
    PIDS+=("$!")
    ctl wait-name 10 >/dev/null || bad "mock ppd did not register on the private bus"
    [ "$mock" = noperf ] && ctl drop performance
    return 0
}

# =========================================================================
echo "FR-POL-01 / 02 / 04 / 05, FR-POL-06 (null), FR-CAP-01: adapter against the mock"
up main full
M0=$(mon_size)
start power - - || exit 1
expect "the adapter becomes ready" poll 10 caps_ready
echo "  info adapter log:"
clean | grep '\[adapter:power\]' | sed 's/^/       | /'
C=$(caps)
check "FR-CAP-01: power is available with its policies" '.available == true and .ready == true and .policies == ["power-saver","normal","performance"]' "$C"
check "FR-POL-02: power list is {power-saver, normal, performance} and the active policy" \
    '.ok == true and .policies == ["power-saver","normal","performance"] and .active == "power-saver"' "$(ipc power list)"
check "power get reports what the mock reports" '.ok == true and .policy == "power-saver"' "$(ipc power get)"
expect "FR-POL-06 (null) / FR-CAP-01: starting and detecting wrote nothing to the bus" test "$(sets_since "$M0")" = 0
expect "FR-CAP-01: the mock still has the profile it started with" test "$(mock_profile)" = power-saver

for pair in normal:balanced performance:performance power-saver:power-saver; do
    policy=${pair%%:*}
    want=${pair##*:}
    R=$(ipc power set "$policy")
    check "FR-POL-01: set $policy answers ok" ".ok == true and .requested == \"$policy\"" "$R"
    expect "FR-POL-01: $policy is $want in the mock" poll 5 mock_is "$want"
    expect "FR-POL-01: power get follows ($policy)" poll 5 policy_is "$policy"
done

ctl set-active balanced
expect "FR-POL-04: an external change (balanced) is reflected" poll 5 policy_is normal
ctl set-active performance
expect "FR-POL-04: an external change (performance) is reflected" poll 5 policy_is performance
ctl set-active power-saver
expect "FR-POL-04: an external change (power-saver) is reflected" poll 5 policy_is power-saver

# FR-POL-05: the visual profile and the power policy do not touch each other.
P0=$(ipc profile get | jq -r .profile)
ipc power set normal >/dev/null
poll 5 policy_is normal
check "FR-POL-05: changing the policy does not change the visual profile" ".profile == \"$P0\"" "$(ipc profile get)"
ipc profile set minimal >/dev/null
check "FR-POL-05: changing the visual profile did change it" '.profile == "minimal"' "$(ipc profile get)"
sleep 0.5
check "FR-POL-05: ...and the policy is still normal" '.policy == "normal"' "$(ipc power get)"
expect "FR-POL-05: ...and so is the mock" test "$(mock_profile)" = balanced

# FR-POL-02: the daemon retires and brings back performance without restarting the shell.
ctl drop performance
expect "FR-POL-02: retiring performance updates the list" poll 5 list_is '["power-saver","normal"]'
check "FR-POL-02: capabilities follow" '.policies == ["power-saver","normal"]' "$(caps)"
M1=$(mon_size)
R=$(ipc power set performance)
check "FR-POL-02: performance is rejected while retired" '.ok == false and (.error | test("performance"))' "$R"
expect "...and nothing was sent to the bus" test "$(sets_since "$M1")" = 0
ctl add performance
expect "FR-POL-02: bringing performance back updates the list" poll 5 list_is '["power-saver","normal","performance"]'
ctl set-active performance
poll 5 policy_is performance
ctl drop performance
poll 5 list_is '["power-saver","normal"]'
check "FR-POL-02: performance retired while active: the active policy is what the mock reports" '.policy == "performance"' "$(ipc power get)"
ctl set-active balanced
expect "FR-POL-02: ...and follows when the mock changes it" poll 5 policy_is normal

M1=$(mon_size)
R=$(ipc power set bogus)
check "power set with an unknown policy is rejected without changing state" '.ok == false and (.error | test("bogus"))' "$R"
expect "...and nothing was sent to the bus" test "$(sets_since "$M1")" = 0
check "...and the policy is unchanged" '.policy == "normal"' "$(ipc power get)"

sleep 2
M1=$(mon_size)
sleep 60
N=$(calls_since "$M1")
expect "FR-POL-04: in 60 s of rest the shell made no calls on the bus (saw $N)" test "$N" = 0
expect "...and the shell is still alive" alive
stop

# =========================================================================
echo "FR-POL-06: power.initial"
echo '{"version":1,"power":{"initial":"performance"}}' >"$WORK/initial-perf.json"
up initial full
M0=$(mon_size)
start initial-perf "$WORK/initial-perf.json" - || exit 1
expect "power.initial=performance is applied after ready" poll 10 mock_is performance
expect "...with exactly one write" test "$(sets_since "$M0")" = 1
check "...and the adapter reports it" '.policy == "performance"' "$(ipc power get)"
stop

echo '{"version":1,"power":{"initial":"normal"}}' >"$WORK/initial-normal.json"
up initial-same full
ctl set-active balanced
M0=$(mon_size)
start initial-same "$WORK/initial-normal.json" - || exit 1
expect "the adapter is ready" poll 10 caps_ready
sleep 1
expect "power.initial equal to the active policy writes nothing" test "$(sets_since "$M0")" = 0
stop

up initial-missing noperf
M0=$(mon_size)
start initial-missing "$WORK/initial-perf.json" - || exit 1
expect "the adapter is ready" poll 10 caps_ready
sleep 1
expect "power.initial unavailable: warning in the log" grep -q 'power.initial "performance" is not available' <<<"$(clean)"
expect "...and nothing was written" test "$(sets_since "$M0")" = 0
expect "...and the mock kept its profile" test "$(mock_profile)" = power-saver
check "...and the list has no performance" '.policies == ["power-saver","normal"]' "$(caps)"
stop

# =========================================================================
echo "FR-POL-03 (adapter part): no ppd"
up absent none
start absent - - || exit 1
expect "the adapter reports the missing service in the log" poll 10 log_has 'restart alkshell'
W1=$(clean | grep '\[adapter:power\]' | head -3)
expect "a warning names power-profiles-daemon and the restart command" grep -q 'warn\|WARN' <<<"$W1"
check "FR-CAP-01: power is unavailable" '.available == false and .ready == false and .policies == []' "$(caps)"
check "power list is an error" '.ok == false and (.error | test("not available"))' "$(ipc power list)"
check "power get is an error" '.ok == false' "$(ipc power get)"
check "power set is an error and changes nothing" '.ok == false' "$(ipc power set normal)"
check "the rest of the shell works (shell status)" '.ok == true' "$(status)"
check "the rest of the shell works (profile get)" '.ok == true' "$(ipc profile get)"
check "the adapter warning is in the problems log" '[.log[] | select(.module == "adapter:power" and .level == "warn")] | length == 1' "$(errors)"
stop

echo "FR-POL-03 (adapter part): no system bus at all"
EXTRA_ENV=(DBUS_SYSTEM_BUS_ADDRESS="unix:path=$WORK/no-such-socket")
start nobus - - || exit 1
expect "the adapter reports the missing service in the log" poll 10 log_has 'restart alkshell'
check "power is unavailable" '.available == false' "$(caps)"
check "power get is an error" '.ok == false' "$(ipc power get)"
check "the rest of the shell works" '.ok == true' "$(status)"
stop

echo
echo "passed: $PASS, failed: $FAIL"
[ "$FAIL" -eq 0 ]
