#!/usr/bin/env bash
# Shared by tests/n1a/run.sh and tests/n1b/run.sh. The caller sets HERE (its own directory)
# before sourcing this file.
ROOT=$(cd "$HERE/../.." && pwd)
FIX=$HERE/fixtures
# Overlay copied over a throwaway copy of shell/ for `harness` instances.
: "${HARNESS_DIR:=$HERE/harness}"
# The instances never reach the real system bus: without DBUS_SYSTEM_BUS_ADDRESS they get a bus
# address that does not exist (no power-profiles-daemon; a test cannot change the host's policy).
# Directory with stub programs put first in the instances' PATH, and extra `VAR=value` pairs.
: "${STUB_BIN:=}"
EXTRA_ENV=()
: "${SHELL_DIR:=$ROOT/shell}"
if [ -z "${QUICKSHELL:-}" ]; then
    QUICKSHELL=$(nix build --inputs-from "$ROOT" nixpkgs#quickshell --no-link --print-out-paths)/bin/quickshell || exit 2
fi
QT_QPA_PLATFORM=${N1A_QPA_PLATFORM:-offscreen}

# Compositor mode: COMPOSITOR=sway runs the instances on a headless sway (wlroots with the
# pixman renderer), so the real bars exist. Needs SWAY (sway-unwrapped: pkgs.sway wraps
# dbus-run-session and fails without dbus-daemon), GRIM and, optionally, FONTCONFIG_FILE for the
# test font. Without it the instances use the offscreen platform and no bar can be created.
: "${COMPOSITOR:=}"
: "${SWAY:=}"
: "${GRIM:=}"
: "${FONTCONFIG_FILE:=}"
WAYLAND_SOCK=

WORK=$(mktemp -d "${TMPDIR:-/tmp}/alkshell-test.XXXXXX")
PIDS=()
cleanup() {
    for p in "${PIDS[@]}"; do kill_tree "$p"; done
    chmod -R u+w "$WORK" 2>/dev/null
    rm -rf "$WORK"
}
trap cleanup EXIT

# Starts the headless sway once (compositor mode only). Sets WAYLAND_SOCK and SWAY_RUN.
start_sway() {
    [ "$COMPOSITOR" = sway ] || return 0
    [ -z "$WAYLAND_SOCK" ] || return 0
    SWAY_RUN=$WORK/swayrun
    mkdir -p -m 700 "$SWAY_RUN" "$WORK/swayhome"
    echo "output HEADLESS-1 mode 1280x720" >"$WORK/sway.cfg"
    env -i PATH="$PATH" HOME="$WORK/swayhome" XDG_RUNTIME_DIR="$SWAY_RUN" XDG_CACHE_HOME="$WORK/swayhome" \
        ${FONTCONFIG_FILE:+FONTCONFIG_FILE="$FONTCONFIG_FILE"} \
        WLR_BACKENDS=headless WLR_RENDERER=pixman WLR_LIBINPUT_NO_DEVICES=1 \
        "$SWAY" -c "$WORK/sway.cfg" >"$WORK/sway.log" 2>&1 &
    PIDS+=("$!")
    local i
    for i in $(seq 1 100); do
        [ -S "$SWAY_RUN/wayland-1" ] && { WAYLAND_SOCK=$SWAY_RUN/wayland-1; return 0; }
        sleep 0.1
    done
    echo "sway did not start in 10 s" >&2
    tail -5 "$WORK/sway.log" >&2
    return 1
}
# Captures the headless output as PPM into $1.
grab() { WAYLAND_DISPLAY=$WAYLAND_SOCK "$GRIM" -t ppm "$1"; }

# The sandbox runs in the C locale, where the Quickshell CLI prints a locale warning on stdout, before
# its answer (seen with Quickshell 0.3.2 and Qt 6.12). Instances start with `env -i` and do not inherit it.
export LC_ALL=C.UTF-8

PASS=0
FAIL=0
ok() { PASS=$((PASS + 1)); echo "  ok   $1"; }
bad() {
    FAIL=$((FAIL + 1))
    echo "  FAIL $1"
    shift
    for l in "$@"; do echo "       $l"; done
    # Context for the failure: the instance log tail and the state directory.
    if [ -n "${LOG:-}" ] && [ -f "$LOG" ]; then
        echo "       --- log tail ($LOG)"
        sed 's/\x1b\[[0-9;]*m//g' "$LOG" | tail -n 8 | sed 's/^/       | /'
        echo "       --- state dir: $(ls -la "$(dirname "$STATE")" 2>&1 | tr '\n' ';')"
    fi
}

# check <description> <jq filter> <json>: passes when the filter is true for the document.
check() {
    if jq -e "$2" <<<"$3" >/dev/null 2>&1; then ok "$1"; else bad "$1" "filter: $2" "input:  $(head -c 600 <<<"$3")"; fi
}
# expect <description> <condition command...>
expect() {
    local d=$1
    shift
    if "$@" >/dev/null 2>&1; then ok "$d"; else bad "$d" "command: $*"; fi
}

# ---------------------------------------------------------------- instances
# start <name> <config fixture|-> <state fixture|-> [harness]
# Sets: W (instance dir), PID, LOG, CFG (config.json path), STATE (state.json path).
start() {
    local name=$1 cfg=$2 state=$3 mode=${4:-}
    W=$WORK/$name
    mkdir -p "$W"/{home,cache,run,data/applications,config/alkshell,state/alkshell}
    chmod 700 "$W/run"
    CFG=$W/config/alkshell/config.json
    STATE=$W/state/alkshell/state.json
    LOG=$W/log
    if [ "${cfg#link:}" != "$cfg" ]; then
        # Read-only store file behind a symlink, as Home Manager generates it.
        mkdir -p "$W/store"
        cp "$FIX/${cfg#link:}" "$W/store/config.json"
        chmod 444 "$W/store/config.json"
        chmod 555 "$W/store"
        ln -s "$W/store/config.json" "$CFG"
    elif [ "$cfg" != - ]; then
        case $cfg in /*) cp --no-preserve=mode "$cfg" "$CFG" ;; *) cp --no-preserve=mode "$FIX/$cfg" "$CFG" ;; esac
    fi
    # Desktop entries for the instance (tests that launch applications).
    if [ -d "$FIX/desktop" ]; then cp --no-preserve=mode "$FIX"/desktop/*.desktop "$W/data/applications/" 2>/dev/null; fi
    if [ "$state" != - ]; then
        case $state in /*) cp --no-preserve=mode "$state" "$STATE" ;; *) cp --no-preserve=mode "$FIX/$state" "$STATE" ;; esac
    fi
    start_sway || return 1
    local platform=$QT_QPA_PLATFORM
    local -a compositor=()
    if [ "$COMPOSITOR" = sway ]; then
        platform=wayland
        compositor=(WAYLAND_DISPLAY="$WAYLAND_SOCK" QT_QUICK_BACKEND=software ${FONTCONFIG_FILE:+FONTCONFIG_FILE="$FONTCONFIG_FILE"})
    fi
    local -a envv=(env -i PATH="${STUB_BIN:+$STUB_BIN:}$ROOT/tests/stubs:$PATH" HOME="$W/home" XDG_CONFIG_HOME="$W/config"
        XDG_STATE_HOME="$W/state" XDG_CACHE_HOME="$W/cache" XDG_RUNTIME_DIR="$W/run"
        XDG_DATA_DIRS="$W/data" QT_QPA_PLATFORM="$platform" ALKSHELL_DEBUG=1 "${compositor[@]}"
        DBUS_SYSTEM_BUS_ADDRESS="${DBUS_SYSTEM_BUS_ADDRESS:-unix:path=$W/no-system-bus}" "${EXTRA_ENV[@]}")
    if [ "$mode" = harness ]; then
        mkdir -p "$W/shell"
        cp -r "$SHELL_DIR/." "$W/shell/"
        chmod -R u+w "$W/shell"
        cp -r "$HARNESS_DIR/." "$W/shell/"
        chmod -R u+w "$W/shell"
        "${envv[@]}" "$QUICKSHELL" --no-color -p "$W/shell" >"$LOG" 2>&1 &
    else
        "${envv[@]}" "$QUICKSHELL" --no-color -p "$SHELL_DIR" >"$LOG" 2>&1 &
    fi
    PID=$!
    PIDS+=("$PID")
    RUNTIME=$W/run
    local i
    # Ready when IPC answers and, with a compositor and the real shell, the bar exists
    # (polled, up to 15 s).
    local want='.ok == true'
    if [ "$COMPOSITOR" = sway ] && [ "$mode" != harness ]; then want='.ok == true and (.bars | length) > 0'; fi
    for i in $(seq 1 150); do
        if ipc shell status 2>/dev/null | jq -e "$want" >/dev/null 2>&1; then return 0; fi
        sleep 0.1
    done
    bad "instance $name was not ready in 15 s" "$(tail -5 "$LOG")"
    return 1
}
ipc() { XDG_RUNTIME_DIR=$RUNTIME "$QUICKSHELL" ipc --pid "$PID" call "$@"; }
# Children of `$1`, all levels (a signal runs no QML: what the shell started would outlive it).
descendants() {
    local kid
    for kid in $(awk -v p="$1" '$4 == p { print $1 }' /proc/[0-9]*/stat 2>/dev/null); do
        echo "$kid"
        descendants "$kid"
    done
}
# Ends `$1` and everything it started.
kill_tree() {
    local kids
    kids=$(descendants "$1")
    kill "$1" 2>/dev/null
    # shellcheck disable=SC2086
    [ -n "$kids" ] && kill $kids 2>/dev/null
    return 0
}
stop() { kill_tree "$PID"; wait "$PID" 2>/dev/null; }
alive() { kill -0 "$PID" 2>/dev/null; }
status() { ipc shell status; }
# `shell errors` without the warning the `power` module leaves when the environment has no
# power-profiles-daemon (FR-MENU-11), which is every instance here unless a test starts a mock
# one. The tests that cover that warning use `errors_raw`.
# The per-opening warning "the focus grab is not active 300 ms after opening" is expected under sway
# (no hyprland_focus_grab_v1): the harness leaves it out of "no warnings"; the product has no code for it.
NO_GRAB_WARN='.log |= map(select((.module == "popout" and (.message | test("focus grab is not active"))) | not))'
# What the bar's default lists leave in an environment without SwayNC, PipeWire or NetworkManager:
# their warnings, taken out of `shell errors`. media.sh, which provides them, uses `errors_raw`.
NO_SERVICES='.errors |= map(select(.code != "capability-missing" or (.module | IN("audio","network","notifications") | not)))
    | .log |= map(select(((.module | IN("module:audio","module:network","module:notifications","adapter:notifications"))
        or (.module == "exec" and (.message | test("swaync-client")))) | not))'
errors_raw() { ipc shell errors | jq -c "$NO_GRAB_WARN"; }
errors() { ipc shell errors | jq -c "$NO_GRAB_WARN | $NO_SERVICES | .errors |= map(select(.code != \"capability-missing\" or .module != \"power\"))"; }
sha() { sha256sum "$1" | cut -d' ' -f1; }
# Waits until `jq -e <filter>` holds for the content of file $1 (up to 5 s).
wait_file() {
    local i
    for i in $(seq 1 50); do
        jq -e "$2" "$1" >/dev/null 2>&1 && return 0
        sleep 0.1
    done
    return 1
}

