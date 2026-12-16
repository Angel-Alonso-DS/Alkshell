#!/usr/bin/env bash
# N3 stage C in the Hyprland session — run it yourself, once per machine.
#
#   media.sh
#
# It reads the IPC, the journal, wpctl and the unit's processes, and asks you to look at the bar and to
# use audio, media, notifications, network and Bluetooth with your own hand. It changes nothing by
# itself, except that it RESTARTS the alkshell unit once at the start. No sudo, no configuration
# change. Needs the unit running THIS checkout.
HERE_N3=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
OUT=${OUT:-/tmp/alkshell-n3-local-$(hostname)}
# shellcheck source=../../m0/local/lib.sh
. "$HERE_N3/../../m0/local/lib.sh"
command -v tee >/dev/null && exec > >(tee "$OUT/media.log") 2>&1
preflight || { summary; exit 1; }
ask() { local a; read -r -p "  $1 [y/n] " a </dev/tty; [ "$a" = y ] && ok "$2" || bad "$2"; }
pause() { read -r -p "  $1 (Enter) " _ </dev/tty; }
wait_shell() { local _; for _ in $(seq 1 50); do ipc shell status 2>/dev/null | jq -e '.bars | length > 0' >/dev/null 2>&1 && return 0; sleepms 200; done; return 1; }

started=$(date '+%Y-%m-%d %H:%M:%S')
systemctl --user restart alkshell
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
log_has 'wpctl.*5%\+' && log_has 'wpctl.*5%-' && ok "journal: wpctl ran in both directions" || bad "journal: wpctl did not run in both directions"
pause "CLICK the volume once"
wpctl get-volume @DEFAULT_AUDIO_SINK@ | grep -q MUTED && ok "the click muted" || bad "the click did not mute"
ask "Muted icon shown, percentage kept?" "muted look"
pause "CLICK it again to unmute"

echo "Media (mpris)"
ask "With nothing playing and no player open, is the player module hidden?" "hidden without a player"
ask "Play something. Icon, title and artist (cut with … if long), following changes of track and pause?" "player text"
ask "LEFT click on the player: does it pause, and on another click resume? And do the keyboard's play/pause keys still work?" "left click play-pause"

echo "Notifications"
if has notifications; then
    n=$(cat "/sys/fs/cgroup$(systemctl --user show alkshell -p ControlGroup --value)/cgroup.procs" | while read -r p; do tr '\0' ' ' <"/proc/$p/cmdline" 2>/dev/null; echo; done | grep -c 'swaync-client -swb')
    [ "$n" -eq 1 ] && ok "one swaync-client -swb in the unit" || bad "$n swaync-client -swb processes in the unit"
    ask "Send one (notify-send test hello). Does the count rise at once?" "count"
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
systemctl --user restart alkshell; wait_shell; sleepms 3000
now=$(pgrep -f 'swaync-client -swb' | sort | tr '\n' ' ')
info "swaync-client -swb before: $last after: $now (Waybar may own one, which keeps its PID)"
n=$(wc -w <<<"$now"); m=$(wc -w <<<"$last")
[ "$n" -le "$m" ] && ok "a restart leaves no extra swaync-client" || bad "a restart left an extra swaync-client"
J | grep -E '^\s*(WARN|ERROR)' | head -10 | sed 's/^/  /'
summary
