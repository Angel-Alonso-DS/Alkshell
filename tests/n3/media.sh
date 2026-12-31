# Stage C: audio (FR-BAR-10), mpris, notifications, network and bluetooth (FR-BAR-04, FR-BAR-09,
# FR-MENU-11, FR-SEC-03). Sourced by run.sh, after session.sh. PipeWire is private and real (wpctl
# too); NetworkManager, BlueZ and the player are dbusmock; swaync-client is a stub.

M=$WORK/media
mkdir -p "$M/pw" "$M/stubs"
chmod 700 "$M/pw"
export PIPEWIRE_RUNTIME_DIR=$M/pw XDG_RUNTIME_DIR=$M/pw
pipewire -c "$HERE/fixtures/pipewire.conf" >"$M/pipewire.log" 2>&1 &
PIDS+=("$!")
for _ in $(seq 1 50); do [ -S "$M/pw/pipewire-0" ] && break; sleep 0.1; done
pw-metadata 0 default.audio.sink '{ "name": "test-sink" }' Spa:String:JSON >/dev/null 2>&1
volume() { wpctl get-volume @DEFAULT_AUDIO_SINK@; }
wpctl set-volume @DEFAULT_AUDIO_SINK@ 40%

# One private bus, used as the system and as the session bus.
N3_HERE=$HERE
HERE=$N3_HERE/../m0
up media none
HERE=$N3_HERE
export DBUS_SESSION_BUS_ADDRESS=$ADDR
python3 -m dbusmock --system -t networkmanager >"$M/nm.log" 2>&1 &
PIDS+=("$!")
python3 -m dbusmock --system -t bluez5 >"$M/bluez.log" 2>&1 &
BLUEZ_PID=$!
PIDS+=("$BLUEZ_PID")
python3 -m dbusmock org.mpris.MediaPlayer2.test /org/mpris/MediaPlayer2 org.mpris.MediaPlayer2 >"$M/mpris.log" 2>&1 &
MPRIS_PID=$!
PIDS+=("$MPRIS_PID")
for name in org.freedesktop.NetworkManager org.bluez; do
    poll 10 busctl --address="$ADDR" status "$name" || bad "mock $name did not register"
done
poll 10 busctl --address="$ADDR" status org.mpris.MediaPlayer2.test || bad "mock player did not register"
python3 -m dbusmock org.mpris.MediaPlayer2.playerctld /org/mpris/MediaPlayer2 org.mpris.MediaPlayer2 >"$M/playerctld.log" 2>&1 &
PIDS+=("$!")
poll 10 busctl --address="$ADDR" status org.mpris.MediaPlayer2.playerctld || bad "mock playerctld did not register"
mock() { python3 "$HERE/mock.py" "$@"; }
# NetworkManager mock: an activated wired device (state 100).
nm() { busctl --address="$ADDR" call org.freedesktop.NetworkManager /org/freedesktop/NetworkManager org.freedesktop.DBus.Mock "$@" >/dev/null; }
# A wired and a Wi-Fi device, both connected, the latter to an access point at 60 % signal.
# Quickshell asks for GetAllDevices, which the template lacks.
DEV=/org/freedesktop/NetworkManager/Devices
nm AddMethod sssss org.freedesktop.NetworkManager GetAllDevices "" ao "ret = self.Get('org.freedesktop.NetworkManager', 'Devices')"
nm AddEthernetDevice ssu mock_eth eth0 100
nm AddWiFiDevice ssu mock_wifi wlan0 100
nm AddAccessPoint ssssuuuyu $DEV/mock_wifi ap1 home 00:11:22:33:44:55 2 2425 54000 60 256
nm AddWiFiConnection ssss $DEV/mock_wifi conn1 home wpa-psk
nm AddActiveConnection aoooss 1 $DEV/mock_wifi /org/freedesktop/NetworkManager/Settings/conn1 /org/freedesktop/NetworkManager/AccessPoint/ap1 ac1 2
# set <object> <interface> <property> <signature> <value>
nm_set() { busctl --address="$ADDR" call org.freedesktop.NetworkManager "$1" org.freedesktop.DBus.Mock UpdateProperties 'sa{sv}' "$2" 1 "$3" "$4" "$5" >/dev/null; }
# The player exists before the shell starts; stopped, so hidden.
mock player add Song Artist Stopped
MOCK_PLAYER=playerctld mock player add Song Proxy Stopped

# swaync-client: state in $M/swaync.state, calls in $M/swaync.log; up while $M/swaync.up exists.
cat >"$M/stubs/swaync-client" <<STUB
#!$(command -v bash)
echo "\$*" >>"$M/swaync.log"
[ -e "$M/swaync.up" ] || exit 1
line() { read -r count alt <"$M/swaync.state"; printf '{"text": "%s", "alt": "%s", "tooltip": "%s Notification(s)", "class": "%s"}\n' "\$count" "\$alt" "\$count" "\$alt"; }
case "\$*" in
"-D -sw") echo false ;;
-swb)
    echo \$\$ >"$M/swaync.pid"
    old=
    while :; do
        new=\$(cat "$M/swaync.state")
        [ "\$new" != "\$old" ] && line && old=\$new
        sleep 0.2
    done
    ;;
"-d -sw")
    read -r count alt <"$M/swaync.state"
    case \$alt in dnd-*) echo "\$count \${alt#dnd-}" ;; *) echo "\$count dnd-\$alt" ;; esac >"$M/swaync.state"
    ;;
esac
STUB
chmod +x "$M/stubs/swaync-client"
# ip: what `ip -j -4 addr show dev <if>` answers for the two mock devices (FR-BAR-11, network tooltip).
cat >"$M/stubs/ip" <<STUB
#!$(command -v bash)
case "\$*" in
"-j -4 addr show dev eth0") echo '[{"ifname":"eth0","addr_info":[{"family":"inet","local":"192.0.2.10","prefixlen":24}]}]' ;;
"-j -4 addr show dev wlan0") printf '[{"ifname":"wlan0","addr_info":[{"family":"inet","local":"%s","prefixlen":24}]}]\n' "\$(cat "$M/wlan0.addr" 2>/dev/null || echo 198.51.100.7)" ;;
*) echo '[]' ;;
esac
STUB
chmod +x "$M/stubs/ip"
touch "$M/swaync.up"
echo "0 none" >"$M/swaync.state"
called() { grep -cxF -e "$1" "$M/swaync.log" 2>/dev/null; }

STUB_BIN=$M/stubs
MEDIA_ENV=(PIPEWIRE_RUNTIME_DIR="$M/pw" DBUS_SYSTEM_BUS_ADDRESS="$ADDR" DBUS_SESSION_BUS_ADDRESS="$ADDR")
EXTRA_ENV=("${MEDIA_ENV[@]}")
printf '%s\n' '{ "version": 1, "modules": { "network": { "essid": true, "action": { "type": "exec", "argv": ["touch", "'"$M"'/network-ran"] } }, "bluetooth": { "action": { "type": "exec", "argv": ["true"] } } } }' >"$M/config.json"

echo "FR-BAR-02 / 05: default lists, order, tones and cuts"
start media "$M/config.json" - harness || exit 1
ready || bad "the bar did not come up"
check "default lists" '.config.monitors.default.modules | .center == ["cputemp","memory","cpu","fade-out","power","fade-in","time","date","network","bluetooth"] and .right == ["mpris","audio","backlight","battery","fade-out","notifications","powermenu"]' "$(status)"
block() { ipc harness block "$1" ""; }
wait_module audio '.shown' || bad "audio did not show"
wait_module notifications '.shown' || bad "notifications did not show"
wait_module network '.shown' || bad "network did not show"
wait_module bluetooth '.shown == false' || bad "bluetooth shows without an adapter"
check "network joins the date group, U+E0B4 closing it" ".open == \"$(printf '')\" and .close == \"$(printf '')\"" "$(block network)"
check "audio opens the right group with U+E0B6 and closes it (no battery: its fade-out goes)" ".open == \"$(printf '')\" and .close == \"$(printf '')\"" "$(block audio)"
for m in mpris notifications; do check "$m has no background" '.background == "#00000000" and .open == "" and .close == ""' "$(block $m)"; done

echo "FR-BAR-10: audio"
shows "volume and icon from the sink" audio ".text == \"$(glyph F0580) 40%\""
check "FR-BAR-11: the tooltip names the output (the sink's description)" '.tooltipText == "Output: Test sink"' "$(module audio)"
wpctl set-volume @DEFAULT_AUDIO_SINK@ 80%
shows "a change by another program shows (event, no poll)" audio ".text == \"$(glyph F057E) 80%\""
ipc harness wheel audio 120 "" >/dev/null
shows "one notch up: +5 %" audio '.text | endswith(" 85%")'
for _ in 1 2 3 4; do ipc harness wheel audio 120 "" >/dev/null; sleep 0.2; done
shows "never past 100 %" audio '.text | endswith(" 100%")'
ipc harness wheel audio -120 "" >/dev/null
shows "one notch down: -5 %" audio '.text | endswith(" 95%")'
ipc harness tap audio "" >/dev/null
shows "a click mutes: muted icon, volume kept" audio ".text == \"$(glyph F075F) 95%\""
expect "with wpctl" grep -q MUTED <(volume)
expect "the click is in the execution log" grep -qF 'run ["systemd-run","--user","--quiet","--collect","--wait","--expand-environment=no","--","env","--","wpctl","set-mute","@DEFAULT_AUDIO_SINK@","toggle"]' "$LOG"
ipc harness tap audio "" >/dev/null
shows "and again unmutes" audio ".text == \"$(glyph F057E) 95%\""
ipc harness pointer audio true "" >/dev/null
check "hover changes the text only" '.color == "#bfcdedeb"' "$(module audio)"
check "not the background" '.background == "#0a131d"' "$(block audio)"
ipc harness pointer audio false "" >/dev/null

echo "FR-BAR-04: mpris"
check "hidden without a playing player" '.shown == false' "$(module mpris)"
mock player set 'Song <b>x</b> $(touch '"$M"'/pwned)' 'Artist' Playing
shows "icon, title and artist, as plain text" mpris ".shown and (.text | startswith(\"$(glyph F03E4) Song <b>x</b> \$(touch\"))"
mock player set 'Song' 'Artist' Playing
shows "playing" mpris ".text == \"$(glyph F03E4) Song - Artist\""
mock player set 'Song' 'Artist' Paused
shows "paused: its own icon" mpris ".text == \"$(glyph F040A) Song - Artist\""
mock player set 'Song' 'Artist' Playing
shows "playing again" mpris ".text == \"$(glyph F03E4) Song - Artist\""
ipc harness tap mpris "" >/dev/null
shows "a left click pauses, through MPRIS" mpris ".text == \"$(glyph F040A) Song - Artist\""
ipc harness tap mpris "" >/dev/null
shows "and another one resumes" mpris ".text == \"$(glyph F03E4) Song - Artist\""
expect "without running any program" bash -c '! grep -qE "\[module:mpris\] exec action|\bplayerctl\b" "$0"' "$LOG"
ipc harness pointer mpris true "" >/dev/null
check "hover changes the text" '.color == "#bfcdedeb"' "$(module mpris)"
ipc harness pointer mpris false "" >/dev/null
# FR-BAR-09 exception: play/pause has no IPC of its own, since Hyprland already binds
# XF86AudioPlay and XF86AudioPause (playerctl) on both machines.
expect "no mpris IPC target (FR-BAR-09 exception: it has a key)" bash -c '! grep -q "target mpris" <<<"$0"' "$(XDG_RUNTIME_DIR=$RUNTIME "$QUICKSHELL" ipc --pid "$PID" show)"
check "12 px at each side of the player" '.left == 12 and .right == 12' "$(module mpris)"
mock player set "$(printf 'x%.0s' $(seq 1 80))" '' Playing
shows "cut at 60 characters with an ellipsis" mpris '(.text | length) <= 61 and (.text | endswith("…"))'
mock player set 'Song' 'Artist' Stopped
shows "a stopped player hides it" mpris '.shown == false'
expect "nothing from the title was executed (FR-SEC-03)" test ! -e "$M/pwned"

# playerctld mirrors whichever player it thinks is active: the shell does not take it as a player.
MOCK_PLAYER=playerctld mock player set Song Proxy Playing
sleep 1
check "playerctld alone, playing, does not show the module" '.shown == false' "$(module mpris)"
mock player set 'Song' 'Artist' Playing
shows "with a real player too, the real one is shown" mpris ".text == \"$(glyph F03E4) Song - Artist\""
ipc harness tap mpris "" >/dev/null
shows "a click pauses the real player" mpris ".text == \"$(glyph F040A) Song - Artist\""
expect "and not playerctld, which is still playing" bash -c 'busctl --address="$1" get-property org.mpris.MediaPlayer2.playerctld /org/mpris/MediaPlayer2 org.mpris.MediaPlayer2.Player PlaybackStatus | grep -q Playing' _ "$ADDR"
MOCK_PLAYER=playerctld mock player set Song Proxy Stopped
mock player set 'Song' 'Artist' Stopped
shows "hidden again with both stopped" mpris '.shown == false'

echo "FR-BAR-04 / 09: notifications"
shows "a bell, no count" notifications ".text == \"$(glyph F009A)\""
echo "3 notification" >"$M/swaync.state"
shows "the count" notifications ".text == \"$(glyph F009A) 3\""
expect "and the shell logs the event it received" bash -c 'clean() { sed "s/\x1b\[[0-9;]*m//g" "$0"; }; clean | grep -q "adapter:notifications.*event .*\"text\": \"3\""' "$LOG"
ipc harness secondary notifications "" >/dev/null
shows "a right click turns do-not-disturb on: struck bell" notifications ".text == \"$(glyph F009B) 3\""
expect "with swaync-client -d -sw" test "$(called '-d -sw')" -eq 1
check "toggleDnd over IPC" '. == {ok: true}' "$(ipc notifications toggleDnd)"
shows "and off again" notifications ".text == \"$(glyph F009A) 3\""
ipc harness tap notifications "" >/dev/null
poll 3 test "$(called '-t -sw')" -ge 1
expect "a click opens the panel (default action)" test "$(called '-t -sw')" -eq 1
check "toggle over IPC does the same" '. == {ok: true}' "$(ipc notifications toggle)"
poll 3 bash -c "[ \$(grep -cxF -e '-t -sw' '$M/swaync.log') -eq 2 ]" && ok "second -t -sw" || bad "toggle did not run -t -sw"
first=$(cat "$M/swaync.pid")
kill "$first"
shows "if the subscription ends the module hides" notifications '.shown == false'
poll 8 bash -c "[ \$(grep -cxF -e '-swb' '$M/swaync.log') -eq 2 ]" && ok "and it subscribes again" || bad "no second subscription"
shows "and shows again" notifications '.shown'

echo "FR-BAR-04 / 09: network"
shows "wired (and Wi-Fi) connected: the ethernet icon" network ".text == \"$(glyph F0200)\""
shows "FR-BAR-11 wired and Wi-Fi: the wired device, its IP" network '.tooltipText == "Ethernet\nIP: 192.0.2.10/24"'
check "4 px at the left of the network icon, 6 px at the right" '.left == 4 and .right == 6' "$(module network)"
check "12 px at each side of the bell" '.left == 12 and .right == 12' "$(module notifications)"
check "network.activate runs its action" '. == {ok: true}' "$(ipc network activate)"
poll 3 test -e "$M/network-ran" && ok "the action ran" || bad "the network action did not run"
ipc harness pointer network true "" >/dev/null
check "hover changes the text only" '.color == "#bfcdedeb"' "$(module network)"
ipc harness pointer network false "" >/dev/null

nm_set $DEV/mock_eth org.freedesktop.NetworkManager.Device State u 30
shows "Wi-Fi only, essid on: icon of a 60 % signal and the name (event, no poll)" network ".text == \"$(glyph F0925) home\""
shows "FR-BAR-11 Wi-Fi: network, IP and signal" network '.tooltipText == "Network: home\nIP: 198.51.100.7/24\nSignal: 60%"'
# The address is read again when the tooltip is asked for, not on a timer.
IP_RUNS=$(log_count '[exec] run ["ip"')
echo 198.51.100.99 >"$M/wlan0.addr"
sleep 3
check "the address changed under the shell: no state change, no poll, the old one still shown" '.tooltipText | contains("198.51.100.7/24")' "$(module network)"
expect "and no ip ran in those 3 s" test "$(log_count '[exec] run ["ip"')" = "$IP_RUNS"
ipc harness hover network "" >/dev/null
shows "FR-BAR-11 hovering the block reads the address again" network '.tooltipText == "Network: home\nIP: 198.51.100.99/24\nSignal: 60%"'
expect "one ip ran for that hover" test "$(log_count '[exec] run ["ip"')" = "$((IP_RUNS + 1))"
ipc harness leave network "" >/dev/null
nm_set $DEV/mock_wifi org.freedesktop.NetworkManager.Device State u 30
shows "nothing connected" network ".text == \"$(glyph F092F)\""
shows "FR-BAR-11 nothing connected: the state" network '.tooltipText == "Disconnected"'
nm_set /org/freedesktop/NetworkManager org.freedesktop.NetworkManager WirelessEnabled b false
shows "Wi-Fi switched off" network ".text == \"$(glyph F092E)\""
shows "FR-BAR-11 Wi-Fi switched off: the state" network '.tooltipText == "Wi-Fi disabled"'

echo "FR-BAR-04 / FR-MENU-11: bluetooth"
check "without an adapter: hidden, and no tooltip" '.shown == false and .tooltipText == ""' "$(module bluetooth)"
check "and not a problem" '[.errors[] | select(.module == "bluetooth")] == []' "$(errors_raw)"
expect "one info line" grep -q 'INFO.*\[module:bluetooth\] not loaded: this machine has no bluetooth' <(clean)
echo "FR-BAR-11 / FR-MENU-08: the tooltip and the popout follow their block when the centre zone changes width (+-1.5 px)"
tip_error() { # centre of the tooltip box against the centre of the button of block $1 -> JSON
    local st; st=$(ipc harness state "$1" "")
    grab "$M/tip.ppm"
    python3 -I "$HERE/tooltip_shot.py" "$M/tip.ppm" "$(jq -r .barHeight <<<"$st")" "$(jq -r '.barX + .button.x + .button.width / 2' <<<"$st")" "$(jq -r .width <<<"$st")" "$(jq -r .height <<<"$st")" 6E8A86 0A131D
}
pop_error() { # centre of the popout box against the centre of the button of block $1 -> number of px
    local st; st=$(ipc harness state "$1" "")
    grab "$M/pop.ppm"
    python3 -I "$HERE/../m0/shot.py" bbox "$M/pop.ppm" 42 | jq -r --argjson c "$(jq '.barX + .button.x + .button.width / 2' <<<"$st")" '((.x0 + .x1) / 2 - $c) | fabs'
}
X0=$(ipc harness state time "" | jq -r '.button.x')
ipc harness hover time "" >/dev/null
poll 5 bash -c "XDG_RUNTIME_DIR=$RUNTIME $QUICKSHELL ipc --pid $PID call harness state time '' | jq -e .shown >/dev/null"
sleep 0.3
check "tooltip: centred under the time block" '.centre_error <= 1.5' "$(tip_error time)"
HID=$(log_count '[tooltip] hidden')
mock bt add
wait_module bluetooth '.shown' || bad "bluetooth did not show"
sleep 0.5
check "the centre zone grew: the time block moved" ".button.x < $X0 - 5" "$(ipc harness state time "")"
check "tooltip: still shown, and centred under the block where it is now" '.centre_error <= 1.5' "$(tip_error time)"
expect "tooltip: it was not hidden and shown again" test "$(log_count '[tooltip] hidden')" -eq "$HID"
ipc harness leave time "" >/dev/null
sleep 0.3
ipc harness tap date "" >/dev/null
poll 5 bash -c "XDG_RUNTIME_DIR=$RUNTIME $QUICKSHELL ipc --pid $PID call popout status 2>/dev/null | head -c1 >/dev/null; [ \$(grep -c 'open id=date' <(sed 's/\x1b\[[0-9;]*m//g' '$LOG')) -ge 1 ]"
sleep 0.5
check "popout: centred under the date block" '. <= 1.5' "$(pop_error date)"
OPENS=$(log_count '[popout] open id=date')
X1=$(ipc harness state date "" | jq -r '.button.x')
mock bt remove
wait_module bluetooth '.shown == false' || bad "bluetooth did not hide"
sleep 0.5
check "the centre zone shrank: the date block moved" ".button.x > $X1 + 5" "$(ipc harness state date "")"
check "popout: centred under the block where it is now" '. <= 1.5' "$(pop_error date)"
expect "popout: still the same one (not closed, not opened again)" bash -c "[ $OPENS -eq 1 ] && ! grep -q 'close id=date' <(sed 's/\x1b\[[0-9;]*m//g' '$LOG')"
ipc popout close >/dev/null
mock bt add
mock bt power false
shows "adapter off" bluetooth ".shown and .text == \"$(glyph F00B2)\""
check "FR-BAR-11 adapter off: the state" '.tooltipText == "Bluetooth off"' "$(module bluetooth)"
mock bt power true
shows "on, nothing connected" bluetooth ".text == \"$(glyph F00B0)\""
check "FR-BAR-11 on, none connected: the state" '.tooltipText == "No device connected"' "$(module bluetooth)"
mock bt connect
shows "a device connected" bluetooth ".text == \"$(glyph F00B1)\""
shows "FR-BAR-11 connected: the device's name" bluetooth '.tooltipText == "Device: Headset"'
check "5 px at each side of bluetooth" '.left == 5 and .right == 5' "$(module bluetooth)"
check "bluetooth.activate" '. == {ok: true}' "$(ipc bluetooth activate)"
check "no [poll] line comes from these modules (FR-BAR-08)" '. == 0' "$(clean | grep -cE '\[poll\] (audio|mpris|notifications|network|bluetooth)')"
check "no warnings or errors but the ended subscription and the grab" '[.errors[] | select(.module != "adapter:notifications" and .module != "power" and .code != "capability-missing")] == []' "$(errors)"
# As the unit's ExecStop does (SIGTERM runs no QML; systemd then kills the rest of the cgroup).
XDG_RUNTIME_DIR=$RUNTIME "$QUICKSHELL" kill --pid "$PID" >/dev/null 2>&1
wait "$PID" 2>/dev/null
sleep 0.5
last=$(cat "$M/swaync.pid")
expect "the second subscription is another process" test "$last" != "$first"
expect "no swaync-client left running after the shell stops" bash -c "! kill -0 $last"

echo "FR-BAR-04: essid is off by default"
nm_set /org/freedesktop/NetworkManager org.freedesktop.NetworkManager WirelessEnabled b true
nm_set $DEV/mock_wifi org.freedesktop.NetworkManager.Device State u 100
start noessid - - harness || exit 1
ready || bad "the bar did not come up"
shows "Wi-Fi: the icon alone" network ".text == \"$(glyph F0925)\""
stop

echo "FR-BAR-01 / 05: the zones never overlap (1920 and 1280 px)"
# Nothing drawn over anything: zones and the drawn part of the blocks, left to right.
APART='([.zones | range(1; length) as $i | .[$i].x >= .[$i-1].x + .[$i-1].width - 0.5] | all)
    and ([.blocks | map(select(.visible > 0)) | sort_by(.from) | range(1; length) as $i | .[$i].from >= .[$i-1].to - 0.5] | all)
    and ([.blocks[] | .from >= 0] | all) and ([.width as $w | .blocks[] | .to <= $w + 0.5] | all)'
CLOCK='[.blocks[] | select(.id == "time" or .id == "date")] | length == 2 and all(.whole and (.elided | not))'
printf '%s\n' '{ "version": 1 }' >"$M/long.json"
EXTRA_ENV=("${MEDIA_ENV[@]}")
LONG=$(printf 'Imagine Dragons x J.I.D - Enemy %.0s' $(seq 1 7) | cut -c1-200)
mock player set "$LONG" "" Playing
window "$(printf 'A very long window title %.0s' $(seq 1 8))"
start long "$M/long.json" - harness || exit 1
ready || bad "the bar did not come up"
wait_module mpris '.shown' || bad "mpris did not show"
for width in 1280 1920; do
    sway output HEADLESS-1 mode ${width}x720 >/dev/null
    poll 5 bash -c "[ \$(XDG_RUNTIME_DIR=$RUNTIME '$QUICKSHELL' ipc --pid $PID call harness layout '' | jq .width) -eq $((width - 8)) ]" || bad "the bar did not take the ${width} px output"
    sleep 0.5
    L=$(ipc harness layout "")
    check "$width px: no zone or block over another" "$APART" "$L"
    check "$width px: time and date are whole" "$CLOCK" "$L"
    # What mechabar.sh checks in the real session, from shell status.
    check "$width px: shell status reports three zones apart, the centre whole" \
        '.bars[0] | .zones.left.x + .zones.left.width <= .zones.center.x and .zones.center.x + .zones.center.width <= .zones.right.x and (.zones.center.cut | not)' "$(status)"
    [ "$width" = 1280 ] && check "1280 px: the window title is elided" '.blocks[] | select(.id == "window") | .elided' "$L"
    check "$width px: the centre stays centred" '(.zones[1].x + .zones[1].width / 2 - .width / 2) | fabs <= 4' "$L"
    echo "       $(jq -c '[.blocks[] | select(.id == "window" or .id == "mpris") | {id, width: (.width | round), visible: (.visible | round), elided}]' <<<"$L")"
    grab "$W/long-$width.ppm" && [ -n "${KEEP_SHOTS:-}" ] && cp "$W/long-$width.ppm" "$KEEP_SHOTS/"
done
check "1920 px: the window title fits whole (its 50 characters are a maximum, not a width)" '.blocks[] | select(.id == "window") | .elided | not' "$L"
check "1920 px: the media title is elided too" '.blocks[] | select(.id == "mpris") | .elided' "$L"
# Too narrow for the fixed blocks: the sides are cut at their inner end, never drawn over.
sway output HEADLESS-1 mode 800x720 >/dev/null
sleep 1
L=$(ipc harness layout "")
check "800 px: still nothing over anything" "$APART" "$L"
[ -n "${KEEP_SHOTS:-}" ] && grab "$KEEP_SHOTS/long-800.ppm"
check "800 px: time and date are whole" "$CLOCK" "$L"
check "800 px: the outermost blocks stay" '[.blocks[] | select(.id == "menu" or .id == "powermenu")] | length == 2 and all(.whole)' "$L"
check "800 px: every block drawn is whole (hidden, not cut)" '.blocks | all(.whole)' "$L"
sway output HEADLESS-1 mode 1280x720 >/dev/null
stop

# The desktop's main monitor is rotated: 900 px. Its default lists, without backlight and battery,
# with the power profiles and the sensors that the rest of the media tests do without.
python3 -m dbusmock --system -t upower_power_profiles_daemon >"$M/ppd.log" 2>&1 &
PPD_PID=$!
PIDS+=("$PPD_PID")
poll 10 busctl --address="$ADDR" status org.freedesktop.UPower.PowerProfiles || bad "mock ppd did not register"
printf '%s\n' '{ "version": 1, "monitors": { "default": { "modules": { "right": ["mpris", "audio", "fade-out", "notifications", "powermenu"] } } } }' >"$M/desktop.json"
EXTRA_ENV=("${MEDIA_ENV[@]}" T_PROC="$F/proc" T_SYS="$F/sys")
sway output HEADLESS-1 mode 900x720 >/dev/null
start narrow "$M/desktop.json" - harness || exit 1
ready || bad "the bar did not come up"
wait_module network '.shown' || bad "network did not show"
wait_module bluetooth '.shown' || bad "bluetooth did not show"
wait_module memory '.shown' || bad "memory did not show"
shows "FR-BAR-11 power: the active policy, as power get reports it" power ".tooltipText == \"Power profile: $(ipc power get | jq -r .policy)\""
shows "FR-BAR-11 memory (fixture): used and total" memory '.tooltipText == "Memory: 6/15 GiB"'
sleep 1
L=$(ipc harness layout "")
grab "$W/narrow.ppm" && [ -n "${KEEP_SHOTS:-}" ] && cp "$W/narrow.ppm" "$KEEP_SHOTS/long-900.ppm"
echo "       $(jq -c '[.blocks[].id]' <<<"$L")"
check "900 px: no zone or block over another" "$APART" "$L"
check "900 px: time and date are whole" "$CLOCK" "$L"
check "900 px: every block drawn is whole" '.blocks | all(.whole)' "$L"
check "900 px: the centre is complete" '[.blocks[].id] | contains(["cputemp","memory","power","time","date","network","bluetooth"])' "$L"
check "900 px: menu and powermenu stay" '[.blocks[].id] | contains(["menu","powermenu"])' "$L"
check "900 px: mpris, the first to go, is hidden" '[.blocks[].id] | index("mpris") == null' "$L"
check "900 px: shell status names the hidden blocks" '.bars[0].zones.right.hidden | index("mpris") != null' "$(status)"
expect "a debug line lists what is hidden" grep -qE 'DEBUG.*\[bar\] HEADLESS-1 right zone, hidden for lack of room: mpris' <(clean)
check "the dividers follow: powermenu flat, nothing opens a group of hidden blocks" '.open == "" and .close == "" ' "$(ipc harness block powermenu "")"
sway output HEADLESS-1 mode 1920x720 >/dev/null
poll 5 grep -q 'right zone, hidden for lack of room: none' <(clean)
wait_module mpris '.shown' && ok "1920 px again: the hidden blocks come back" || bad "mpris did not come back"
expect "no binding loop while blocks are limited, hidden and shown again" bash -c '! grep -q "Binding loop" "$0"' "$LOG"
check "with their dividers" ".open == \"$(printf '\uE0B6')\" and .close == \"$(printf '\u2593\u2592')\"" "$(ipc harness block audio "")"
sway output HEADLESS-1 mode 1280x720 >/dev/null
close_window
expect "no binding loop with long titles at 1280, 1920 and 800 px" bash -c '! grep -q "Binding loop" "$0"' "$LOG"
stop
kill "$PPD_PID" 2>/dev/null
EXTRA_ENV=("${MEDIA_ENV[@]}")
mock player set Song Artist Stopped

echo "FR-BAR-01: widening the screen or reopening the bar hides nothing, not even for an instant"
EXTRA_ENV=("${MEDIA_ENV[@]}")
sway output HEADLESS-1 mode 1920x720 >/dev/null
start steady - - harness || exit 1
ready || bad "the bar did not come up"
wait_module notifications '.shown' || bad "notifications did not show"
wait_module network '.shown' || bad "network did not show"
sleep 1
hides() { clean | grep 'hidden for lack of room' | grep -vc ': none$'; }
BEFORE=$(hides)
sway output HEADLESS-1 mode 2560x720 >/dev/null
sleep 1
expect "a wider output: no block is hidden on the way" test "$(hides)" -eq "$BEFORE"
ipc bar close "" >/dev/null
sleep 0.5
ipc bar open "" >/dev/null
sleep 1
expect "closing and opening the bar: none either" test "$(hides)" -eq "$BEFORE"
check "shell status lists what each zone hides" '.bars[0].zones | .left.hidden == [] and .center.hidden == [] and .right.hidden == []' "$(status)"
sway output HEADLESS-1 mode 1280x720 >/dev/null
stop

echo "FR-BAR-06: auto — a real pointer anywhere on the bar keeps it shown"
EXTRA_ENV=("${MEDIA_ENV[@]}")
sway output HEADLESS-1 mode 1920x720 >/dev/null
printf '%s\n' '{ "version": 1, "monitors": { "default": { "visibility": "auto", "hideDelay": 300 } } }' >"$M/auto.json"
start pointer "$M/auto.json" - harness || exit 1
ready || true
mkfifo "$M/ptr"
python3 "$ROOT/tests/pointer.py" "$WAYLAND_SOCK" 1920 720 <"$M/ptr" >"$M/ptr.log" 2>&1 &
PTR_PID=$!
PIDS+=("$PTR_PID")
exec 7>"$M/ptr"
moves=0
move() {
    echo "$1 $2" >&7
    moves=$((moves + 1))
    for _ in $(seq 1 100); do [ "$(grep -c '^ok' "$M/ptr.log")" -ge "$moves" ] && break; sleep 0.02; done
    sleep 0.05
}
seen() { ipc harness seen ""; }
move 960 400
sleep 0.6
check "starts hidden" '.shown == false' "$(seen)"
move 960 0
poll 3 bash -c "XDG_RUNTIME_DIR=$RUNTIME '$QUICKSHELL' ipc --pid $PID call harness seen '' | jq -e .shown >/dev/null"
check "the top edge shows it" '.shown' "$(seen)"
LOST=()
for x in $(seq 6 8 1914); do
    move "$x" 20
    seen | jq -e '.bar and .shown' >/dev/null || { LOST+=("$x"); move "$x" 0; sleep 0.2; }
done
if [ ${#LOST[@]} -eq 0 ]; then ok "every 8 px across the bar: the pointer is seen and the bar stays"
else bad "the pointer is lost at ${#LOST[@]} points of the bar" "x = ${LOST[*]:0:20}"; fi
# Longer than hideDelay on each block and on the free space between zones.
move 960 0
L=$(ipc harness layout "")
FREE=$(jq -r '.zones | [range(1; length) as $i | ((.[$i-1].x + .[$i-1].width + .[$i].x) / 2 | floor)] | .[]' <<<"$L")
LOST=()
for x in $(jq -r '.blocks[] | (.x + .width / 2 | floor)' <<<"$L") $FREE; do
    move $((x + 4)) 20
    sleep 0.45
    seen | jq -e '.shown' >/dev/null || { LOST+=("$x"); move 960 0; }
done
if [ ${#LOST[@]} -eq 0 ]; then ok "resting on every block and between zones: it does not hide"
else bad "it hid with the pointer resting on the bar" "x = ${LOST[*]}"; fi
DATE=$(ipc harness layout "" | jq -r '.blocks[] | select(.id == "date") | (.x + .width / 2 | floor) + 4')
move "$DATE" 20
check "and the block under it still gets its hover" '.highlighted' "$(ipc harness block date "")"
# The boxes of shell status are where the blocks are (the scripts find them there, not by colour).
BOXES=$(status | jq -c '.bars[0].blocks')
LAY=$(ipc harness layout "")
check "shell status: a box per shown block, inside the harness's block (which includes the dividers; screen x = bar x + side margin)" \
    ". as \$b | ($LAY) as \$lay | (\$lay.blocks | map(.id)) == (\$b | map(.id)) and ([range(0; (\$b | length)) as \$i | (\$b[\$i].x - 4 >= \$lay.blocks[\$i].x - 0.5) and (\$b[\$i].x - 4 + \$b[\$i].width <= \$lay.blocks[\$i].x + \$lay.blocks[\$i].width + 0.5)] | all)" "$BOXES"
TIME_X=$(jq -r '.[] | select(.id == "time") | (.x + .width / 2) | round' <<<"$BOXES")
TIME_Y=$(jq -r '.[] | select(.id == "time") | (.y + .height / 2) | round' <<<"$BOXES")
move 960 0
sleep 0.4
move "$TIME_X" "$TIME_Y"
poll 4 bash -c "sed 's/\x1b\[[0-9;]*m//g' '$LOG' | grep -q '\[tooltip\] shown'" && ok "the pointer at the centre of the reported time box gets its tooltip" || bad "no tooltip with the pointer at the time box ($TIME_X,$TIME_Y)"
# The wheel as the compositor delivers it (the harness's `wheel` skips that path). A wheel notch is an
# angle of 120; Qt turns 1 px of a finger scroll into 12, so `scroll 1.25` is an event of delta 15.
AUDIO_X=$(jq -r '.[] | select(.id == "audio") | (.x + .width / 2) | round' <<<"$BOXES")
AUDIO_Y=$(jq -r '.[] | select(.id == "audio") | (.y + .height / 2) | round' <<<"$BOXES")
wpctl set-volume @DEFAULT_AUDIO_SINK@ 80%
sleep 0.5
move "$AUDIO_X" "$AUDIO_Y"
move_raw() {
    echo "$1" >&7
    moves=$((moves + 1))
    for _ in $(seq 1 100); do [ "$(grep -c '^ok' "$M/ptr.log")" -ge "$moves" ] && break; sleep 0.02; done
    sleep 0.05
}
# `wheel n`: notches (n > 0 down); `fine n sign`: n events of delta 15 (sign < 0 up, > 0 down).
wheel() { move_raw "wheel $1"; sleep 0.25; }
fine() { local _; for _ in $(seq 1 "$1"); do move_raw "scroll $(python3 -I -c "print(1.25 * $2)")"; done; sleep 0.3; }
runs() { sed 's/\x1b\[[0-9;]*m//g' "$LOG" | grep -cE "run .*wpctl.*set-volume.*5%$1"; }
vol() { wpctl get-volume @DEFAULT_AUDIO_SINK@ | awk '{ print $2 }'; }
U0=$(runs '\+')
wheel -1
expect "one event of 120 up: one step (+5 %)" test "$(vol)" = 0.85 -a "$(($(runs '\+') - U0))" -eq 1
U0=$(runs '\+')
fine 7 -1
expect "7 events of 15 up: no step yet" test "$(vol)" = 0.85 -a "$(($(runs '\+') - U0))" -eq 0
fine 1 -1
expect "the 8th completes 120: exactly one step" test "$(vol)" = 0.90 -a "$(($(runs '\+') - U0))" -eq 1
fine 40 -1
expect "up with small deltas reaches the cap and stops there" test "$(vol)" = 1.00
D0=$(runs '-')
fine 16 1
expect "and 16 events of 15 down (two steps) leave 0.90" test "$(vol)" = 0.90 -a "$(($(runs '-') - D0))" -eq 2
# The direction is that of the sum, with the rest kept: +150 -60 = 90 is one step up (when 120 was reached).
U0=$(runs '\+'); D0=$(runs '-')
wpctl set-volume @DEFAULT_AUDIO_SINK@ 50%
sleep 0.4
fine 10 -1
fine 4 1
expect "10 events up and 4 down: one step up and none down (the rest, 90, stays)" test "$(vol)" = 0.55 -a "$(($(runs '\+') - U0))" -eq 1 -a "$(($(runs '-') - D0))" -eq 0
fine 2 -1
fine 8 1
expect "then +30 +... -120: the sum crosses -120 once: one step down" test "$(vol)" = 0.50 -a "$(($(runs '-') - D0))" -eq 1
wheel 1
wheel 1
expect "two notches down (real wheel) leave 0.40" test "$(vol)" = 0.40
expect "the shell logs the deltas it received: up positive, down negative" bash -c "sed 's/\\x1b\\[[0-9;]*m//g' '$LOG' | grep -q '\\[wheel\\] delta 120' && sed 's/\\x1b\\[[0-9;]*m//g' '$LOG' | grep -q '\\[wheel\\] delta -120'"
move 960 400
sleep 0.8
check "away from the bar: hidden again" '.shown == false' "$(seen)"
exec 7>&-
kill "$PTR_PID" 2>/dev/null
stop
sway output HEADLESS-1 mode 1280x720 >/dev/null

echo "The shell leaves nothing running: swaync-client -swb ends with it"
gone() { poll 5 bash -c "! kill -0 $1 2>/dev/null"; }
EXTRA_ENV=("${MEDIA_ENV[@]}")
start leave - - harness || exit 1
ready || true
wait_module notifications '.shown' || bad "notifications did not show"
SUB=$(cat "$M/swaync.pid")
expect "the subscription is running" kill -0 "$SUB"
XDG_RUNTIME_DIR=$RUNTIME "$QUICKSHELL" kill --pid "$PID" >/dev/null 2>&1
poll 10 bash -c "! kill -0 $PID 2>/dev/null"
gone "$SUB" && ok "an orderly exit (quickshell kill) ends it" || bad "the subscription outlived an orderly exit"
wait "$PID" 2>/dev/null
start leave2 - - harness || exit 1
ready || true
wait_module notifications '.shown' || bad "notifications did not show"
SUB=$(cat "$M/swaync.pid")
stop
gone "$SUB" && ok "stopping the instance by signal (the tests' stop) ends it too" || bad "the subscription outlived the instance"
sleep 1

echo "FR-MENU-01 / FR-SEC-02 / FR-CORE-09: exec actions run through systemd-run"
# A program only the "user manager" has (T_MANAGER_BIN, which the unit's PATH does not include).
mkdir -p "$M/manager"
printf '#!/bin/sh\nprintf "%%s\\n" "$@" >"%s"\n' "$M/manager-ran" >"$M/manager/only-in-session"
printf '#!/bin/sh\nexit 7\n' >"$M/manager/fails-with-7"
chmod +x "$M/manager/only-in-session" "$M/manager/fails-with-7"
printf '%s\n' '{ "version": 1, "modules": { "network": { "action": { "type": "exec", "argv": ["only-in-session", "$HOME and ${PATH}", "a;b"] } }, "bluetooth": { "action": { "type": "exec", "argv": ["X=1", "true"] } }, "menu": { "action": { "type": "exec", "argv": ["fails-with-7"] } } } }' >"$M/actions.json"
EXTRA_ENV=("${MEDIA_ENV[@]}" T_MANAGER_BIN="$M/manager")
start actions "$M/actions.json" - harness || exit 1
ready || bad "the bar did not come up"
check "network.activate" '. == {ok: true}' "$(ipc network activate)"
poll 3 test -s "$M/manager-ran" && ok "a program only in the manager's PATH runs" || bad "the program did not run"
expect "with its arguments as written: no expansion, no shell" test "$(cat "$M/manager-ran" 2>/dev/null)" = "$(printf '%s\n' '$HOME and ${PATH}' 'a;b')"
check "argv[0] with \"=\" is rejected by the schema" '[.errors[] | select(.path == "modules.bluetooth.action" and (.message | contains("must not contain")))] | length == 1' "$(errors_raw)"
check "so bluetooth has no action" '.ok == false' "$(ipc bluetooth activate)"
check "menu.activate" '. == {ok: true}' "$(ipc menu activate)"
poll 3 grep -q 'ERROR.*\[module:menu\].*"fails-with-7"\] exited with code 7' <(clean)
expect "a non-zero exit code is recorded for the module" grep -q 'ERROR.*\[module:menu\].*"fails-with-7"\] exited with code 7' <(clean)
check "and listed by shell errors" '[.log[] | select(.module == "module:menu" and .level == "error" and (.message | contains("code 7")))] | length == 1' "$(errors_raw)"
stop

echo "FR-MENU-11: no Bluetooth hardware (nobody owns org.bluez on the bus): no warning of any kind"
kill "$BLUEZ_PID" 2>/dev/null
wait "$BLUEZ_PID" 2>/dev/null
poll 10 bash -c "! busctl --address='$ADDR' status org.bluez >/dev/null 2>&1" || bad "the bluez mock did not leave the bus"
EXTRA_ENV=("${MEDIA_ENV[@]}")
start nobt - - harness || exit 1
ready || bad "the bar did not come up"
for _ in $(seq 1 80); do clean | grep -q '\[module:bluetooth\] not loaded' && break; sleep 0.1; done
sleep 1
check "bluetooth is hidden" '.shown == false' "$(module bluetooth)"
expect "one info line: no bluetooth" grep -q 'INFO.*\[module:bluetooth\] not loaded: this machine has no bluetooth' <(clean)
expect "no warning about org.bluez (Quickshell logs one when it cannot create its object manager)" bash -c "! grep -q 'WARN.*org.bluez' <(sed 's/\x1b\[[0-9;]*m//g' '$LOG')"
check "and no problem for the shell" '[.errors[] | select(.module == "bluetooth")] == []' "$(errors_raw)"
stop

echo "FR-MENU-11 / FR-BAR-09: without SwayNC, PipeWire or an action"
rm -f "$M/swaync.up" "$M/swaync.log"
EXTRA_ENV=(PIPEWIRE_RUNTIME_DIR="$M/nowhere" DBUS_SYSTEM_BUS_ADDRESS="unix:path=$M/no-bus")
start nosway - - harness || exit 1
ready || bad "the bar did not come up"
for _ in $(seq 1 150); do clean | grep -q '\[module:notifications\] not loaded' && break; sleep 0.1; done
# NetworkManager is given up on after 3 s.
for _ in $(seq 1 80); do clean | grep -q '\[module:network\] not loaded' && break; sleep 0.1; done
check "without SwayNC, PipeWire or NetworkManager the shell itself warns (FR-MENU-11)" '[.errors[] | select(.code == "capability-missing" and .level == "warn") | .module] | contains(["audio","network","notifications"])' "$(errors_raw)"
expect "SwayNC was asked a few times" test "$(called '-D -sw')" -eq 5
check "and never subscribed to" '. == 0' "$(called '-swb' || true)"
check "notifications.toggle answers ok false" '.ok == false' "$(ipc notifications toggle)"
check "so does toggleDnd" '.ok == false' "$(ipc notifications toggleDnd)"
# menu opens the launcher without one (FR-BAR-04): session.sh and tests/l0.
for target in network bluetooth; do
    check "$target.activate without an action: ok false" '.ok == false and (.error | test("not configured"))' "$(ipc $target activate)"
done
stop
EXTRA_ENV=()
STUB_BIN=
unset DBUS_SYSTEM_BUS_ADDRESS DBUS_SESSION_BUS_ADDRESS
