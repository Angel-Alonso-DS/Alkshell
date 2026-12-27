#!/usr/bin/env bash
# Does stopping the shell crash Hyprland? (NixOS 26.11 milestone.) Meant for the desktop.
#
#   SELFTEST=1 bash tests/nested/teardown.sh     the script's own check, run it first (see below)
#   bash tests/nested/teardown.sh
#
# Everything runs against a NESTED Hyprland (a window of your session), first 0.55.4 and then 0.57.2.
# No instance of your shell is touched. Do not move the mouse over the nested window while it runs.
#
# What it does to the system:
#   - `nix build --no-link`: may download both Hyprland and Quickshell into the Nix store. Nothing is
#     installed or activated.
#   - writes under a new directory from `mktemp -d`, which it never deletes (the logs stay there).
#   - starts two transient user units of its own (alk-nested-hypr-<pid>, alk-nested-shell-<pid>) and a
#     virtual pointer inside the nested instance. It stops those and nothing else: stopping a unit ends
#     the processes of that unit only, forked children included.
#   - each nested Hyprland leaves its own directory under $XDG_RUNTIME_DIR/hypr/; it stays.
#   - the whole run is limited to LIMIT seconds (default 2400), and so is each unit.
#
# The nested Hyprland must not open a seat: with one, it imports its WAYLAND_DISPLAY and more into your
# systemd user manager. Its unit gets a seatd socket that does not exist, the script asks it and its log
# to confirm there is no session, and it compares the manager's WAYLAND_DISPLAY, DISPLAY and
# HYPRLAND_INSTANCE_SIGNATURE before, during and after every nested instance. A change stops the run,
# printing the original values and how to restore them; the script changes nothing there itself.
#
# Before testing anything it checks that the nested outputs have a size. If they do not, it stops there
# and keeps the log.
#
#   tooltip   the pointer is over `time` and the tooltip is shown (no popout)
#   popout    the calendar popout is open and the pointer is over it
# each with: systemctl stop, systemctl restart, SIGTERM. REPS repetitions (default 10).
# A run passes only if the state was confirmed first and the nested Hyprland survives the action.
#
# SELFTEST=1: Hyprland 0.55.4 only, one repetition of `stop` for each case. In the first one the script
# itself sends SIGSEGV to its nested unit (that leaves a core dump): it must record "crash", start
# another instance and run the second case. That one must reach its state: "ok", or "crash" if 0.55.4
# really crashes there.
#
# Exit codes. Verdicts, and only these:
#   10  0.55.4 crashed and 0.57.2 passed every run
#   11  0.57.2 crashed
#   12  not conclusive (no crash on 0.55.4, or a state could not be set up)
# Self-test: 20 passed, 21 failed.
# Anything else is a failed script and no verdict: 2 something missing, 4 time limit or interrupted,
# 5 nested instance unusable, 6 the session's environment changed, 1 and others a bash error.
set -u
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
ROOT=$(cd "$HERE/../.." && pwd)
LIMIT=${LIMIT:-2400}
REPS=${REPS:-10}
SELFTEST=${SELFTEST:-}
[ -n "$SELFTEST" ] && REPS=1
REV_055=ee48b147c18c7de1e6ec97dc74792be42724bed1 # the desktop's pin: Hyprland 0.55.4, Quickshell 0.3.0
REV_057=a70507a5bf7d2cf17e49402ec3da4471a4d2867d # NixOS 26.11: Hyprland 0.57.2, Quickshell 0.3.2

# ---- outer part: get the packages, then run again under the time limit ------------------------------------------
if [ -z "${ALK_NESTED_RUN:-}" ]; then
    : "${WAYLAND_DISPLAY:?run it inside a Wayland session}"
    for t in nix jq python3 systemctl systemd-run timeout coredumpctl; do command -v "$t" >/dev/null || { echo "$t not found" >&2; exit 2; }; done
    pkg() { nix build --no-link --print-out-paths "github:NixOS/nixpkgs/$1#$2^out"; }
    echo "getting Hyprland and Quickshell (store only)"
    H55=$(pkg $REV_055 hyprland) && Q55=$(pkg $REV_055 quickshell) && H57=$(pkg $REV_057 hyprland) && Q57=$(pkg $REV_057 quickshell) || { echo "nix build failed" >&2; exit 2; }
    OUT=$(mktemp -d -t alkshell-nested-XXXXXX) || exit 2
    echo "output: $OUT"
    env ALK_NESTED_RUN=1 OUT="$OUT" H55="$H55" Q55="$Q55" H57="$H57" Q57="$Q57" LIMIT="$LIMIT" REPS="$REPS" SELFTEST="$SELFTEST" \
        timeout --foreground --kill-after=60 "$LIMIT" bash "${BASH_SOURCE[0]}" 2>&1 | tee -i "$OUT/teardown.log"
    rc=${PIPESTATUS[0]}
    [ "$rc" = 124 ] && { echo "time limit of $LIMIT s reached" | tee -a "$OUT/teardown.log"; rc=4; }
    case $rc in
        10 | 11 | 12 | 20 | 21) ;;
        *) echo "SCRIPT FAILED, no verdict (exit $rc)" | tee -a "$OUT/teardown.log" ;;
    esac
    echo "log: $OUT/teardown.log (exit $rc)"
    exit "$rc"
fi

# ---- inner part ---------------------------------------------------------------------------------------------------
MON=alk-test
HOST_SOCK=$XDG_RUNTIME_DIR/${WAYLAND_DISPLAY##*/}
HOST_SIG=${HYPRLAND_INSTANCE_SIGNATURE:-}
HUNIT=alk-nested-hypr-$$
SUNIT=alk-nested-shell-$$
HYPR="" QS="" SIG="" SOCK="" HPID="" VER=""
PTRJOB="" PIN="" POUT="" # the virtual pointer: its process and our own copies of its pipes
INST=0 ENV_CHANGED=""
sleepms() { python3 -I -c "import time,sys; time.sleep(int(sys.argv[1])/1000)" "$1"; }
stop_unit() { timeout 40 systemctl --user stop "$1" >/dev/null 2>&1; timeout 10 systemctl --user reset-failed "$1" >/dev/null 2>&1; return 0; }
# The coproc's own variables vanish when it dies (the compositor crashed): only our copies are used.
pointer_stop() {
    [ -n "$PIN" ] && exec {PIN}<&-
    [ -n "$POUT" ] && exec {POUT}>&-
    [ -n "$PTRJOB" ] && { kill "$PTRJOB" 2>/dev/null; wait "$PTRJOB" 2>/dev/null; }
    PTRJOB="" PIN="" POUT=""
    return 0
}
instance_log() { echo "$OUT/hypr-$VER-$INST"; }
save_log() { [ -n "$SIG" ] && cp "$XDG_RUNTIME_DIR/hypr/$SIG/hyprland.log" "$(instance_log)-runtime.log" 2>/dev/null; return 0; }
nested_stop() { pointer_stop; save_log; stop_unit "$HUNIT"; HPID="" SIG=""; }

# What a nested Hyprland with a seat would overwrite in the user manager.
session_env() {
    local all
    all=$(timeout 10 systemctl --user show-environment) || return 1
    grep -E '^(WAYLAND_DISPLAY|DISPLAY|HYPRLAND_INSTANCE_SIGNATURE)=' <<<"$all" | sort
    return 0
}
ENV0=$(session_env) || { echo "cannot read the user manager's environment"; exit 2; }
value_of() { sed -n "s/^$1=//p" <<<"$2"; }
check_env() { # <when>; 1 when one of the three changed
    local now v was is
    [ -z "$ENV_CHANGED" ] || return 1
    now=$(session_env) || { echo "cannot read the user manager's environment ($1)"; ENV_CHANGED=1; return 1; }
    [ "$now" = "$ENV0" ] && return 0
    ENV_CHANGED=1
    echo "STOP: the environment of your systemd user manager changed ($1)."
    for v in WAYLAND_DISPLAY DISPLAY HYPRLAND_INSTANCE_SIGNATURE; do
        was=$(value_of "$v" "$ENV0")
        is=$(value_of "$v" "$now")
        echo "  $v: originally ${was:-(unset)}, now ${is:-(unset)}"
        [ "$was" = "$is" ] && continue
        if [ -n "$was" ]; then echo "    restore: systemctl --user set-environment $v=$was"; else echo "    restore: systemctl --user unset-environment $v"; fi
    done
    return 1
}
cleanup() {
    local rc=$?
    stop_unit "$SUNIT"
    nested_stop
    if [ -n "$ENV_CHANGED" ] || ! check_env "at the end"; then rc=6; fi
    exit "$rc"
}
trap cleanup EXIT
trap 'exit 4' INT TERM HUP
trap '' PIPE

hc() { timeout 10 "$HYPR/bin/hyprctl" -i "$SIG" "$@"; }
unit_pid() { timeout 10 systemctl --user show "$1" -p MainPID --value 2>/dev/null; }
nested_alive() { [ -n "$HPID" ] && [ "$(unit_pid "$HUNIT")" = "$HPID" ] && hc version >/dev/null 2>&1; }
outputs_sized() { hc -j monitors 2>/dev/null | jq -e --arg m "$MON" 'any(.[]; .name == $m) and length >= 2 and all(.[]; .width > 0 and .height > 0)' >/dev/null 2>&1; }
# No two outputs share a pixel, and none starts left of or above the origin (the pointer's coordinates).
outputs_apart() {
    jq -e '[.[] | {x, y, w: (.width / .scale), h: (.height / .scale)}] as $m
        | all($m[]; .x >= 0 and .y >= 0)
        and ([range($m | length) as $i | range($i + 1; $m | length) as $j | $m[$i] as $a | $m[$j] as $b
            | select($a.x < $b.x + $b.w and $b.x < $a.x + $a.w and $a.y < $b.y + $b.h and $b.y < $a.y + $a.h)] | length == 0)' \
        "$1" >/dev/null 2>&1
}
# Positive evidence, from the instance and from its log, that it opened no seat.
confirm_no_seat() {
    local info lines
    info=$(hc systeminfo 2>/dev/null | grep -m1 '^Backend:')
    lines=$(grep -hE 'libseat: failed to open a seat|Failed to open a session' "$(instance_log).log" "$XDG_RUNTIME_DIR/hypr/$SIG/hyprland.log" 2>/dev/null | head -2)
    [ "$info" = "Backend: sessionless" ] && [ -n "$lines" ] && { echo "  instance $INST: $info; log: $(head -1 <<<"$lines" | cut -c1-100)"; return 0; }
    echo "STOP: no confirmation that the nested Hyprland $VER opened no seat: '${info:-no Backend line}', ${lines:+the log says it failed to open one}${lines:-the log does not say it failed to open one}."
    return 1
}

nested_start() {
    local i inst=""
    check_env "before starting a nested instance" || exit 6
    INST=$((INST + 1))
    timeout 20 systemd-run --user --quiet --collect --unit="$HUNIT" \
        --property=RuntimeMaxSec="$LIMIT" --property=TimeoutStopSec=5 \
        --property="UnsetEnvironment=HYPRLAND_INSTANCE_SIGNATURE DISPLAY" \
        --property="StandardOutput=append:$(instance_log).log" --property="StandardError=append:$(instance_log).log" \
        --setenv=HOME="$OUT/home" --setenv=XDG_CONFIG_HOME="$OUT/home/.config" --setenv=XDG_CACHE_HOME="$OUT/cache" \
        --setenv=WAYLAND_DISPLAY="$HOST_SOCK" --setenv=HYPRLAND_NO_SD_VARS=1 --setenv=HYPRLAND_NO_SD_NOTIFY=1 \
        --setenv=DBUS_SESSION_BUS_ADDRESS="unix:path=$OUT/no-bus" \
        --setenv=LIBSEAT_BACKEND=seatd --setenv=SEATD_SOCK="$OUT/no-seatd.sock" \
        -- "$HYPR/bin/Hyprland" -c "$OUT/hyprland.lua" || { echo "cannot start the nested unit"; exit 2; }
    HPID=$(unit_pid "$HUNIT")
    for i in $(seq 1 100); do
        inst=$(timeout 10 "$HYPR/bin/hyprctl" instances -j 2>/dev/null | jq -c --argjson p "${HPID:-0}" '.[] | select(.pid == $p)' 2>/dev/null)
        [ -n "$inst" ] && break
        sleepms 100
    done
    [ -n "$inst" ] || { echo "STOP: the nested Hyprland $VER did not start: see $(instance_log).log"; exit 5; }
    SIG=$(jq -r .instance <<<"$inst")
    SOCK=$(jq -r .wl_socket <<<"$inst")
    [ "$SIG" != "$HOST_SIG" ] && [ "$XDG_RUNTIME_DIR/$SOCK" != "$HOST_SOCK" ] || { echo "that is the session's Hyprland: stop"; SIG=""; exit 2; }
    for i in $(seq 1 50); do hc version >/dev/null 2>&1 && break; sleepms 100; done
    sleepms 1000 # an import into the user manager runs at start, on its own
    check_env "after starting the nested instance $INST" || exit 6
    confirm_no_seat || exit 5
    hc output create headless "$MON" >/dev/null
    for i in $(seq 1 50); do outputs_sized && break; sleepms 100; done
    hc -j monitors all >"$OUT/monitors-$VER.json" 2>&1
    if ! outputs_sized; then
        echo "STOP: an output of the nested Hyprland $VER has no size; nothing more is tested."
        jq -r '.[] | "  \(.name) \(.width)x\(.height) disabled=\(.disabled)"' "$OUT/monitors-$VER.json" 2>/dev/null
        echo "  logs: $(instance_log).log and $(instance_log)-runtime.log"
        exit 5
    fi
    if ! outputs_apart "$OUT/monitors-$VER.json"; then
        echo "STOP: the outputs of the nested Hyprland $VER overlap or start before the origin; nothing more is tested."
        jq -r '.[] | "  \(.name) \(.width)x\(.height) at \(.x),\(.y) scale \(.scale)"' "$OUT/monitors-$VER.json"
        exit 5
    fi
    read -r MX MY < <(jq -r --arg m "$MON" '.[] | select(.name == $m) | "\(.x) \(.y)"' "$OUT/monitors-$VER.json")
    read -r LW LH < <(jq -r '"\([.[] | .x + .width] | max) \([.[] | .y + .height] | max)"' "$OUT/monitors-$VER.json")
    coproc PTR { exec timeout "$LIMIT" python3 "$ROOT/tests/pointer.py" "$XDG_RUNTIME_DIR/$SOCK" "$LW" "$LH"; }
    PTRJOB=${PTR_PID:-}
    [ -n "${PTR[0]:-}" ] && [ -n "${PTR[1]:-}" ] || { echo "the virtual pointer of $VER died at once"; exit 5; }
    exec {PIN}<&"${PTR[0]}" {POUT}>&"${PTR[1]}"
    local ready=""
    read -r -t 5 ready <&"$PIN"
    [ "$ready" = ready ] || { echo "no virtual pointer on $VER"; exit 5; }
}
move() {
    local r
    [[ $1 =~ ^[0-9]+$ && $2 =~ ^[0-9]+$ ]] || { echo "  bad pointer target: '$1' '$2'"; return 1; }
    [ -n "$PIN" ] && [ -n "$POUT" ] || return 1
    echo "$1 $2" >&"$POUT" 2>/dev/null && read -r -t 5 r <&"$PIN"
}

# ---- the shell under test ---------------------------------------------------------------------------------------
mkdir -p "$OUT/home" "$OUT/cfg/alkshell" "$OUT/state" "$OUT/cache"
cp --no-preserve=mode "$HERE/hyprland.lua" "$OUT/hyprland.lua"
cp -r --no-preserve=mode "$ROOT/shell" "$OUT/shell"
python3 -I - "$OUT/shell/shell.qml" "$ROOT/tests/n3/harness.qml" <<'PY'
import sys
shell, harness = sys.argv[1:3]
s = open(shell).read()
s = s.replace("import Quickshell\n", "import Quickshell\nimport Quickshell.Io\n", 1)
s = s.replace('import "theme"\n', 'import "theme"\nimport "modules/Format.js" as Format\n', 1)
i = s.rindex("}")
open(shell, "w").write(s[:i].rstrip("\n") + "\n" + open(harness).read() + "}\n")
PY
echo '{"version":1,"monitors":{"default":{"modules":{"left":["workspaces"],"center":["time","date"],"right":[]}}}}' >"$OUT/cfg/alkshell/config.json"
TZ_DIR=$(systemctl --user show-environment | sed -n 's/^TZDIR=//p')

ipc() { LC_ALL=C.UTF-8 timeout 10 "$QS/bin/quickshell" ipc --pid "$(unit_pid "$SUNIT")" call "$@" 2>/dev/null; }
bar_up() { local i; for i in $(seq 1 100); do ipc shell status | jq -e --arg m "$MON" 'any(.bars[]; .screen == $m and (.blocks | length) > 0)' >/dev/null 2>&1 && return 0; sleepms 100; done; return 1; }
unit_start() {
    timeout 20 systemd-run --user --quiet --collect --unit="$SUNIT" \
        --property=RuntimeMaxSec="$LIMIT" --property=TimeoutStopSec=10 \
        --property="ExecStop=$QS/bin/quickshell kill --pid \$MAINPID" \
        --property="UnsetEnvironment=QT_QPA_PLATFORMTHEME QML2_IMPORT_PATH QT_PLUGIN_PATH" \
        --property="StandardOutput=append:$OUT/shell-$VER.log" --property="StandardError=append:$OUT/shell-$VER.log" \
        --setenv=PATH="$ROOT/tests/stubs:$PATH" --setenv=HOME="$OUT/home" --setenv=XDG_CONFIG_HOME="$OUT/cfg" \
        --setenv=XDG_STATE_HOME="$OUT/state" --setenv=XDG_CACHE_HOME="$OUT/cache" \
        --setenv=WAYLAND_DISPLAY="$XDG_RUNTIME_DIR/$SOCK" --setenv=HYPRLAND_INSTANCE_SIGNATURE="$SIG" \
        --setenv=QT_QPA_PLATFORM=wayland --setenv=QT_QUICK_BACKEND=software --setenv=QS_DISABLE_CRASH_HANDLER=1 \
        --setenv=ALKSHELL_DEBUG=1 --setenv=TZDIR="$TZ_DIR" \
        --setenv=DBUS_SESSION_BUS_ADDRESS="unix:path=$OUT/no-bus" --setenv=DBUS_SYSTEM_BUS_ADDRESS="unix:path=$OUT/no-bus" \
        -- "$QS/bin/quickshell" --no-color -p "$OUT/shell"
}
# Centre of block $1 in layout coordinates.
centre() { ipc shell status | jq -r --arg m "$MON" --arg id "$1" --argjson ox "$MX" --argjson oy "$MY" \
    '.bars[] | select(.screen == $m) | .blocks[] | select(.id == $id) | "\(.x + .width / 2 + $ox | floor) \(.y + .height / 2 + $oy | floor)"'; }

prepare() { # <case>; 0 only when the state under test is confirmed
    local x="" y="" i
    move $((MX + 5)) $((MY + 600)) || return 1
    if [ "$1" = tooltip ]; then
        read -r x y <<<"$(centre time)"
        [ -n "$x" ] && move $((x - 1)) "$y" && move "$x" "$y" || return 1
        for i in $(seq 1 40); do ipc harness state time "$MON" | jq -e '.shown == true and .mapped == true' >/dev/null 2>&1 && return 0; sleepms 50; done
        return 1
    fi
    read -r x y <<<"$(centre date)"
    ipc popout open date "$MON" | jq -e '.ok == true' >/dev/null 2>&1 || return 1
    sleepms 600
    [ -n "$x" ] && move "$x" $((y + 80)) && move "$x" $((y + 81)) || return 1
    sleepms 300
    ipc shell status | jq -e '.popout.grab.active == true' >/dev/null 2>&1
}

run_one() { # <case> <action> <n>
    local kase=$1 action=$2 res=ok before i
    nested_alive || { nested_stop; check_env "after stopping the nested instance $INST" || exit 6; nested_start; }
    local nested=$HPID
    unit_start || res=setup
    [ "$res" = ok ] && { bar_up || res=setup; }
    [ "$res" = ok ] && { prepare "$kase" || res=setup; }
    if [ "$res" = ok ]; then
        before=$(unit_pid "$SUNIT")
        if [ -n "$SELFTEST" ] && [ "$kase" = tooltip ]; then
            echo "  self-test: SIGSEGV to the nested unit $HUNIT (pid $HPID)"
            timeout 20 systemctl --user kill --kill-whom=main --signal=SIGSEGV "$HUNIT"
            for i in $(seq 1 100); do nested_alive || break; sleepms 100; done
        fi
        case $action in
            stop) timeout 40 systemctl --user stop "$SUNIT" ;;
            restart)
                timeout 40 systemctl --user restart "$SUNIT"
                if nested_alive; then
                    { bar_up && [ "$(unit_pid "$SUNIT")" != "$before" ]; } || res=norestart
                fi
                ;;
            sigterm) timeout 20 systemctl --user kill --kill-whom=main --signal=SIGTERM "$SUNIT" ;;
        esac
        sleepms 1500
        nested_alive || res=crash
    fi
    save_log
    stop_unit "$SUNIT"
    sleepms 300
    nested_alive || { [ "$res" = ok ] && res=crash-on-cleanup; }
    printf '  %s %s %s #%s %s\n' "$VER" "$kase" "$action" "$3" "$res"
    printf '%s\t%s\t%s\t%s\t%s\n' "$VER" "$kase" "$action" "$res" "$nested" >>"$OUT/results.tsv"
}

run_version() { # <version> <hyprland> <quickshell>
    VER=$1 HYPR=$2 QS=$3
    local t0 kase action n d
    t0=$(date '+%Y-%m-%d %H:%M:%S')
    echo "== Hyprland $VER, $("$QS/bin/quickshell" --version)"
    nested_start # the size check of the outputs happens here, before any test
    for kase in tooltip popout; do
        for action in $ACTIONS; do
            for n in $(seq 1 "$REPS"); do run_one "$kase" "$action" "$n"; done
        done
    done
    nested_stop
    check_env "after the last nested instance of $VER" || exit 6
    echo "core dumps of Hyprland since $t0 (your session's would show here too):"
    d=$(coredumpctl list --since "$t0" --no-pager 2>/dev/null | grep -i hyprland || true)
    [ -n "$d" ] && echo "$d" | cut -c1-160 || echo "  none"
}

: >"$OUT/results.tsv"
ACTIONS="stop restart sigterm"
[ -n "$SELFTEST" ] && ACTIONS=stop
run_version 0.55.4 "$H55" "$Q55"
if [ -n "$SELFTEST" ]; then
    # One line per case: version, case, action, result, PID of the nested instance it ran on.
    if awk -F'\t' 'NR == 1 { a = ($2 == "tooltip" && $4 == "crash"); p = $5 }
                   NR == 2 { b = ($2 == "popout" && ($4 == "ok" || $4 ~ /^crash/) && $5 != p) }
                   END { exit !(NR == 2 && a && b) }' "$OUT/results.tsv"; then
        echo "SELF-TEST PASSED: the crash was recorded, a new instance started and the next case ran: $(awk -F'\t' 'NR == 2 { print $4 }' "$OUT/results.tsv")."
        exit 20
    fi
    echo "SELF-TEST FAILED:"
    cat "$OUT/results.tsv"
    exit 21
fi
run_version 0.57.2 "$H57" "$Q57"

echo
echo "RESULTS"
awk -F'\t' '{ k = $1 " " $2 " " $3; n[k]++; r[k " " $4]++; if (!(k in seen)) { seen[k] = 1; order[++m] = k } res[$4] = 1 }
    END { for (i = 1; i <= m; i++) { k = order[i]; printf "  %-26s runs %d", k, n[k];
        for (v in res) if (r[k " " v]) printf "  %s %d", v, r[k " " v]; print "" } }' "$OUT/results.tsv"
echo "crash reports of the nested instances:"
r=$(find "$OUT/cache" "$OUT/home" -name 'hyprlandCrashReport*' 2>/dev/null)
[ -n "$r" ] && echo "$r" || echo "  none"

count() { awk -F'\t' -v v="$1" -v re="$2" '$1 == v && $4 ~ re' "$OUT/results.tsv" | wc -l; }
if [ "$(count 0.57.2 '^crash')" -gt 0 ]; then echo "VERDICT: 0.57.2 crashed."; exit 11; fi
if [ "$(count 0.55.4 '^crash')" -eq 0 ]; then echo "VERDICT: not conclusive, 0.55.4 did not crash either."; exit 12; fi
if [ "$(count 0.57.2 '^ok$')" -ne $((REPS * 6)) ]; then echo "VERDICT: not conclusive, some 0.57.2 runs did not reach the state under test."; exit 12; fi
echo "VERDICT: 0.55.4 crashed and 0.57.2 passed every run."
echo "  tooltip cases that crashed on 0.55.4: $(awk -F'\t' '$1 == "0.55.4" && $2 == "tooltip" && $4 ~ /^crash/' "$OUT/results.tsv" | wc -l)"
exit 10
