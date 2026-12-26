# The battery adapter against a dbusmock UPower on a private bus, sourced by run.sh: a machine with a
# battery must not log "no battery", and one without it logs the line once, at info level.
upower_bus() { # name present(true|false) [state timeToEmpty timeToFull]: a private bus with a UPower whose display device is set
    HERE=$HERE/../m0 up "$1" none
    python3 -m dbusmock --system -t upower >"$WORK/bus-$1/mock.log" 2>&1 &
    PIDS+=("$!")
    local i
    for i in $(seq 1 100); do
        busctl --system status org.freedesktop.UPower >/dev/null 2>&1 && break
        sleep 0.1
    done
    # type=battery(2), state=discharging(2), percentage, energy, full, rate, to empty, to full, present, icon, warning
    busctl --system call org.freedesktop.UPower /org/freedesktop/UPower org.freedesktop.DBus.Mock SetupDisplayDevice \
        uuddddxxbsu 2 "${3:-2}" 98 49 50 5 "${4:-3600}" "${5:-0}" "$2" battery 1 >/dev/null || bad "SetupDisplayDevice failed"
}
printf '%s\n' '{ "version": 1, "monitors": { "default": { "modules": { "left": [], "center": ["time"], "right": ["battery"] } } } }' >"$WORK/config-battery.json"

echo "FR-MENU-11: with a battery, the module shows and no 'no battery' line is logged"
upower_bus laptop true
start battery "$WORK/config-battery.json" - harness || exit 1
ready || bad "the bar did not come up"
shows "the battery module is shown" battery '.shown'
shows "FR-BAR-11: discharging, 3600 s left: the time as {H}h {M}min" battery '.tooltipText == "Discharging: 1h 0min"'
sleep 1
check "no 'no battery' line" '. == 0' "$(log_count 'no battery on this machine')"
stop

echo "FR-BAR-11: charging with 2700 s to full, and full / discharging with no estimate give the state"
upower_bus charging true 1 0 2700
start battery-charging "$WORK/config-battery.json" - harness || exit 1
ready || bad "the bar did not come up"
shows "charging: the time to full" battery '.tooltipText == "Charging: 0h 45min"'
stop
upower_bus full true 4 0 0
start battery-full "$WORK/config-battery.json" - harness || exit 1
ready || bad "the bar did not come up"
shows "fully charged: the state, no time" battery '.tooltipText == "Fully charged"'
stop
upower_bus noestimate true 2 0 0
start battery-noestimate "$WORK/config-battery.json" - harness || exit 1
ready || bad "the bar did not come up"
shows "discharging with no estimate: the state alone" battery '.tooltipText == "Discharging"'
stop

echo "FR-MENU-11: without a battery, one info line and the module hidden"
upower_bus desktop false
start no-battery "$WORK/config-battery.json" - harness || exit 1
ready || bad "the bar did not come up"
sleep 1.5
check "the battery module is hidden" '.ok and (.shown == false)' "$(module battery)"
expect "one info line" test "$(log_count 'no battery on this machine')" = 1
expect "at info level" grep -qE 'INFO.*\[adapter:battery\] no battery on this machine' <<<"$(clean)"
check "and nothing about it in shell errors" '[.errors[] | select(.module == "battery" or .module == "adapter:battery")] == []' "$(errors)"
stop
EXTRA_ENV=()
unset DBUS_SYSTEM_BUS_ADDRESS
