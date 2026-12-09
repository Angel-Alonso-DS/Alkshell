#!/usr/bin/env bash
# N2 local tests for a running Hyprland session (run by the user, not part of `nix flake check`).
#
#   hyprland-local.sh [dispatch|layer|all]     (default: all)
#
# dispatch  FR-MENU-10 (Lua rule) and FR-BAR-04 (the action behind a workspace click). A throwaway
#           copy of the shell with a test harness runs offscreen (no bar) inside your session:
#             - Exec.hyprDispatch(["hl.dsp.focus({ workspace = 7 })"]) changes to workspace 7 and
#               answers kind "ok"; the log records the ok;
#             - Workspaces.focus(7), what a click on the workspace 7 button calls, does the same;
#             - Workspaces.focus("7; reboot") and focus(0) run nothing;
#             - Exec.hyprDispatch(["workspace", "7"]) (classic syntax) is an error: the log has the
#               `error:` line from stdout;
#             - Workspaces.ready becomes true within ~5 s, then the adapter's list for each monitor equals
#               `hyprctl workspaces` (ids > 0), compared once.
#           It switches workspace and goes back to the one you were on. Nothing else changes.
# layer     FR-BAR-01 on the RUNNING shell (the alkshell unit): for every monitor, the bar layer is at
#           y = 0, as high as monitors.<connector>.height, 4 px in from each side, and the reserved
#           top zone equals that height. Rotated monitors (DP-1) are included: it prints each
#           monitor's transform and scale. Needs no other layer reserving space on top (hide Waybar:
#           SUPER+SPACE).
#
# Needs: hyprctl, jq, quickshell (found behind `alkshell`), a running Hyprland.
set -u

HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
ROOT=$(cd "$HERE/../.." && pwd)
WHAT=${1:-all}
TMP=$(mktemp -d "${TMPDIR:-/tmp}/n2-local.XXXXXX")
PASS=0
FAIL=0
PID=""
START_WS=""

ok() { PASS=$((PASS + 1)); echo "  ok   $1"; }
bad() { FAIL=$((FAIL + 1)); echo "  FAIL $1"; shift; for l in "$@"; do echo "       $l"; done; }

cleanup() {
    [ -n "$PID" ] && kill "$PID" 2>/dev/null
    if [ -n "$START_WS" ]; then hyprctl dispatch "hl.dsp.focus({ workspace = $START_WS })" >/dev/null 2>&1; fi
    rm -rf "$TMP"
}
trap cleanup EXIT

command -v hyprctl >/dev/null || { echo "hyprctl not found" >&2; exit 2; }
hyprctl version >/dev/null 2>&1 || { echo "no running Hyprland (HYPRLAND_INSTANCE_SIGNATURE?)" >&2; exit 2; }

wait_for() {
    local i
    for i in $(seq 1 100); do
        "$@" >/dev/null 2>&1 && return 0
        sleep 0.1
    done
    return 1
}
clean_log() { sed 's/\x1b\[[0-9;]*m//g' "$TMP/shell.log"; }

part_dispatch() {
    echo "FR-MENU-10 / FR-BAR-04: dispatch with the Lua rule (throwaway shell, offscreen)"
    local qs i id r
    qs=$(grep -o '/nix/store/[^ "]*/bin/quickshell' "$(command -v alkshell)" | head -1)
    if [ -z "$qs" ] || [ ! -x "$qs" ]; then
        echo "  could not find the quickshell binary behind $(command -v alkshell)"
        return 2
    fi
    mkdir -p "$TMP/shell" "$TMP/config" "$TMP/state" "$TMP/cache"
    cp -r "$ROOT/shell/." "$TMP/shell/"
    chmod -R u+w "$TMP/shell"
    cp -r "$HERE/harness-local/." "$TMP/shell/"
    chmod -R u+w "$TMP/shell"
    START_WS=$(hyprctl activeworkspace -j | jq -r .id)
    echo "  you are on workspace $START_WS; it is restored at the end"
    XDG_CONFIG_HOME="$TMP/config" XDG_STATE_HOME="$TMP/state" XDG_CACHE_HOME="$TMP/cache" \
        QT_QPA_PLATFORM=offscreen QT_QUICK_BACKEND=software "$qs" --no-color -p "$TMP/shell" >"$TMP/shell.log" 2>&1 &
    PID=$!
    ipc() { "$qs" ipc --pid "$PID" call "$@"; }
    if ! wait_for bash -c "'$qs' ipc --pid $PID call shell status | jq -e .ok"; then
        bad "the throwaway shell did not answer IPC" "$(tail -5 "$TMP/shell.log")"
        return 1
    fi
    result() {
        local k r
        for k in $(seq 1 50); do
            r=$(ipc harness result "$1")
            [ "$r" != pending ] && { echo "$r"; return 0; }
            sleep 0.1
        done
        echo pending
    }

    id=$(ipc harness hypr '{"args":["hl.dsp.focus({ workspace = 7 })"]}')
    r=$(result "$id")
    if jq -e '.kind == "ok" and .ok == true' <<<"$r" >/dev/null 2>&1; then ok "hyprDispatch hl.dsp.focus({ workspace = 7 }) answers kind ok"; else bad "hyprDispatch with the Lua rule" "$r"; fi
    if wait_for bash -c "[ \"\$(hyprctl activeworkspace -j | jq -r .id)\" = 7 ]"; then ok "the active workspace is 7"; else bad "the active workspace is not 7" "$(hyprctl activeworkspace -j | jq -c '{id,name}')"; fi
    clean_log | grep -qF '[hyprland] hyprctl dispatch ["hl.dsp.focus({ workspace = 7 })"]: ok' && ok "the log records the ok" || bad "no ok line in the log" "$(clean_log | grep hyprland | tail -3)"

    hyprctl dispatch "hl.dsp.focus({ workspace = $START_WS })" >/dev/null 2>&1
    sleep 0.3
    r=$(ipc harness focus 7)
    if [ "$r" = true ] && wait_for bash -c "[ \"\$(hyprctl activeworkspace -j | jq -r .id)\" = 7 ]"; then ok "Workspaces.focus(7) (the click action) switched to workspace 7"; else bad "Workspaces.focus(7)" "returned: $r"; fi
    clean_log | grep -c '\[hyprland\] .*hl.dsp.focus({ workspace = 7 })"\]: ok' | grep -qx 2 && ok "the log has an ok for the click action as well" || bad "expected two ok lines for workspace 7" "$(clean_log | grep hyprland | tail -4)"
    hyprctl dispatch "hl.dsp.focus({ workspace = $START_WS })" >/dev/null 2>&1

    [ "$(ipc harness focus '"7; reboot"')" = false ] && ok "a non-integer id runs nothing (false)" || bad "a non-integer id was accepted"
    [ "$(ipc harness focus 0)" = false ] && ok "id 0 runs nothing (false)" || bad "id 0 was accepted"

    id=$(ipc harness hypr '{"args":["workspace","7"]}')
    r=$(result "$id")
    if jq -e '.ok == false and .kind == "error"' <<<"$r" >/dev/null 2>&1; then ok "the classic syntax (workspace 7) is an error"; else bad "the classic syntax did not fail as expected" "$r"; fi
    clean_log | grep -qE 'ERROR.*\[hyprland\] .*"workspace","7".*error:' && ok "the log has the error: line from stdout" || bad "no error line in the log" "$(clean_log | grep hyprland | tail -3)"

    # The adapter connects to Hyprland on first use and fills its lists asynchronously: wait for
    # Workspaces.ready (up to ~5 s), then compare once, strictly.
    local ready=false
    for i in $(seq 1 50); do
        [ "$(ipc harness ready)" = true ] && { ready=true; break; }
        sleep 0.1
    done
    if [ "$ready" = true ]; then ok "Workspaces.ready became true"; else bad "Workspaces.ready did not become true in 5 s"; fi

    local monitor want got
    for monitor in $(hyprctl monitors -j | jq -r '.[].name'); do
        want=$(hyprctl workspaces -j | jq -c --arg m "$monitor" '[.[] | select(.monitor == $m and .id > 0) | .id] | sort')
        got=$(ipc harness workspaces "$monitor" | jq -c '[.[].id]')
        [ "$want" = "$got" ] && ok "adapter list for $monitor equals hyprctl: $got" || bad "list for $monitor differs" "hyprctl: $want" "adapter: $got"
    done
}

part_layer() {
    echo "FR-BAR-01: bar layer and reserved zone on the running shell"
    local status height name x y w h reserved transform scale lw lh mx my
    status=$(alkshell ipc call shell status 2>&1) || { echo "  the running shell does not answer IPC: $status"; return 2; }
    for name in $(hyprctl monitors -j | jq -r '.[].name'); do
        height=$(jq -r --arg n "$name" '.monitors[$n].height' <<<"$status")
        read -r x y w h < <(hyprctl layers -j | jq -r --arg n "$name" '.[$n].levels | to_entries[].value[] | select(.namespace == "alkshell-bar") | "\(.x) \(.y) \(.w) \(.h)"' | head -1)
        read -r reserved transform scale lw lh mx my < <(hyprctl monitors -j | jq -r --arg n "$name" '.[] | select(.name == $n) | "\(.reserved[1]) \(.transform) \(.scale) \(.width) \(.height) \(.x) \(.y)"')
        # hyprctl layers reports global coordinates: make them relative to the monitor.
        [ -n "${y:-}" ] && { x=$((x - mx)); y=$((y - my)); }
        echo "  $name: transform $transform, scale $scale, configured height $height, layer x=$x y=$y w=$w h=$h, reserved top=$reserved"
        if [ -z "${y:-}" ]; then bad "$name: no layer with namespace alkshell-bar"; continue; fi
        [ "$y" -eq 0 ] && ok "$name: the layer is at y = 0 (relative to the monitor)" || bad "$name: y is $y"
        [ "$h" -eq "$height" ] && ok "$name: the layer is $height px high" || bad "$name: height $h, expected $height"
        [ "$reserved" -eq "$height" ] && ok "$name: the reserved zone ($reserved) equals the bar height" || bad "$name: reserved top is $reserved, expected $height" "(another layer reserving space on top? hide Waybar first)"
        # Logical width: the physical mode, swapped when rotated 90/270 (transform 1, 3, 5, 7), over the scale.
        local phys=$lw
        case $transform in 1 | 3 | 5 | 7) phys=$lh ;; esac
        local logical
        logical=$(awk -v p="$phys" -v s="$scale" 'BEGIN{printf "%d", p / s + 0.5}')
        if [ "$x" -eq 4 ] && [ $((w + 8 - logical)) -ge -1 ] && [ $((w + 8 - logical)) -le 1 ]; then
            ok "$name: 4 px in from each side (x = 4, width $w of $logical)"
        else
            bad "$name: x=$x w=$w, expected x=4 and w=$((logical - 8)) (+-1)"
        fi
    done
}

rc=0
case $WHAT in
dispatch) part_dispatch || rc=$? ;;
layer) part_layer || rc=$? ;;
all)
    part_dispatch || rc=$?
    part_layer || rc=$?
    ;;
*) echo "usage: $0 [dispatch|layer|all]"; exit 64 ;;
esac

echo
echo "passed: $PASS, failed: $FAIL (exit code of the run: $rc)"
[ "$FAIL" -eq 0 ] && [ "$rc" -eq 0 ]
