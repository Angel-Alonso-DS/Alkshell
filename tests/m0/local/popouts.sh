#!/usr/bin/env bash
# M0 stage 4: popout tests on the RUNNING shell (the alkshell unit) in a Hyprland session.
#
#   popouts.sh [preflight|keys|close|restore|geometry|power|other|all]     (default: all)
#   MON=<connector> selects the monitor of every part but geometry (default: the first one listed).
#
# preflight  the unit runs this checkout's shell/ (ExecStart + journal start line). Nothing counts without it.
# keys       FR-MENU-02 (grab holds only the popup: log + code) and FR-MENU-03 (no prior click: Down/Return in
#            `power` changes the policy; Right/Enter/Escape in the calendar act on it).
# close      FR-MENU-04: Escape, close button, click outside (empty desktop, another window, the bar), second
#            click on the module (toggle), third click opens; a click inside does not close.
# restore    FR-MENU-05 (restore after a click on the empty desktop; not after a click on another window; the
#            saved window gone: nothing restored, no error; real delay vs 150 ms = S3) and FR-MENU-07 (cursor).
# geometry   FR-MENU-08: popup box per monitor, by button and by IPC, both popouts; screenshots in $OUT.
# power      FR-MENU-13 / FR-POL-04: choose by real click; an external change (powerprofilesctl set) moves the mark.
# other      FR-MENU-17, click case: with A open, a click on module B. Documents what happens; never fails.
#
# Sentinels are kitty windows of class alkshell-sentinel-*; only those are closed. Nothing of Hyprland's
# configuration changes. The power policy, the cursor and the active window are restored on exit.
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=lib.sh
. "$HERE/lib.sh"
WHAT=${1:-all}
MON=${MON:-$(monitors | head -1 | cut -d' ' -f1)}
BAR=42   # monitors.default.height

# Opens popout $1 on monitor $2 by IPC and measures its box (logical px, global): sets BX0 BX1 BY0 BY1.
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
    BX0=$(python3 -I -c "print(round($x0 + $bx0/$sc))"); BX1=$(python3 -I -c "print(round($x0 + $bx1/$sc))")
    BY0=$(python3 -I -c "print(round($y0 + $by0/$sc))"); BY1=$(python3 -I -c "print(round($y0 + $by1/$sc))")
    CX=$(( (BX0 + BX1) / 2 )); BARY=$((y0 + BAR / 2))
}

part_preflight() { echo "preflight"; preflight || { echo "STOP: the unit does not run the new code"; summary; exit 1; }; }

part_keys() {
    echo "FR-MENU-02 / FR-MENU-03: grab and keyboard, no prior click (monitor $MON)"
    grep -n "windows:" "$HERE/../../../shell/popouts/FocusGrab.qml" | sed 's/^/       code: /'
    grep -q "windows: \[root.surface\]\|windows: \[.*surface.*\]" "$HERE/../../../shell/popouts/FocusGrab.qml" && ok "code: the grab's windows are the popup only" || bad "code: the grab's windows are not just the popup" "$(grep -n windows "$HERE/../../../shell/popouts/FocusGrab.qml")"
    sentinel A || { bad "sentinel A did not start"; return; }
    focus_sentinel A; save_policy
    mark; popout_open power "$MON" >/dev/null; wait_open
    log_has "no focus grab was active" && bad "log: the grab was not active" || ok "log: no 'no focus grab' line (the grab was active)"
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
    [ "$(diffbox "$crop-0.ppm" "$crop-1.ppm" 0)" != none ] && ok "calendar: Right (no click) changed what is drawn (month)" || bad "calendar: Right changed nothing"
    [ "$(diffbox "$crop-0.ppm" "$crop-2.ppm" 0)" = none ] && ok "calendar: Enter returned to the original month" || bad "calendar: Enter did not restore the first picture"
    key Escape; sleepms 300
    log_has "close id=date .* reason=escape" && ok "calendar: Escape closes (reason=escape)" || bad "calendar: Escape did not close"
    [ -z "$(log_problems)" ] && ok "no warnings or errors in the log" || bad "log has problems" "$(log_problems | head -5)"
    kill_sentinels
}

part_close() {
    echo "FR-MENU-04: ways to close (monitor $MON)"
    sentinel A && sentinel B || { bad "sentinels did not start"; return; }
    local x0 y0 w h; read -r _ x0 y0 w h _ _ <<<"$(monitors | awk -v n="$MON" '$1 == n')"
    measure date "$MON" || { bad "could not measure the calendar"; return; }
    ipc popout close >/dev/null; sleepms 300
    reopen() { mark; popout_open date "$MON" >/dev/null; wait_open; }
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
    click_at "$CX" "$BARY"; r=$(closed_by); [ -n "$r" ] && ok "second click on the module (x=$CX): $r" || bad "second click did not close"
    mark; click_at "$CX" "$BARY"; sleepms 600; [ "$(open_state)" = open ] && ok "third click opens it again" || bad "third click did not open" "$(logs | grep popout | tail -3)"
    ipc popout close >/dev/null
    [ -z "$(log_problems)" ] && ok "no warnings or errors in the log" || bad "log has problems" "$(log_problems | head -5)"
    kill_sentinels
}

part_restore() {
    echo "FR-MENU-05 / FR-MENU-07: focus restoration and cursor (monitor $MON); S3 delay"
    sentinel A && sentinel B || { bad "sentinels did not start"; return; }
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
    echo "FR-MENU-08: popup box per monitor (button and IPC); ±1 px between them; inside the monitor"
    local name x0 y0 w h sc tr id
    monitors | while read -r name x0 y0 w h sc tr; do
        for id in power date; do
            measure "$id" "$name" || { echo "  FAIL $name/$id: could not measure"; continue; }
            local ix0=$BX0 ix1=$BX1 iy0=$BY0 icx=$CX
            grim -o "$name" "$OUT/geometry-$name-$id-ipc.png"
            ipc popout close >/dev/null; sleepms 400
            hyprctl dispatch "hl.dsp.cursor.move({ x = $((x0 + 2)), y = $((y0 + 400)) })" >/dev/null
            click_at "$icx" "$BARY"; sleepms 600
            shot "$name" "$OUT/m-btn.ppm"; grim -o "$name" "$OUT/geometry-$name-$id-button.png"
            local box; box=$(diffbox "$OUT/m-closed.ppm" "$OUT/m-btn.ppm" "$(python3 -I -c "print(int($BAR*$sc)+2)")")
            read -r bx0 bx1 by0 _ <<<"$box"
            local px0; px0=$(python3 -I -c "print(round($x0 + $bx0/$sc))"); local px1; px1=$(python3 -I -c "print(round($x0 + $bx1/$sc))")
            local inside=no; [ "$ix0" -ge "$x0" ] && [ "$ix1" -le $((x0 + w - 1)) ] && inside=yes
            if [ "$box" != none ] && [ $((px0 - ix0)) -ge -1 ] && [ $((px0 - ix0)) -le 1 ] && [ $((px1 - ix1)) -ge -1 ] && [ $((px1 - ix1)) -le 1 ]; then
                echo "  ok   $name/$id: IPC box x=$ix0..$ix1 y=$iy0, button box x=$px0..$px1 (±1 px), inside monitor: $inside; scale $sc transform $tr; screenshots in $OUT"
            else
                echo "  FAIL $name/$id: IPC box x=$ix0..$ix1, button box ${box} (px) scale $sc transform $tr"
            fi
            ipc popout close >/dev/null
        done
    done | tee "$OUT/geometry.txt"
    grep -c "  FAIL" "$OUT/geometry.txt" | grep -qx 0 && PASS=$((PASS + 1)) || FAIL=$((FAIL + 1))
    info "the module/popup centring is judged on the screenshots (geometry-*.png); the numbers compare IPC with button"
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
    [ "$(diffbox "$OUT/p-a.ppm" "$OUT/p-b.ppm" 0)" != none ] && ok "external powerprofilesctl set $other ($cur before): what is drawn changed (the mark moved); power get: $(power_get)" || bad "external change did not change the picture" "power get: $(power_get)"
    grim -o "$MON" "$OUT/power-mark.png"
    ipc popout close >/dev/null
    powerprofilesctl set "$cur"
}

part_other() {
    echo "FR-MENU-17, click case: with A open, a click on module B (documentary)"
    measure date "$MON" && local dx=$CX; ipc popout close >/dev/null
    measure power "$MON" && local px=$CX
    [ -z "${dx:-}" ] || [ -z "${px:-}" ] && { info "could not locate the modules"; return; }
    mark; popout_open power "$MON" >/dev/null; wait_open
    click_at "$dx" "$BARY"; sleepms 800
    info "power open, one click on the date module (x=$dx): $(logs | grep -E 'popout\] (open|close)' | tail -3 | tr '\n' '|')"
    [ "$(open_state)" = open ] && info "result: after ONE click a popout is open ($(logs | grep -o 'open id=[a-z]*' | tail -1))" || info "result: after one click nothing is open; another click is needed"
    ipc popout close >/dev/null
}

case "$WHAT" in
    preflight) part_preflight ;;
    keys) part_preflight; part_keys ;;
    close) part_preflight; part_close ;;
    restore) part_preflight; part_restore ;;
    geometry) part_preflight; part_geometry ;;
    power) part_preflight; part_power ;;
    other) part_preflight; part_other ;;
    all) part_preflight; part_keys; part_close; part_restore; part_geometry; part_power; part_other ;;
    *) echo "unknown part $WHAT" >&2; exit 2 ;;
esac
summary
