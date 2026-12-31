#!/usr/bin/env bash
# M0 stage 4: popout tests on the RUNNING shell (the alkshell unit) in a Hyprland session.
#
#   popouts.sh [preflight|grab|keys|close|restore|geometry|power|other|cross|all]     (default: all)
#   MON=<connector> selects the monitor of every part but geometry (default: the first one listed).
#
# preflight  the unit runs this checkout's shell/ (ExecStart + journal start line). Nothing counts without it.
# grab       30 openings of each popout: `shell status` reports popout.grab.active == true in 30/30.
# keys       FR-MENU-02 (grab holds only the popup: log + code) and FR-MENU-03 (no prior click: Down/Return in
#            `power` changes the policy; Right/Enter/Escape in the calendar act on it).
# close      FR-MENU-04: Escape, close button, click outside (empty desktop, another window, the bar), second
#            click on the module (toggle), third click opens; a click inside does not close.
# restore    FR-MENU-05 (restore after a click on the empty desktop; not after a click on another window; the
#            saved window gone: nothing restored, no error; real delay vs 150 ms = S3) and FR-MENU-07 (cursor).
# geometry   FR-MENU-08: popup box per monitor, by button and by IPC, both popouts; screenshots in $OUT.
# power      FR-MENU-13 / FR-POL-04: choose by real click; an external change (powerprofilesctl set) moves the mark.
# other      FR-MENU-17, click case: with A open, a click on module B. Documents what happens; never fails.
# cross      two monitors: FR-MENU-17 by IPC across monitors; FR-MENU-02 (g) keys do not reach a window on the other
#            monitor; FR-MENU-05 with the saved window on the other monitor (Escape and click on the empty desktop).
#
# Sentinels are kitty windows of class alkshell-sentinel-*; only those are closed. Nothing of Hyprland's
# configuration changes. The power policy, the cursor and the active window are restored on exit.
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=lib.sh
. "$HERE/lib.sh"
WHAT=${1:-all}
MON=${MON:-$(monitors | head -1 | cut -d' ' -f1)}
BAR=42   # monitors.default.height

# Opens popout $1 on monitor $2 by IPC and measures its box (logical px, global): sets BX0 BX1 BY0 BY1; LX0 LX1 LY0 LY1 are the same box in the monitor's own pixels (for the screenshots).
measure() {
    local id=$1 mon=$2 x0 y0 sc f
    read -r _ x0 y0 _ _ sc _ <<<"$(monitors | awk -v n="$mon" '$1 == n')"
    hyprctl dispatch "hl.dsp.cursor.move({ x = $((x0 + 2)), y = $((y0 + 400)) })" >/dev/null
    ipc popout close >/dev/null; sleepms 300
    shot "$mon" "$OUT/m-closed.ppm"
    mark; popout_open "$id" "$mon" >/dev/null; wait_open || return 1
    shot "$mon" "$OUT/m-open.ppm"
    local box; box=$(diffbox "$OUT/m-closed.ppm" "$OUT/m-open.ppm" "$(python3 -I -c "print(int($BAR*$sc)+2)")")
    [ "$box" = none ] && return 1
    read -r bx0 bx1 by0 by1 <<<"$box"
    LX0=$bx0; LX1=$bx1; LY0=$by0; LY1=$by1
    BX0=$(python3 -I -c "print(round($x0 + $bx0/$sc))"); BX1=$(python3 -I -c "print(round($x0 + $bx1/$sc))")
    BY0=$(python3 -I -c "print(round($y0 + $by0/$sc))"); BY1=$(python3 -I -c "print(round($y0 + $by1/$sc))")
    CX=$(( (BX0 + BX1) / 2 )); BARY=$((y0 + BAR / 2)); MX=$(module_x "$id" "$mon") || MX=""
}

part_preflight() { echo "preflight"; preflight || { echo "STOP: the unit does not run the new code"; summary; exit 1; }; [ -z "$WS0" ] && enter_empty_ws; }

part_grab() {
    echo "Focus grab: 30 openings of each popout, grab active=true in 30/30 (monitor $MON)"
    local id n act req t
    for id in power date; do
        act=0; req=0
        mark
        for n in $(seq 1 30); do
            ipc popout close >/dev/null; sleepms 150
            ipc popout open "$id" "$MON" >/dev/null
            for t in $(seq 1 20); do   # up to 1 s
                [ "$(ipc shell status | jq -r '.popout.grab.active')" = true ] && break
                sleepms 50
            done
            [ "$(ipc shell status | jq -r '.popout.grab.requested')" = true ] && req=$((req + 1))
            [ "$(ipc shell status | jq -r '.popout.grab.active')" = true ] && act=$((act + 1))
        done
        ipc popout close >/dev/null
        [ "$act" -eq 30 ] && ok "$id: grab active in $act/30 openings (requested in $req/30)" || bad "$id: grab active in only $act/30 openings (requested in $req/30)"
        [ -z "$(logs | grep 'the focus grab is not active')" ] && ok "$id: no 'grab not active' warning in the log" || bad "$id: $(logs | grep -c 'the focus grab is not active') 'grab not active' warnings in the log"
    done
}

part_keys() {
    echo "FR-MENU-02 / FR-MENU-03: grab and keyboard, no prior click (monitor $MON)"
    grep -n "windows:" "$HERE/../../../shell/popouts/PopoutWindow.qml" | sed 's/^/       code: /'
    grep -q "windows: \[root\]" "$HERE/../../../shell/popouts/PopoutWindow.qml" && ok "code: the grab's windows are the popup only ([root] in PopoutWindow.qml)" || bad "code: the grab's windows are not just the popup"
    sentinels_ab "$MON" || { bad "sentinel A did not start"; return; }
    focus_sentinel A; save_policy
    mark; popout_open power "$MON" >/dev/null; wait_open
    [ "$(ipc shell status | jq -c '.popout.grab')" = '{"requested":true,"active":true}' ] && ok "shell status: popout.grab is requested and active" || bad "shell status: popout.grab is $(ipc shell status | jq -c '.popout.grab')"
    log_has "the focus grab is not active" && bad "log: warning that the grab is not active" || ok "log: no 'grab not active' warning"
    local before after; before=$(power_get)
    key Down; key Return; sleepms 800; after=$(power_get)
    if [ "$after" = "$before" ]; then key Up; key Return; sleepms 800; after=$(power_get); fi
    [ "$after" != "$before" ] && ok "power: arrows + Enter without a click changed the policy ($before -> $after)" || bad "power: the keys did not change the policy ($before)"
    log_has "close id=power" && info "log: the power popout closed on a key (it should stay open)" || ok "power popout stays open after choosing"
    key Escape; sleepms 300
    log_has "close id=power .* reason=escape" && ok "power: Escape closes (reason=escape)" || bad "power: Escape did not close" "$(logs | grep popout | tail -3)"
    wait_closed; sleepms 400
    [ "$(active_class)" = alkshell-sentinel-A ] && ok "keyboard focus is back on the sentinel, not stuck on the bar" || info "active window after closing: $(active_class)"
    # calendar
    measure date "$MON" || { bad "calendar: could not measure"; return; }
    local sc; sc=$(mon_field "$MON" 6)
    local crop="$OUT/cal"
    shot "$MON" "$crop-0.ppm"; key Right; sleepms 300; shot "$MON" "$crop-1.ppm"; key Return; sleepms 300; shot "$MON" "$crop-2.ppm"
    local R="$LX0 $LX1 $((LY0 + 40)) $LY1"
    [ "$(region_diff "$crop-0.ppm" "$crop-1.ppm" $R)" -gt 50 ] && ok "calendar: Right (no click) changed what is drawn in the popup (month)" || bad "calendar: Right changed nothing in the popup"
    [ "$(region_diff "$crop-0.ppm" "$crop-2.ppm" $R)" -lt 50 ] && ok "calendar: Enter returned to the original month" || bad "calendar: Enter did not restore the first picture"
    key Escape; sleepms 300
    log_has "close id=date .* reason=escape" && ok "calendar: Escape closes (reason=escape)" || bad "calendar: Escape did not close"
    [ -z "$(log_problems)" ] && ok "no warnings or errors in the log" || bad "log has problems" "$(log_problems | head -5)"
    kill_sentinels
}

part_close() {
    echo "FR-MENU-04: ways to close (monitor $MON)"
    sentinels_ab "$MON" || { bad "sentinels did not start"; return; }
    local x0 y0 w h; read -r _ x0 y0 w h _ _ <<<"$(monitors | awk -v n="$MON" '$1 == n')"
    measure date "$MON" || { bad "could not measure the calendar"; return; }
    ipc popout close >/dev/null; sleepms 300
    reopen() { ipc popout close >/dev/null; sleepms 300; mark; popout_open date "$MON" >/dev/null; wait_open; }
    closed_by() { sleepms 500; wait_closed && logs | grep -o 'close id=date monitor=[^ ]* reason=[a-z]*' | tail -1; }
    reopen; key Escape; r=$(closed_by); [ -n "$r" ] && ok "Escape: $r" || bad "Escape did not close"
    reopen; click_at $((BX1 - 26)) $((BY0 + 25)); r=$(closed_by); [ -n "$r" ] && ok "close button (x=$((BX1 - 26)) y=$((BY0 + 25))): $r" || bad "close button did not close"
    local p; p=$(free_point "$MON")
    if [ -n "$p" ]; then reopen; click_at $p; r=$(closed_by); [ -n "$r" ] && ok "outside, empty desktop ($p): $r" || bad "empty desktop did not close"
    else info "no empty desktop point on $MON (windows cover it); skipped"; fi
    local b; b=$(sentinel_rect B)
    if [ -n "$b" ]; then set -- $b; reopen; click_at $(( $1 + $3 / 2 )) $(( $2 + $4 / 2 )); r=$(closed_by); [ -n "$r" ] && ok "outside, on another window (sentinel B): $r" || bad "another window did not close"; fi
    reopen; click_at $((x0 + w - 12)) "$BARY"; r=$(closed_by); [ -n "$r" ] && ok "outside, on the bar (x=$((x0 + w - 12)) — right end, assumed empty): $r" || bad "bar click did not close"
    reopen; click_at $((BX0 + (BX1 - BX0) / 2)) $((BY0 + 130)); sleepms 500
    [ "$(open_state)" = open ] && ok "a click inside (a calendar cell) does not close it" || bad "a click inside closed it"
    click_at "$MX" "$BARY"; r=$(closed_by); [ -n "$r" ] && ok "second click on the module (x=$MX): $r" || bad "second click did not close"
    mark; click_at "$MX" "$BARY"; sleepms 600; [ "$(open_state)" = open ] && ok "third click opens it again" || bad "third click did not open" "$(logs | grep popout | tail -3)"
    ipc popout close >/dev/null
    [ -z "$(log_problems)" ] && ok "no warnings or errors in the log" || bad "log has problems" "$(log_problems | head -5)"
    kill_sentinels
}

part_restore() {
    echo "FR-MENU-05 / FR-MENU-07: focus restoration and cursor (monitor $MON); S3 delay"
    sentinels_ab "$MON" || { bad "sentinels did not start"; return; }
    local p; p=$(free_point "$MON")
    [ -z "$p" ] && { info "no empty desktop point on $MON; the restore test needs one"; return; }
    local t0 t1 i cls
    for i in 1 2 3; do
        focus_sentinel A; mark; popout_open date "$MON" >/dev/null; wait_open
        local before; before=$(hyprctl cursorpos | tr -d ' ')
        hyprctl dispatch "hl.dsp.cursor.move({ x = ${p% *}, y = ${p#* } })" >/dev/null
        t0=$(nowms); wlrctl pointer move 1 0; wlrctl pointer move -1 0; wlrctl pointer click left
        cls=none; for _ in $(seq 1 100); do cls=$(active_class); [ "$cls" = alkshell-sentinel-A ] && break; sleepms 10; done
        t1=$(nowms)
        [ "$cls" = alkshell-sentinel-A ] && ok "run $i: the saved window was restored after a click on the empty desktop; $((t1 - t0)) ms from the click to the active window (S3: 150 ms timer)" || bad "run $i: not restored (active: $cls)" "$(logs | grep focus | tail -3)"
        info "run $i: cursor before the click $before, after the restore $(hyprctl cursorpos | tr -d ' ') (click point ${p% *},${p#* }); cursor:no_warps=$(hyprctl getoption cursor:no_warps | awk '/bool|int/ {print $2}')"
    done
    echo "  -- click on another window: no restore"
    local b; b=$(sentinel_rect B); set -- $b
    focus_sentinel A; mark; popout_open date "$MON" >/dev/null; wait_open
    click_at $(( $1 + $3 / 2 )) $(( $2 + $4 / 2 )); sleepms 700
    [ "$(active_class)" = alkshell-sentinel-B ] && ok "after a click on window B the active window is B (A was not restored)" || bad "active window is $(active_class), expected B" "$(logs | grep focus | tail -3)"
    log_has "another window is active; the saved window is not restored|saved window" && info "log: $(logs | grep focus | tail -2 | tr '\n' '|')"
    echo "  -- saved window gone"
    focus_sentinel A; mark; popout_open date "$MON" >/dev/null; wait_open
    local pa; pa=$(hyprctl clients -j | jq -r '.[] | select(.class == "alkshell-sentinel-A") | .pid'); kill "$pa" 2>/dev/null; sleepms 500
    click_at $p; sleepms 700
    [ -z "$(log_problems)" ] && ok "window A gone: no restore and no warning or error" || bad "log has problems" "$(log_problems | head -5)"
    info "log: $(logs | grep focus | tail -2 | tr '\n' '|')"
    kill_sentinels
}

part_geometry() {
    echo "FR-MENU-08: by the shell's geometry line (global coordinates): popout centre minus module centre, +-1 px; inside the monitor"
    local name x0 y0 w h sc tr id status
    status=$(ipc shell status)
    monitors | while read -r name x0 y0 w h sc tr; do
        for id in power date; do
            # Only a module that is not configured on this monitor's bar is left out; a configured one that
            # cannot be found still fails.
            jq -e --arg m "$name" --arg id "$id" '.monitors[$m].modules as $z | $z != null and ([$z.left, $z.center, $z.right] | add | index($id) == null)' <<<"$status" >/dev/null && {
                echo "  SKIP $name/$id: not configured on this monitor's bar"
                continue
            }
            measure "$id" "$name" || { echo "  FAIL $name/$id: could not measure"; continue; }
            local mx=$MX
            grim -o "$name" "$OUT/geometry-$name-$id-ipc.png"
            local ipcgeo; ipcgeo=$(logs | sed -n 's/.*\[popout\] geometry id='"$id"' monitor=[^ ]* module=\([^ ]*\) popout=\(.*\)$/\1 \2/p' | tail -1)
            ipc popout close >/dev/null; sleepms 400
            [ -z "$mx" ] && { echo "  FAIL $name/$id: could not find the module in the bar"; continue; }
            mark; click_at "$mx" "$BARY"; sleepms 900
            grim -o "$name" "$OUT/geometry-$name-$id-button.png"
            local g; g=$(logs | sed -n 's/.*\[popout\] geometry id='"$id"' monitor=[^ ]* module=\([^ ]*\) popout=\(.*\)$/\1 \2/p' | tail -1)
            if [ -z "$g" ]; then echo "  FAIL $name/$id: the click on the module (x=$mx) produced no geometry line"; continue; fi
            echo "       $name/$id: button  geometry line: module=${g% *} popout=${g#* }; IPC: module/popout=$ipcgeo"
            echo "$g" | awk -F'[ ,]' -v n="$name/$id" -v ox="$x0" -v oy="$y0" -v w="$w" -v h="$h" '{
                mc = $1 + $3 / 2; pc = $5 + $7 / 2; d = pc - mc
                inside = ($5 >= ox && $5 + $7 <= ox + w && $6 + $8 <= oy + h) ? "yes" : "no"
                if (d >= -1 && d <= 1 && inside == "yes") printf "  ok   %s: popout centre %.1f, module centre %.1f (offset %.2f px); inside the monitor\n", n, pc, mc, d
                else printf "  FAIL %s: popout centre %.1f, module centre %.1f (offset %.2f px); inside the monitor: %s\n", n, pc, mc, d, inside }'
            ipc popout close >/dev/null
        done
    done | tee "$OUT/geometry.txt"
    if grep -q "  FAIL" "$OUT/geometry.txt" || ! grep -q "  ok " "$OUT/geometry.txt"; then
        FAIL=$((FAIL + 1))
    else
        PASS=$((PASS + 1))
    fi
    info "the screenshots geometry-*.png are visual support only; the verdict is the geometry line"
}

part_power() {
    echo "FR-MENU-13 / FR-POL-04: choose by click; an external change moves the mark (monitor $MON)"
    save_policy
    ipc popout close >/dev/null; mark
    measure power "$MON" || { bad "could not measure the power popout"; return; }
    local pols; pols=$(ipc power list | jq -r '.policies[]'); local n; n=$(echo "$pols" | wc -l)
    info "policies offered: $(echo "$pols" | tr '\n' ' ') (active: $(power_get))"
    local i=0 pol want
    while read -r pol; do
        if [ "$pol" != "$(power_get)" ]; then
            click_at "$CX" $((BY0 + 12 + 28 + i * 34 + 16)); sleepms 800
            [ "$(power_get)" = "$pol" ] && ok "click on row $i ($pol): the policy is now $pol" || bad "click on row $i ($pol): policy is $(power_get)"
            [ "$(open_state)" = open ] && ok "the popout stays open after the click" || info "the popout closed after the click"
        fi
        i=$((i + 1))
    done <<<"$pols"
    shot "$MON" "$OUT/p-a.ppm"
    local cur other; cur=$(powerprofilesctl get)
    other=$(powerprofilesctl list | sed -n 's/^[* ] *\([a-z-]*\):$/\1/p' | grep -vx "$cur" | head -1)
    powerprofilesctl set "$other"; sleepms 800
    shot "$MON" "$OUT/p-b.ppm"
    [ "$(region_diff "$OUT/p-a.ppm" "$OUT/p-b.ppm" $LX0 $LX1 $LY0 $LY1)" -gt 20 ] && ok "external powerprofilesctl set $other ($cur before): what is drawn changed (the mark moved); power get: $(power_get)" || bad "external change did not change the picture" "power get: $(power_get)"
    grim -o "$MON" "$OUT/power-mark.png"
    ipc popout close >/dev/null
    powerprofilesctl set "$cur"
}

part_other() {
    echo "FR-MENU-17, click case: with A open, a click on module B (documentary)"
    measure date "$MON" && local dx=$MX; ipc popout close >/dev/null
    measure power "$MON" && local px=$MX
    [ -z "${dx:-}" ] || [ -z "${px:-}" ] && { info "could not locate the modules"; return; }
    mark; popout_open power "$MON" >/dev/null; wait_open
    click_at "$dx" "$BARY"; sleepms 800
    info "power open, one click on the date module (x=$dx): $(logs | grep -E 'popout\] (open|close)' | tail -3 | tr '\n' '|')"
    [ "$(open_state)" = open ] && info "result: after ONE click a popout is open ($(logs | grep -o 'open id=[a-z]*' | tail -1))" || info "result: after one click nothing is open; another click is needed"
    ipc popout close >/dev/null
}

# ---- cross: popout on one monitor, windows on the other (desktop, two monitors) -----------------------------
focus_mon() { hyprctl dispatch "hl.dsp.focus({ monitor = \"$1\" })" >/dev/null; sleepms 300; }
focused_mon() { hyprctl monitors -j | jq -r '.[] | select(.focused) | .name'; }
# Floating kitty (class alkshell-sentinel-K) on monitor $1 whose raw keystrokes are appended to file $2.
sentinel_keys() {
    local x0 y0 i; read -r _ x0 y0 _ _ _ _ <<<"$(monitors | awk -v n="$1" '$1 == n')"
    focus_mon "$1"; : >"$2"
    kitty --class alkshell-sentinel-K -o cursor_blink_interval=0 -e sh -c "stty raw -echo; exec dd bs=1 of='$2' 2>/dev/null" >/dev/null 2>&1 &
    SENTINELS+=("$!")
    for i in $(seq 1 60); do sentinel_addr K | grep -q . && break; sleepms 100; done
    sentinel_addr K | grep -q . || return 1
    place K $((x0 + 60)) $((y0 + 120)) 400 300; focus_sentinel K
}
# $1 = monitor of the popout, $2 = monitor of the saved window.
cross_keys() {
    local pm=$1 wm=$2 f="$OUT/keys-K-$2.bin" before after
    echo "  -- popout on $pm, active window on $wm"
    sentinel_keys "$wm" "$f" || { bad "keys sentinel did not start on $wm"; return; }
    [ "$(active_class)" = alkshell-sentinel-K ] && [ "$(focused_mon)" = "$wm" ] || info "setup: active $(active_class) on $(focused_mon)"
    save_policy; before=$(power_get); mark
    popout_open power "$pm" >/dev/null; wait_open
    info "popout open on $pm: active window $(active_class), focused monitor $(focused_mon)"
    key Down; key Return; sleepms 800; after=$(power_get)
    if [ "$after" = "$before" ]; then key Up; key Return; sleepms 800; after=$(power_get); fi
    [ "$after" != "$before" ] && ok "keys reached the popup on $pm ($before -> $after)" || bad "keys did not change the policy ($before)"
    [ ! -s "$f" ] && ok "the window on $wm received no key while the popout was open (g)" || bad "the window on $wm received $(wc -c <"$f") bytes: $(od -An -c "$f" | head -2)"
    key Escape; sleepms 300; wait_closed; sleepms 500
    [ "$(active_class)" = alkshell-sentinel-K ] && ok "after Escape the focus is back on the window on $wm (monitor $(focused_mon))" || bad "after Escape the active window is $(active_class) on $(focused_mon)"
    key x; sleepms 300
    [ -s "$f" ] && ok "control: a key after closing reaches the window on $wm" || bad "control: no key reached the window on $wm after closing"
    [ -z "$(log_problems)" ] && ok "no warnings or errors in the log" || bad "log has problems" "$(log_problems | head -5)"
    kill_sentinels; sleepms 300
}
cross_click() {
    local pm=$1 wm=$2 f="$OUT/keys-K-click.bin" p c0 c1 t0 t1 i
    echo "  -- click on the empty desktop of $pm, saved window on $wm"
    sentinel_keys "$wm" "$f" || { bad "keys sentinel did not start on $wm"; return; }
    local x0 y0; read -r _ x0 y0 _ _ _ _ <<<"$(monitors | awk -v n="$pm" '$1 == n')"
    p="$((x0 + 40)) $((y0 + 120))"
    mark; popout_open date "$pm" >/dev/null; wait_open
    c0=$(hyprctl cursorpos | tr -d ' ')
    t0=$(nowms); click_at $p; t1=""
    for i in $(seq 1 60); do [ "$(active_class)" = alkshell-sentinel-K ] && { t1=$(nowms); break; }; sleepms 25; done
    sleepms 400; c1=$(hyprctl cursorpos | tr -d ' ')
    if [ -n "$t1" ]; then ok "the saved window on $wm was restored after a click on $pm: $((t1 - t0)) ms (focused monitor $(focused_mon))"
    else bad "the saved window on $wm was not restored (active: $(active_class), focused monitor $(focused_mon))"; fi
    info "cursor before the click $c0, after the restore $c1 (click point ${p// /,}); monitor under it: $(hyprctl cursorpos -j | jq -r .x)"
    info "log: $(logs | grep -E '\[(focus|popout)\]' | sed 's/^ *//' | tr '\n' '|')"
    key y; sleepms 300; [ -s "$f" ] && ok "control: a key reaches the restored window" || bad "control: key did not reach the window"
    ipc popout close >/dev/null; kill_sentinels; sleepms 300
}
part_cross() {
    echo "Two monitors: FR-MENU-02 (g), FR-MENU-05 across monitors, FR-MENU-17 across monitors"
    local a=HDMI-A-1 b=DP-1 n
    # FR-MENU-17 by IPC: opening on the other monitor replaces the open one; never two open.
    for pair in "$a $b" "$b $a"; do
        set -- $pair
        ipc popout close >/dev/null; sleepms 300; mark
        ipc popout open power "$1" >/dev/null; sleepms 500; ipc popout open date "$2" >/dev/null; sleepms 500
        ipc popout open power "$1" >/dev/null; sleepms 500; ipc popout close >/dev/null; sleepms 300
        ev=$(logs | grep -oE '\[popout\] (open|close) id=[a-z]+ monitor=[^ ]+( reason=[a-z-]+)?' | sed 's/\[popout\] //' | tr '\n' '|')
        n=$(logs | grep -oE '\[popout\] (open|close) id=' | awk '/open/{c++; if(c>m)m=c} /close/{c--} END{print m+0}')
        info "events $1 then $2 then $1: $ev"
        [ "$n" = 1 ] && ok "open on $1, then $2, then $1: never more than one open" || bad "up to $n popouts open at once"
        logs | grep -q "close id=power monitor=$1 reason=replaced" && ok "opening on $2 closed the one on $1 (replaced)" || bad "no 'replaced' close for $1"
    done
    cross_keys "$a" "$b"; cross_keys "$b" "$a"
    cross_click "$a" "$b"; cross_click "$b" "$a"
}

case "$WHAT" in
    preflight) part_preflight ;;
    grab) part_preflight; part_grab ;;
    keys) part_preflight; part_keys ;;
    close) part_preflight; part_close ;;
    restore) part_preflight; part_restore ;;
    geometry) part_preflight; part_geometry ;;
    power) part_preflight; part_power ;;
    other) part_preflight; part_other ;;
    cross) part_preflight; part_cross ;;
    all) part_preflight; part_grab; part_keys; part_close; part_restore; part_geometry; part_power; part_other; part_cross ;;
    *) echo "unknown part $WHAT" >&2; exit 2 ;;
esac
summary
