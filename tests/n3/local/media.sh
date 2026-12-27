#!/usr/bin/env bash
# N3 stage C in the Hyprland session — run it yourself, once per machine.
#
#   media.sh
#
# It reads the IPC, the journal, wpctl and the unit's processes, and asks you to look at the bar and to
# use audio, media, notifications, network and Bluetooth with your own hand. By itself it only:
# RESTARTS the alkshell unit (with ALKSHELL_DEBUG=1, set with systemctl --user set-environment and
# unset on exit), starts a few short transient user units, and toggles the mute an even number of
# times to measure latency, leaving it as it was. No sudo, no configuration change. Needs the unit
# running THIS checkout.
HERE_N3=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
OUT=${OUT:-/tmp/alkshell-n3-local-$(hostname)}
# shellcheck source=../../m0/local/lib.sh
. "$HERE_N3/../../m0/local/lib.sh"
# shellcheck source=../../stop-ordered.sh
. "$(dirname "${BASH_SOURCE[0]}")/../../stop-ordered.sh"
require_hyprland_057
command -v tee >/dev/null && exec > >(tee "$OUT/media.log") 2>&1
preflight || { summary; exit 1; }
ask() { local a; read -r -p "  $1 [y/n] " a </dev/tty; [ "$a" = y ] && ok "$2" || bad "$2"; }
pause() { read -r -p "  $1 (Enter) " _ </dev/tty; }
wait_shell() { local _; for _ in $(seq 1 50); do ipc shell status 2>/dev/null | jq -e '.bars | length > 0' >/dev/null 2>&1 && return 0; sleepms 200; done; return 1; }

WAS_MUTED=$(wpctl get-volume @DEFAULT_AUDIO_SINK@ | grep -c MUTED)
restore() {
    wpctl set-mute @DEFAULT_AUDIO_SINK@ "$WAS_MUTED"
    systemctl --user unset-environment ALKSHELL_DEBUG
    unit_restart_ordered || stop_here
}
trap 'restore; cleanup' EXIT
systemctl --user set-environment ALKSHELL_DEBUG=1
started=$(date '+%Y-%m-%d %H:%M:%S')
unit_restart_ordered || stop_here
wait_shell || { bad "the shell did not come back after the restart"; summary; exit 1; }
sleepms 4000   # SwayNC, PipeWire, NetworkManager and BlueZ detection
S=$(ipc shell status)
C=$(ipc shell capabilities)
J() { journalctl --user -u alkshell --since "$started" -o cat --no-pager | sed 's/\x1b\[[0-9;]*m//g'; }
has() { jq -e --arg m "$1" '.modules | index($m)' <<<"$S" >/dev/null; }
configured() { jq -r --arg m "$1" '.config.modules[$m].action.type // "none"' <<<"$S"; }
echo "  capabilities: $(jq -c '.capabilities | {audio, network, bluetooth, notifications}' <<<"$C")"
for m in audio mpris; do has "$m" && ok "module $m is loaded" || bad "module $m is not loaded"; done
E=$(ipc shell errors)
jq -e '.errors == []' <<<"$E" >/dev/null && ok "shell errors is empty" || info "shell errors: $(jq -c '[.errors[] | {module, message}]' <<<"$E")"
J | grep -E 'this machine has no|swaync|SwayNC' | head -5 | sed 's/^/  /'
ask "Order and groups of the bar as in Waybar (centre ends: date, network, Bluetooth; right: player, volume, brightness, battery, notifications, powermenu)? Note the differences" "lists, order and cuts"
ask "Tones and dividers like Waybar (no divider between network and Bluetooth; player and notifications without background)?" "tones and dividers"

echo "Audio (FR-BAR-10): $(wpctl get-volume @DEFAULT_AUDIO_SINK@)"
ask "Does the bar show that volume?" "volume on the bar"
ask "Change it with the volume KEYS. Does the bar follow at once?" "a change made elsewhere shows at once"
mark
pause "Scroll UP over the volume several times past 100 %, then DOWN twice"
v=$(wpctl get-volume @DEFAULT_AUDIO_SINK@ | awk '{ print $2 }')
python3 -I -c "import sys; sys.exit(float(sys.argv[1]) > 1.0)" "$v" && ok "volume $v: not above 100 %" || bad "volume $v is above 100 %"
if log_has 'wpctl.*5%\+' && log_has 'wpctl.*5%-'; then ok "journal: wpctl ran in both directions"
else bad "journal: wpctl did not run in both directions" "wheel deltas the shell received: $(logs | grep -c '\[wheel\] delta') (positive up, negative down); first and last:" "$(logs | grep '\[wheel\] delta' | sed -n '1,4p;$p')" "wpctl runs: up $(logs | grep -c 'run .*wpctl.*5%+'), down $(logs | grep -c 'run .*wpctl.*5%-')"; fi
pause "CLICK the volume once"
wpctl get-volume @DEFAULT_AUDIO_SINK@ | grep -q MUTED && ok "the click muted" || bad "the click did not mute"
ask "Muted icon shown, percentage kept?" "muted look"
pause "CLICK it again to unmute"

echo "exec actions: systemd-run, with the PATH of the unit (FR-SEC-02, FR-CORE-09)"
UNIT_PATH=$(systemctl --user show alkshell -p Environment --value | tr ' ' '\n' | sed -n 's/^PATH=//p')
as_unit() { env -i PATH="$UNIT_PATH" XDG_RUNTIME_DIR="$XDG_RUNTIME_DIR" DBUS_SESSION_BUS_ADDRESS="$DBUS_SESSION_BUS_ADDRESS" systemd-run --user --quiet --collect --wait --expand-environment=no "$@"; }
for t in lua rofi; do
    if command -v $t >/dev/null; then
        as_unit -- env -- $t -v >/dev/null 2>&1 && ok "$t (session PATH only) runs from the unit's PATH" || bad "$t does not run through systemd-run"
    fi
done
out=$(as_unit --pipe -- env -- printf '%s' '$HOME ${PATH} a$$b')
[ "$out" = '$HOME ${PATH} a$$b' ] && ok "arguments arrive as written, nothing expanded" || bad "arguments were expanded" "$out"
as_unit -- env -- bash -c 'exit 7'; rc=$?
[ "$rc" -eq 7 ] && ok "the exit code comes back" || bad "exit code $rc instead of 7"

echo "Latency of an exec action (mute)"
# Seconds from $1 until the shell saw the mute change (its debug line).
effect_after() { journalctl --user -u alkshell --since "@$1" -o short-unix --no-pager | awk -v t0="$1" '/\[adapter:audio\] muted/ { printf "%.0f\n", ($1 - t0) * 1000; exit }'; }
median() { sort -n | awk '{ a[NR] = $1 } END { if (NR) printf "%d ms (n=%d, min %d, max %d)", a[int((NR + 1) / 2)], NR, a[1], a[NR] }'; }
: >"$OUT/lat-direct"; : >"$OUT/lat-run"
for _ in $(seq 1 10); do
    t0=$(date +%s.%N); wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle; sleepms 700; effect_after "$t0" >>"$OUT/lat-direct"
    t0=$(date +%s.%N); systemd-run --user --quiet --collect --wait --expand-environment=no -- env -- wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle; sleepms 700; effect_after "$t0" >>"$OUT/lat-run"
done
info "same command launched by this script, until the shell sees it: direct $(median <"$OUT/lat-direct"); through systemd-run $(median <"$OUT/lat-run")"
since=$(date +%s.%N)
pause "Now CLICK the volume on the bar 10 times, about one per second (muted and unmuted alternate)"
journalctl --user -u alkshell --since "@$since" -o short-unix --no-pager | awk '
    /\[module:audio\] exec action/ { t0 = $1; next }
    t0 && /\[adapter:audio\] muted/ { printf "%.0f\n", ($1 - t0) * 1000; t0 = 0 }' >"$OUT/lat-click"
[ -s "$OUT/lat-click" ] && info "your clicks (through systemd-run), from the click to the effect in the shell: $(median <"$OUT/lat-click")" || bad "no click was found in the journal"
journalctl --user -u alkshell --since "@$since" -o cat --no-pager | grep -qF '"systemd-run","--user"' && ok "journal: the click ran through systemd-run" || bad "journal: the click did not run through systemd-run"
ask "Does a click on the volume feel immediate?" "latency is acceptable"

echo "Media (mpris)"
ask "With nothing playing and no player open, is the player module hidden?" "hidden without a player"
ask "Play something. Icon, title and artist (cut with … if long), following changes of track and pause?" "player text"
ask "LEFT click on the player: does it pause, and on another click resume? And do the keyboard's play/pause keys still work?" "left click play-pause"

echo "Notifications"
if has notifications; then
    n=$(cat "/sys/fs/cgroup$(systemctl --user show alkshell -p ControlGroup --value)/cgroup.procs" | while read -r p; do tr '\0' ' ' <"/proc/$p/cmdline" 2>/dev/null; echo; done | grep -c 'swaync-client -swb')
    [ "$n" -eq 1 ] && ok "one swaync-client -swb in the unit" || bad "$n swaync-client -swb processes in the unit"
    # The notification goes over D-Bus (notify-send is not installed), as FR-PROF-07 does. The event
    # the shell received is checked in the journal; only the drawing is asked.
    before=$(swaync-client -c -sw)
    mark
    sent=$(busctl --user call org.freedesktop.Notifications /org/freedesktop/Notifications org.freedesktop.Notifications Notify 'susssasa{sv}i' alkshell-test 0 '' 'Alkshell test' 'hello' 0 0 0 2>&1)
    want=$((before + 1))
    got=false
    for _ in $(seq 1 50); do
        logs | grep -qF "[adapter:notifications] event" && logs | grep -F "[adapter:notifications] event" | grep -qF "\"text\": \"$want\"" && { got=true; break; }
        sleepms 100
    done
    $got && ok "the shell received the event with count $want" || bad "no [adapter:notifications] event with count $want in the journal" "busctl: $sent" "events: $(logs | grep -F '[adapter:notifications] event' | tail -3)"
    ask "Does the bell show $want, as soon as the notification appeared?" "count drawn"
    id=$(awk '{print $2}' <<<"$sent")
    [ -n "$id" ] && busctl --user call org.freedesktop.Notifications /org/freedesktop/Notifications org.freedesktop.Notifications CloseNotification u "$id" >/dev/null 2>&1
    ask "LEFT click on the bell: does the SwayNC panel open and close?" "left click"
    ask "RIGHT click: do-not-disturb on (struck bell), and again off?" "right click"
    ipc notifications toggle | jq -e '.ok' >/dev/null && ok "notifications.toggle over IPC" || bad "notifications.toggle failed"
    pause "Close the panel"
    ipc notifications toggle >/dev/null
    for f in toggleDnd toggleDnd; do ipc notifications $f | jq -e '.ok' >/dev/null && ok "notifications.$f" || bad "notifications.$f failed"; sleepms 500; done
else
    bad "module notifications is not loaded"
fi

echo "Network and Bluetooth"
echo "  network: essid = $(jq -r '.config.modules.network.essid // false' <<<"$S") (with true and on Wi-Fi: icon and network name)"
ask "Spacing around network, Bluetooth, player and bell as in Waybar (network: 4 px left, 6 px right)?" "margins"
for m in network bluetooth; do
    if ! has "$m"; then info "$m is not loaded (see the lines above)"; continue; fi
    ask "Is the $m icon right for the present state? Change the state (Wi-Fi or adapter off, a device) and check that it follows" "$m icon"
    mark
    if [ "$(configured "$m")" = exec ]; then
        ask "Click on $m: does your configured action start? (the unit's PATH differs from your shell's)" "$m click runs the action"
        [ -n "$(log_problems)" ] && bad "problems running the $m action" "$(log_problems | head -3)"
    else
        ipc "$m" activate | jq -e '.ok == false' >/dev/null && ok "$m.activate without an action: ok false" || bad "$m.activate without an action did not answer ok false"
    fi
done
ask "Hover over network, Bluetooth, player, volume and the bell: only the text changes, and only where a click does something?" "hover"

echo "Stop"
last=$(pgrep -f 'swaync-client -swb' | sort | tr '\n' ' ')
unit_restart_ordered || stop_here; wait_shell; sleepms 3000
now=$(pgrep -f 'swaync-client -swb' | sort | tr '\n' ' ')
info "swaync-client -swb before: $last after: $now (Waybar may own one, which keeps its PID)"
n=$(wc -w <<<"$now"); m=$(wc -w <<<"$last")
[ "$n" -le "$m" ] && ok "a restart leaves no extra swaync-client" || bad "a restart left an extra swaync-client"
J | grep -E '^\s*(WARN|ERROR)' | head -10 | sed 's/^/  /'
summary
