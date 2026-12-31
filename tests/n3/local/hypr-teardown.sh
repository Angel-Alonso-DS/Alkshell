#!/usr/bin/env bash
# Tooltip and bar teardown in the real Hyprland session — run it yourself, once per machine (~15 min).
#
#   hypr-teardown.sh [commit ...]      default: a9745ee (the fix) and eb25d9f (before it, the contrast)
#   REPS=10 OUT=/tmp/x hypr-teardown.sh
#
# Why: with the tooltip always mapped, destroying a bar made Quickshell 0.3.0 crash (SIGSEGV in
# QGuiApplicationPrivate::processExposeEvent, from PopupAnchor::onWindowDestroyed). Sway headless does not
# show it. This runs a test instance of its own (`quickshell -p`, a copy of shell/ at each commit, with the
# `harness` IPC target and QS_DISABLE_CRASH_HANDLER=1, as the unit) against a simulated monitor
# (`hyprctl output create headless` / `remove`), with the tooltip hidden and shown (forced by IPC: the cursor
# is not moved):
#   a) quickshell kill of the instance, a monitor present
#   b) the monitor is removed: same PID, `shell status` answers
#   c) the monitor is removed and quickshell kill follows at once
# Each run records the exit code (a crash would be 139) and, afterwards, looks for new core dumps
# (coredumpctl and Quickshell's crash directory) since the start.
# The unit, Waybar and Hyprland's configuration are not touched. The test instance has its own HOME, config
# and state under $OUT, no session or system bus, and a config.json that makes the bar of the real monitors
# "auto" (hidden, no reserved space) and puts the bars of the headless monitor "always". The only things it
# stops are its own instances (quickshell kill; by PID if one hangs) and the processes they started; the
# list of PIDs is printed at the end. The headless monitor is always removed on exit.
set -u
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
ROOT=$(cd "$HERE/../../.." && pwd)
OUT=${OUT:-/tmp/alkshell-n3-teardown-$(hostname)}
REPS=${REPS:-10}
MON=alk-test
COMMITS=("$@")
[ ${#COMMITS[@]} -gt 0 ] || COMMITS=(a9745ee eb25d9f)
for t in hyprctl jq python3 git coredumpctl; do command -v "$t" >/dev/null || { echo "$t not found" >&2; exit 2; }; done
hyprctl version >/dev/null 2>&1 || { echo "no running Hyprland" >&2; exit 2; }
hyprctl -j monitors | jq -e --arg m "$MON" 'any(.[]; .name == $m)' >/dev/null && { echo "a monitor called $MON exists already" >&2; exit 2; }
QS=${QUICKSHELL:-$(nix build --inputs-from "$ROOT" nixpkgs#quickshell --no-link --print-out-paths)/bin/quickshell} || exit 2
rm -rf "$OUT"
mkdir -p "$OUT"
exec > >(tee "$OUT/teardown.log") 2>&1

KILLED=()      # PIDs this script ended itself (not by quickshell kill)
STARTED=()     # every test instance it started
PID=""
sleepms() { python3 -I -c "import time,sys; time.sleep(int(sys.argv[1])/1000)" "$1"; }
descendants() { local k; for k in $(awk -v p="$1" '$4 == p { print $1 }' /proc/[0-9]*/stat 2>/dev/null); do echo "$k"; descendants "$k"; done; }
# Only PIDs of this script's instances (and what they started).
kill_tree() {
    local kids
    kids=$(descendants "$1")
    kill "$1" 2>/dev/null && KILLED+=("$1")
    local k
    for k in $kids; do kill "$k" 2>/dev/null && KILLED+=("$k"); done
    return 0
}
mon_exists() { hyprctl -j monitors | jq -e --arg m "$MON" 'any(.[]; .name == $m)' >/dev/null; }
mon_remove() { mon_exists && hyprctl output remove "$MON" >/dev/null; return 0; }
cleanup() {
    [ -n "$PID" ] && kill -0 "$PID" 2>/dev/null && kill_tree "$PID"
    mon_remove
    sleepms 500
    mon_exists && echo "WARNING: the monitor $MON is still there"
}
trap cleanup EXIT

# ---- the test configuration and the copies of shell/ ---------------------------------------------------------
mkdir -p "$OUT/cfg/alkshell" "$OUT/home" "$OUT/state" "$OUT/cache"
real=$(hyprctl -j monitors | jq '[.[].name | {(.): {visibility: "auto"}}] | add')
jq -n --argjson real "$real" '{version: 1, monitors: ({default: {visibility: "always", modules: {left: ["workspaces"], center: ["time", "date"], right: []}}} + $real)}' >"$OUT/cfg/alkshell/config.json"
mkshell() { # <commit>: a copy of shell/ at that commit plus the harness target; prints its path
    local d=$OUT/tree-$1
    mkdir -p "$d"
    git -C "$ROOT" archive "$1" shell | tar -x -C "$d"
    git -C "$ROOT" show "$1:tests/n3/harness.qml" >"$d/harness.qml"
    chmod -R u+w "$d"
    python3 - "$d/shell" "$d/harness.qml" <<'PY'
import sys
shell, harness = sys.argv[1:3]
s = open(shell + "/shell.qml").read()
s = s.replace("import Quickshell\n", "import Quickshell\nimport Quickshell.Io\n", 1)
s = s.replace('import "theme"\n', 'import "theme"\nimport "modules/Format.js" as Format\n', 1)
i = s.rindex("}")
s = s[:i].rstrip("\n") + "\n" + open(harness).read() + "}\n"
open(shell + "/shell.qml", "w").write(s)
PY
    echo "$d/shell"
}

# ---- one instance -------------------------------------------------------------------------------------------
ipc() { XDG_RUNTIME_DIR=/run/user/1000 "$QS" ipc --pid "$PID" call "$@"; }
status_ok() { ipc shell status 2>/dev/null | jq -e '.bars | length >= 0' >/dev/null 2>&1; }
bar_screens() { ipc shell status 2>/dev/null | jq -r '[.bars[].screen] | join(",")' 2>/dev/null; }
wait_bars() { local i; for i in $(seq 1 100); do ipc shell status 2>/dev/null | jq -e --arg m "$MON" 'any(.bars[]; .screen == $m)' >/dev/null 2>&1 && return 0; sleepms 100; done; return 1; }
start_instance() { # <shell dir>
    env -i PATH="$ROOT/tests/stubs:$PATH" HOME="$OUT/home" XDG_CONFIG_HOME="$OUT/cfg" XDG_STATE_HOME="$OUT/state" \
        XDG_CACHE_HOME="$OUT/cache" XDG_RUNTIME_DIR=/run/user/1000 XDG_DATA_DIRS="${XDG_DATA_DIRS:-}" \
        WAYLAND_DISPLAY="${WAYLAND_DISPLAY:-wayland-1}" HYPRLAND_INSTANCE_SIGNATURE="${HYPRLAND_INSTANCE_SIGNATURE:-}" \
        QT_QPA_PLATFORM=wayland QT_QUICK_BACKEND=software ALKSHELL_DEBUG=1 QS_DISABLE_CRASH_HANDLER=1 \
        DBUS_SESSION_BUS_ADDRESS="unix:path=$OUT/no-bus" DBUS_SYSTEM_BUS_ADDRESS="unix:path=$OUT/no-bus" \
        "$QS" --no-color -p "$1" >"$OUT/instance.log" 2>&1 &
    PID=$!
    STARTED+=("$PID")
}
# Waits for the instance to exit (up to 10 s). Sets RC (exit code) and, when it hangs, ends it by PID.
wait_exit() {
    local i
    for i in $(seq 1 100); do kill -0 "$PID" 2>/dev/null || break; sleepms 100; done
    if kill -0 "$PID" 2>/dev/null; then RC=hang; kill_tree "$PID"; wait "$PID" 2>/dev/null; else wait "$PID"; RC=$?; fi
}
qs_kill() { XDG_RUNTIME_DIR=/run/user/1000 "$QS" kill --pid "$PID" >/dev/null 2>&1; }

# One run. Prints a line and appends the result to $OUT/results.tsv.
run_one() { # <commit> <case a|b|c> <tip hidden|shown> <n> <shell dir>
    local commit=$1 kase=$2 tip=$3 n=$4 res=ok note=""
    hyprctl output create headless "$MON" >/dev/null
    sleepms 400
    start_instance "$5"
    if ! wait_bars; then
        res=setup
        note="no bar on $MON ($(bar_screens))"
    else
        if [ "$tip" = shown ]; then
            ipc harness hover time "$MON" >/dev/null
            local i
            for i in $(seq 1 40); do ipc harness state time "$MON" 2>/dev/null | jq -e '.shown == true' >/dev/null 2>&1 && break; sleepms 50; done
            ipc harness state time "$MON" 2>/dev/null | jq -e '.shown == true and .mapped == true' >/dev/null 2>&1 || { res=setup; note="the tooltip did not show"; }
        fi
        local started
        started=$(awk '{print $22}' "/proc/$PID/stat" 2>/dev/null)
        if [ "$res" = ok ]; then
            case $kase in
                a) qs_kill ;;
                b)
                    hyprctl output remove "$MON" >/dev/null
                    sleepms 1500
                    if ! kill -0 "$PID" 2>/dev/null; then
                        res=died
                    elif [ "$(awk '{print $22}' "/proc/$PID/stat" 2>/dev/null)" != "$started" ]; then
                        res=restarted
                    elif ! status_ok; then
                        res=status
                        note="shell status does not answer"
                    fi
                    qs_kill
                    ;;
                c)
                    hyprctl output remove "$MON" >/dev/null
                    qs_kill
                    ;;
            esac
        fi
    fi
    wait_exit
    if [ "$res" = ok ] && [ "$RC" != 0 ]; then res=crash; fi
    mon_remove
    sleepms 300
    printf '  %s %s/%s #%s pid=%s rc=%s %s %s\n' "$commit" "$kase" "$tip" "$n" "$PID" "$RC" "$res" "$note"
    printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$commit" "$kase" "$tip" "$res" "$RC" "$PID" >>"$OUT/results.tsv"
}

# ---- 0. the simulated monitor works ---------------------------------------------------------------------------
echo "hyprctl output create/remove on $(hyprctl version | head -1)"
hyprctl output create headless "$MON" | grep -qx ok && mon_exists || { echo "  hyprctl output create headless does not work: stop"; exit 1; }
hyprctl output remove "$MON" | grep -qx ok && sleepms 400 && ! mon_exists || { echo "  hyprctl output remove does not work: stop"; exit 1; }
echo "  create and remove work"

T0=$(date '+%Y-%m-%d %H:%M:%S')
CRASHDIRS=("$HOME/.cache/quickshell/crashes" "$OUT/cache/quickshell/crashes")
: >"$OUT/results.tsv"
for c in "${COMMITS[@]}"; do
    git -C "$ROOT" rev-parse --verify -q "$c^{commit}" >/dev/null || { echo "unknown commit $c"; exit 2; }
done
for c in "${COMMITS[@]}"; do
    dir=$(mkshell "$c")
    echo "== $c ($(git -C "$ROOT" log -1 --format=%s "$c" | cut -c1-70))"
    for kase in a b c; do
        # The contrast commit is run on a and b with the tooltip shown only (c is the same teardown).
        [ "$c" != "${COMMITS[0]}" ] && [ "$kase" = c ] && continue
        for tip in hidden shown; do
            [ "$c" != "${COMMITS[0]}" ] && [ "$tip" = hidden ] && continue
            for n in $(seq 1 "$REPS"); do run_one "$c" "$kase" "$tip" "$n" "$dir"; done
        done
    done
done

# ---- report -------------------------------------------------------------------------------------------------
sleepms 4000
echo
echo "RESULTS (runs / ok / crash (rc != 0) / status not answering / other)"
printf '%-9s %-5s %-7s %5s %4s %6s %7s %6s\n' commit case tooltip runs ok crash status other
awk -F'\t' '{ k = $1 "\t" $2 "\t" $3; n[k]++; r[k, $4]++ ; if (!(k in seen)) { seen[k] = 1; order[++m] = k } }
    END { for (i = 1; i <= m; i++) { k = order[i]; split(k, p, "\t");
        other = n[k] - r[k, "ok"] - r[k, "crash"] - r[k, "status"];
        printf "%-9s %-5s %-7s %5d %4d %6d %7d %6d\n", p[1], p[2], p[3], n[k], r[k, "ok"], r[k, "crash"], r[k, "status"], other } }' "$OUT/results.tsv"
echo
echo "exit codes other than 0: $(awk -F'\t' '$5 != 0 { c[$5]++ } END { for (k in c) printf "%s x%d  ", k, c[k]; print "" }' "$OUT/results.tsv")"
echo "NEW CORE DUMPS since $T0 (coredumpctl, Quickshell):"
d=$(coredumpctl list --since "$T0" --no-pager 2>/dev/null | grep -i quickshell || true)
[ -n "$d" ] && echo "$d" | cut -c1-140 || echo "  none"
echo "NEW FILES in Quickshell's crash directories:"
f=$(find "${CRASHDIRS[@]}" -newermt "$T0" 2>/dev/null | head -20)
[ -n "$f" ] && echo "$f" || echo "  none"
echo "monitor $MON: $(mon_exists && echo STILL PRESENT || echo removed)"
echo "test instances started (ended by quickshell kill unless listed below): ${STARTED[*]:-none}"
echo "PIDs ended by this script with a signal: ${KILLED[*]:-none}"
echo "log: $OUT/teardown.log, per-run results: $OUT/results.tsv"
# Fails when any run is not "ok", or when nothing ran.
awk -F'\t' '$4 != "ok" { bad = 1 } END { exit bad || !NR }' "$OUT/results.tsv"
