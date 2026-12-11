#!/usr/bin/env bash
# Shared by the M0 suites: a private D-Bus (S6, variant V-A) with a dbusmock power-profiles-daemon.
# The caller sets HERE (tests/m0) and sources tests/lib.sh first.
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

# Bus traffic: size of the monitor log, and what came after a given size.
mon_size() { wc -c <"$MON"; }
mon_since() { tail -c +$(($1 + 1)) "$MON"; }
calls_since() { mon_since "$1" | grep '^method call' | grep -vcE 'member=(Hello|AddMatch|BecomeMonitor)'; }
sets_since() { mon_since "$1" | grep -c 'member=Set$'; }
