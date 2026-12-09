#!/usr/bin/env bash
# N1a automated tests (T): starts separate Alkshell instances with temporary XDG
# directories and compares what `ipc call shell status|errors` and the files report.
#
# Environment:
#   ALKSHELL   the packaged wrapper (bin/alkshell)          default: nix build .#default
#   QUICKSHELL the Quickshell binary, used as IPC client and to run the test harness
#              (`alkshell ipc --pid` is refused: the wrapper fixes QS_CONFIG_PATH)
#   SHELL_DIR  the shell/ tree, for the harness copy          default: ../../shell
#   N1A_QPA_PLATFORM  Qt platform for the test instances; offscreen needs no compositor.
# Needs: bash, coreutils, jq, grep, sed.
set -u

HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
ROOT=$(cd "$HERE/../.." && pwd)
FIX=$HERE/fixtures
: "${SHELL_DIR:=$ROOT/shell}"
if [ -z "${ALKSHELL:-}" ]; then
    ALKSHELL=$(nix build "$ROOT#default" --no-link --print-out-paths)/bin/alkshell || exit 2
fi
if [ -z "${QUICKSHELL:-}" ]; then
    QUICKSHELL=$(nix build --inputs-from "$ROOT" nixpkgs#quickshell --no-link --print-out-paths)/bin/quickshell || exit 2
fi
QT_QPA_PLATFORM=${N1A_QPA_PLATFORM:-offscreen}

WORK=$(mktemp -d "${TMPDIR:-/tmp}/n1a.XXXXXX")
PIDS=()
cleanup() {
    for p in "${PIDS[@]}"; do kill "$p" 2>/dev/null; done
    chmod -R u+w "$WORK" 2>/dev/null
    rm -rf "$WORK"
}
trap cleanup EXIT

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
    mkdir -p "$W"/{home,cache,run,config/alkshell,state/alkshell}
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
        cp --no-preserve=mode "$FIX/$cfg" "$CFG"
    fi
    [ "$state" = - ] || cp --no-preserve=mode "$FIX/$state" "$STATE"
    local -a envv=(env -i PATH="$PATH" HOME="$W/home" XDG_CONFIG_HOME="$W/config"
        XDG_STATE_HOME="$W/state" XDG_CACHE_HOME="$W/cache" XDG_RUNTIME_DIR="$W/run"
        QT_QPA_PLATFORM="$QT_QPA_PLATFORM")
    if [ "$mode" = harness ]; then
        mkdir -p "$W/shell"
        cp -r "$SHELL_DIR/." "$W/shell/"
        chmod -R u+w "$W/shell"
        cp "$HERE/harness/shell.qml" "$W/shell/shell.qml"
        "${envv[@]}" "$QUICKSHELL" --no-color -p "$W/shell" >"$LOG" 2>&1 &
    else
        "${envv[@]}" "$ALKSHELL" --no-color >"$LOG" 2>&1 &
    fi
    PID=$!
    PIDS+=("$PID")
    RUNTIME=$W/run
    local i
    for i in $(seq 1 150); do
        if ipc shell status >/dev/null 2>&1; then return 0; fi
        sleep 0.1
    done
    bad "instance $name did not answer IPC in 15 s" "$(tail -5 "$LOG")"
    return 1
}
ipc() { XDG_RUNTIME_DIR=$RUNTIME "$QUICKSHELL" ipc --pid "$PID" call "$@"; }
stop() { kill "$PID" 2>/dev/null; wait "$PID" 2>/dev/null; }
alive() { kill -0 "$PID" 2>/dev/null; }
status() { ipc shell status; }
errors() { ipc shell errors; }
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

# =========================================================================
echo "FR-CORE-01 / FR-CONF-08: defaults and XDG path"
start no-files - - || exit 1
S=$(status)
check "no files: IPC answers, no modules loaded, balanced profile" '.ok == true and .modules == [] and .profile == "balanced"' "$S"
if [ "$(jq -S .config <<<"$S")" = "$(jq -S . "$FIX/defaults.json")" ]; then ok "no files: effective config equals tests/n1a/fixtures/defaults.json"; else bad "no files: effective config differs from defaults.json" "$(diff <(jq -S .config <<<"$S") <(jq -S . "$FIX/defaults.json"))"; fi
check "no files: errors list is empty" '.errors == []' "$(errors)"
clean_log=$(sed 's/\x1b\[[0-9;]*m//g' "$LOG")
expect "startup log has no ERROR or CRIT line (FR-CORE-01.3)" bash -c '! grep -qE "^ *(ERROR|CRIT|FATAL)" <<<"$0"' "$clean_log"
expect "no Qt/Quickshell message cites an Alkshell QML file (FR-CORE-01.3)" \
    bash -c '! grep -v "Launching config" <<<"$0" | grep -qE "share/alkshell|\.qml"' "$clean_log"
expect "the log carries [module] prefixes" grep -q '\[config\] loaded' <<<"$clean_log"
expect "no state.json is created without changes (FR-CONF-03)" test ! -e "$STATE"
expect "no host-name branches in the QML tree (FR-CONF-08, I)" bash -c '! grep -rniE "hostname" "$0"' "$SHELL_DIR"
stop

echo "FR-CORE-01.1 / FR-CONF-02: value from config.json, regular file"
start valid config-valid.json - || exit 1
H=$(sha "$CFG")
S=$(status)
check "profile comes from config.json" '.profile == "minimal" and .config.profile == "minimal"' "$S"
check "nested value changed, siblings keep defaults (deep merge)" \
    '.config.monitors.default.height == 40 and .config.monitors.default.hideDelay == 1000 and .config.monitors.default.visibility == "always"' "$S"
check "a list replaces the default list (FR-CONF-01)" '.config.exec.terminal == ["foot","-e"] and .config.monitors.default.modules.left == ["launcher","clock"]' "$S"
check "per-connector entry is kept apart from default" '.config.monitors["DP-1"] == {visibility:"auto"}' "$S"
check "power.initial is applied" '.config.power.initial == "performance"' "$S"
check "no issues for a valid file" '.errors == []' "$(errors)"
stop
expect "config.json hash unchanged (FR-CONF-02)" test "$(sha "$CFG")" = "$H"

echo "FR-CONF-02: read-only symlink (as generated by Home Manager)"
start symlink link:config-valid.json - || exit 1
H=$(sha "$W/store/config.json")
check "values read through the symlink" '.config.profile == "minimal" and .config.monitors.default.height == 40' "$(status)"
stop
expect "target hash unchanged and still read-only" test "$(sha "$W/store/config.json")" = "$H" -a ! -w "$W/store/config.json"
chmod 755 "$W/store"

echo "FR-CORE-02 / FR-CONF-06 / NFR-OBS-01: invalid keys"
start invalid config-invalid.json - || exit 1
H=$(sha "$CFG")
S=$(status)
E=$(errors)
check "invalid profile -> default; valid siblings kept" '.config.profile == "balanced" and .config.power.initial == "normal" and .config.monitors.default.hideDelay == 2500' "$S"
check "out-of-range value -> default" '.config.monitors.default.height == 32' "$S"
check "wrong type -> default" '.config.launcher.modes == []' "$S"
check "one warning per invalid key (3)" '[.errors[] | select(.code == "invalid")] | length == 3' "$E"
check "warning names property, layer and applied value" \
    '.errors[] | select(.path == "profile") | .layer == "config" and .file == "config.json" and .rejected == "nope" and .applied == "balanced" and .appliedFrom == "defaults" and (.message | contains("profile") and contains("config.json") and contains("\"balanced\""))' "$E"
check "the same fields for a nested key" \
    '.errors[] | select(.path == "monitors.default.height") | .rejected == 5 and .applied == 32' "$E"
alive && ok "process stays alive (same PID $PID)" || bad "process died"
clean_log=$(sed 's/\x1b\[[0-9;]*m//g' "$LOG")
expect "journal: WARN line with [config] module and the property" grep -qE 'WARN.*\[config\] profile in config.json: .*"balanced"' <<<"$clean_log"
stop
expect "config.json hash unchanged" test "$(sha "$CFG")" = "$H"

echo "FR-CORE-02: invalid in both layers / case B (invalid in state, valid in config)"
start both config-profile-invalid-both.json state-ghost.json || exit 1
S=$(status)
E=$(errors)
check "invalid in both -> default" '.profile == "balanced"' "$S"
check "one warning per layer, each with property, layer and applied value" \
    '[.errors[] | select(.path == "profile")] | map({layer, applied, appliedFrom}) | sort_by(.layer) == [{layer:"config",applied:"balanced",appliedFrom:"defaults"},{layer:"state",applied:"balanced",appliedFrom:"defaults"}]' "$E"
alive && ok "process stays alive" || bad "process died"
stop
start caseb config-valid.json state-ghost.json || exit 1
S=$(status)
E=$(errors)
check "case B: invalid in state, valid in config -> config.json value (FR-CORE-02, FR-CONF-14)" '.profile == "minimal"' "$S"
check "case B: warning with layer state and the applied value from config.json" \
    '.errors[] | select(.path == "profile") | .layer == "state" and .file == "state.json" and .applied == "minimal" and .appliedFrom == "config.json" and .rejected == "ghost"' "$E"
stop

echo "FR-CONF-14: profile in state.json that does not exist"
start ghost config-valid.json state-ghost.json || exit 1
check "profile falls back to the one in config.json" '.profile == "minimal"' "$(status)"
check "a warning is reported" '[.errors[] | select(.path == "profile" and .layer == "state")] | length == 1' "$(errors)"
stop

echo "FR-CONF-01: state.json prevails, deep merge, closed key list"
start layers config-valid.json state-valid.json || exit 1
S=$(status)
check "state.json prevails over config.json" '.profile == "expressive"' "$S"
check "objects merge in depth across layers" '.config.monitors.default.height == 40 and .config.launcher.history == {firefox:3}' "$S"
check "valid state raises no issue" '.errors == []' "$(errors)"
stop
start keys config-valid.json state-keys.json || exit 1
S=$(status)
E=$(errors)
check "keys outside the closed list are ignored (not read from state.json)" '.config.monitors.default.height == 40 and .config.launcher.modes == []' "$S"
check "and reported as warnings" '[.errors[] | select(.layer == "state" and .code == "unknown")] | map(.path) | sort == ["launcher.modes","monitors"]' "$E"
stop

echo "FR-CONF-06 / FR-CORE-03: unknown key, corrupt JSON"
start unknown config-unknown.json - || exit 1
S=$(status)
E=$(errors)
check "unknown keys are ignored" '(.config | has("bogus") | not) and (.config.monitors.default | has("colour") | not) and .config.monitors.default.height == 36' "$S"
check "unknown keys are reported" '[.errors[] | select(.code == "unknown") | .path] | sort == ["bogus","monitors.default.colour"]' "$E"
alive && ok "unknown key is not fatal" || bad "process died"
stop
start corrupt config-corrupt.json - || exit 1
H=$(sha "$CFG")
S=$(status)
E=$(errors)
check "corrupt config.json -> defaults (FR-CORE-03)" '.profile == "balanced" and .config.monitors.default.height == 32' "$S"
check "reported as an error" '.errors | length == 1 and .[0].level == "error" and .[0].code == "corrupt" and .[0].file == "config.json"' "$E"
clean_log=$(sed 's/\x1b\[[0-9;]*m//g' "$LOG")
expect "journal: ERROR attributed to [config] (FR-CORE-09, NFR-OBS-01)" grep -qE 'ERROR.*\[config\] config.json: invalid JSON' <<<"$clean_log"
alive && ok "PID unchanged ($PID) after the error (FR-CORE-09)" || bad "process died"
stop
expect "corrupt config.json untouched (hash unchanged)" test "$(sha "$CFG")" = "$H"
start corrupt2 config-corrupt.json state-valid.json || exit 1
check "corrupt config.json + valid state.json -> defaults + state" '.profile == "expressive" and .config.monitors.default.height == 32' "$(status)"
stop

echo "FR-CONF-09: newer schema version"
start newer config-newer.json - || exit 1
S=$(status)
check "starts and interprets with best effort" '.profile == "minimal" and .config.power.initial == "normal" and .config.version == 2' "$S"
check "warns about the version" '.errors | length == 1 and .[0].code == "version" and (.[0].message | contains("2") and contains("best-effort"))' "$(errors)"
stop

echo "FR-SEC-07: the IPC exposes only named, read-only actions"
start sec config-valid.json - || exit 1
SHOW=$(XDG_RUNTIME_DIR=$RUNTIME "$QUICKSHELL" ipc --pid "$PID" show)
expect "ipc show lists only target shell with status and errors" \
    test "$(sort <<<"$SHOW")" = "$(printf '  function errors(): string\n  function status(): string\ntarget shell')"
out=$(ipc shell status "x; touch $W/pwned" 2>&1)
expect "an argument is data: extra argument rejected, nothing executed" test ! -e "$W/pwned"
out=$(ipc shell exec "touch $W/pwned2" 2>&1)
expect "an unknown function is refused (no exec endpoint) and nothing runs" bash -c 'test ! -e "$0/pwned2" && ! jq -e .ok <<<"$1"' "$W" "$out"
alive && ok "shell still alive" || bad "process died"
stop

# ------------------------------------------------------- state.json (harness)
echo "FR-CORE-10 / FR-CONF-03 / FR-CONF-13: state.json writes (test harness)"
start state config-valid.json - harness || exit 1
H=$(sha "$CFG")
check "profile reflects config.json before any change" '.profile == "minimal"' "$(status)"
R=$(ipc harness setKey profile '"expressive"')
check "profile change accepted" '.ok == true' "$R"
check "status reflects the change (FR-CORE-10)" '.profile == "expressive" and .config.profile == "expressive"' "$(status)"
R=$(ipc harness setKey profile '"nope"')
check "invalid profile rejected" '.ok == false' "$R"
check "and the previous profile is kept intact" '.profile == "expressive"' "$(status)"
R=$(ipc harness setKey monitors.default.height 50)
check "a key outside the closed list is rejected (FR-CONF-03)" '.ok == false' "$R"
ipc harness setKey launcher.history '{"firefox":2}' >/dev/null
expect "state.json written after the delay" wait_file "$STATE" '.profile == "expressive"'
check "state.json holds only closed-list keys" '(keys - ["profile","launcher"]) == [] and (.launcher | keys) == ["history"] and .launcher.history == {firefox:2}' "$(cat "$STATE")"
expect "state dir has only state.json (no temporaries left)" test "$(ls -A "$W/state/alkshell")" = "state.json"
expect "config dir has only config.json" test "$(ls -A "$W/config/alkshell")" = "config.json"
expect "config.json hash unchanged after state writes" test "$(sha "$CFG")" = "$H"

echo "FR-CONF-13: 100 changes, atomic writes, fewer writes than changes"
W0=$(ipc harness stats | jq .writes)
ipc harness burst 100 7 >/dev/null
rm -f "$W/reads" "$W/badreads"
(
    end=$((SECONDS + 4))
    while [ $SECONDS -lt $end ]; do
        if c=$(cat "$STATE" 2>/dev/null) && [ -n "$c" ]; then
            echo r >>"$W/reads"
            jq -e . <<<"$c" >/dev/null 2>&1 || echo "$c" >>"$W/badreads"
        fi
    done
) &
RP=$!
wait "$RP"
ST=$(ipc harness stats)
N=$(($(jq .writes <<<"$ST") - W0))
READS=$(wc -l <"$W/reads" 2>/dev/null || echo 0)
check "all changes applied and persisted (dirty is false)" '.dirty == false' "$ST"
expect "fewer writes than changes ($N writes for 100 changes)" test "$N" -ge 1 -a "$N" -lt 100
expect "no partial read in $READS reads while writing" test ! -s "$W/badreads" -a "$READS" -gt 50
check "last change persisted" '.profile == "expressive" or .profile == "minimal"' "$(cat "$STATE")"
alive && ok "process alive" || bad "process died"
stop

echo "FR-CONF-13: write failure (read-only state dir) keeps the shell running"
if [ "$(id -u)" = 0 ]; then
    echo "  skip running as root: directory permissions are not enforced"
else
    start ro config-valid.json - harness || exit 1
    chmod 555 "$W/state/alkshell"
    ipc harness setKey profile '"expressive"' >/dev/null
    sleep 1.5
    clean_log=$(sed 's/\x1b\[[0-9;]*m//g' "$LOG")
    expect "journal: WARN [state] could not write state.json" grep -qE 'WARN.*\[state\] could not write state.json' <<<"$clean_log"
    alive && ok "process alive after the failed write" || bad "process died"
    check "the change stays applied in memory (FR-PROF-06)" '.profile == "expressive"' "$(status)"
    check "and is marked pending" '.dirty == true' "$(ipc harness stats)"
    chmod 755 "$W/state/alkshell"
    ipc harness setKey profile '"minimal"' >/dev/null
    expect "retried on the next change, once writable" wait_file "$STATE" '.profile == "minimal"'
    stop
fi

echo "FR-CONF-13: read-only state.json keeps the shell running and logs a warning"
if [ "$(id -u)" = 0 ]; then
    echo "  skip running as root: file permissions are not enforced"
else
    start ro-file config-valid.json state-valid.json harness || exit 1
    chmod 444 "$STATE"
    H=$(sha "$STATE")
    ipc harness setKey profile '"minimal"' >/dev/null
    sleep 1.5
    clean_log=$(sed 's/\x1b\[[0-9;]*m//g' "$LOG")
    expect "journal: WARN [state] could not write state.json" grep -qE 'WARN.*\[state\] could not write state.json' <<<"$clean_log"
    alive && ok "process alive after the failed write" || bad "process died"
    check "the change stays applied in memory and pending" '.profile == "minimal"' "$(status)"
    expect "read-only state.json untouched" test "$(sha "$STATE")" = "$H"
    stop
    chmod 644 "$STATE"
fi

echo "FR-CONF-13: corrupt state.json at startup is ignored with a warning and rewritten"
start corrupt-state config-valid.json state-corrupt.json harness || exit 1
check "config.json still applies" '.profile == "minimal"' "$(status)"
check "the corruption is reported as an error" '[.errors[] | select(.layer == "state" and .code == "corrupt")] | length == 1' "$(errors)"
expect "state.json rewritten as valid JSON" wait_file "$STATE" '. == {}'
clean_log=$(sed 's/\x1b\[[0-9;]*m//g' "$LOG")
expect "journal: WARN [state] about the rewrite" grep -qE 'WARN.*\[state\] state.json was not usable' <<<"$clean_log"
stop

echo
echo "passed: $PASS, failed: $FAIL"
[ "$FAIL" -eq 0 ]
