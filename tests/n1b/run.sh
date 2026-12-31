#!/usr/bin/env bash
# N1b automated tests (T): Modules, Monitors, Exec and the profile IPC target, with real
# instances on the offscreen platform and temporary XDG directories.
#
# Environment: see tests/n1a/run.sh (QUICKSHELL, SHELL_DIR, N1A_QPA_PLATFORM).
# Needs: bash, coreutils, jq, grep, sed.
set -u

HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=../lib.sh
source "$HERE/../lib.sh"
N1A=$HERE/../n1a/fixtures
STUB_BIN=$HERE/bin
clean() { sed 's/\x1b\[[0-9;]*m//g' "$LOG"; }
# Waits for the Exec result `id` and prints it.
result() {
    local i r
    for i in $(seq 1 50); do
        r=$(ipc harness result "$1")
        if [ "$r" != pending ]; then echo "$r"; return 0; fi
        sleep 0.1
    done
    echo pending
    return 1
}

# =========================================================================
echo "FR-CORE-05 / 06 / 09: modules (test modules, harness only)"
start modules config-modules.json - harness || exit 1
sleep 0.5
S=$(status)
E=$(errors)
check "only the enabled, loadable modules are loaded" '.modules == ["good","good2"]' "$S"
check "failed modules are listed with the reason" \
    '(.failedModules | map(.id) | sort) == ["badimport","syntax"] and ([.failedModules[] | select(.id == "syntax") | .error | contains("Syntax.qml")] | all) and ([.failedModules[] | select(.id == "badimport") | .error | contains("Nonexistent.Thing")] | all)' "$S"
check "an id outside the registry is discarded with a warning (FR-BAR-03)" \
    '[.errors[] | select(.code == "unknown-module")] | length == 1 and .[0].module == "ghost" and .[0].level == "warn"' "$E"
check "a load failure is an error attributed to the module (FR-CORE-06)" \
    '[.errors[] | select(.code == "load-failed")] | map({module, level}) | sort_by(.module) == [{module:"badimport",level:"error"},{module:"syntax",level:"error"}]' "$E"
check "the in-memory log is queryable (FR-CORE-09)" \
    '[.log[] | select(.level == "error") | .module] | sort == ["module:badimport","module:syntax"]' "$E"
alive && ok "PID unchanged ($PID): the shell kept running" || bad "process died"
clean_log=$(clean)
expect "journal: ERROR attributed to [module:syntax]" grep -qE 'ERROR.*\[module:syntax\] failed to load' <<<"$clean_log"
expect "journal: ERROR attributed to [module:badimport]" grep -qE 'ERROR.*\[module:badimport\] failed to load' <<<"$clean_log"
expect "the other modules were created" bash -c 'grep -q "module good created" <<<"$0" && grep -q "module good2 created" <<<"$0"' "$clean_log"
expect "a disabled module is never created (FR-CORE-05)" bash -c '! grep -qE "module off created|module:off" <<<"$0"' "$clean_log"
check "the other lists are unchanged by the discarded id" \
    '.monitors[""].modules == {left:["good","syntax"],center:["badimport"],right:[]}' "$S"
stop

echo "real package offscreen: no bar can be created, so no module is"
start real "$N1A/config-valid.json" - || exit 1
S=$(status)
check "the real shell loads no modules without a bar" '.modules == [] and .failedModules == []' "$S"
stop

echo "FR-CORE-08 / FR-CONF-10 / 11: monitor assignment (screens of the offscreen platform)"
start mon config-modules.json - harness || exit 1
S=$(status)
check "the connected screen is assigned (offscreen exposes one screen)" '(.monitors | length) == 1' "$S"
check "monitors.<connector> is merged over default (keys given win, the rest from default)" \
    '.monitors[""].height == 50 and .monitors[""].visibility == "auto" and .monitors[""].hideDelay == 1000' "$S"
check "a listed connector that is not connected (DP-9) is not in the assignment" '.monitors | has("DP-9") | not' "$S"
check "...and raises no error besides the deliberate module failures" '[.errors[] | select(.level == "error" and .code != "load-failed")] | length == 0' "$(errors)"
alive && ok "PID unchanged" || bad "process died"
stop
start mon2 "$N1A/config-valid.json" - || exit 1
S=$(status)
check "an unlisted screen uses default" '.monitors[""].height == 40 and .monitors[""].visibility == "always"' "$S"
check "the profile is global, not per monitor (FR-CONF-10)" '.profile == "minimal" and ([.monitors[] | has("profile")] | any | not)' "$S"
stop

echo "FR-CONF-12: no mode, scale, refresh rate or rotation keys"
start monkeys config-monitor-keys.json - || exit 1
S=$(status)
E=$(errors)
check "the effective monitor settings have only the four approved keys" '(.config.monitors.default | keys | sort) == ["height","hideDelay","modules","visibility"]' "$S"
check "scale, mode, refreshRate and rotation are unknown keys, ignored with a warning" \
    '[.errors[] | select(.code == "unknown") | .path] | sort == ["monitors.default.mode","monitors.default.refreshRate","monitors.default.rotation","monitors.default.scale"]' "$E"
check "the valid sibling still applies" '.config.monitors.default.height == 36' "$S"
stop

echo "FR-PROF-02 / FR-PROF-06 / FR-CORE-07: profile IPC"
start profile "$N1A/config-valid.json" - || exit 1
check "list returns the three profiles and the active one" '.profiles == ["minimal","balanced","expressive"] and .active == "minimal"' "$(ipc profile list)"
check "get returns the active profile" '.profile == "minimal"' "$(ipc profile get)"
H0=$PID
T0=$(date +%s%N)
R=$(ipc profile set expressive)
check "set applies the profile" '.ok == true and .profile == "expressive"' "$R"
# "At once" means the write is not driven by the 500 ms timer of ShellState (FR-PROF-02). The latency is
# the file's own mtime minus the time taken before the call, so a slow poller or a slow `jq` on a loaded
# machine does not count: only when the shell wrote. A write driven by the timer starts that timer after
# T0, so its mtime is always >= T0 + 500 ms; an immediate one is far below it. A loaded machine can still
# delay a single immediate write past 500 ms, so up to three writes are tried: a regression never passes
# (every try is >= 500 ms), only an unlucky schedule does.
write_ms() { # <t0 ns> <profile>: waits for the file to hold the profile, prints ms from t0 to its mtime
    wait_file "$STATE" ".profile == \"$2\"" || return 1
    awk -v t0="$1" -v m="$(stat -c %.9Y "$STATE")" 'BEGIN { printf "%d", (m * 1e9 - t0) / 1e6 }'
}
LAT=$(write_ms "$T0" expressive)
tries="balanced expressive"
for p in $tries; do
    [ "${LAT:-9999}" -lt 500 ] && break
    T0=$(date +%s%N)
    ipc profile set "$p" >/dev/null
    LAT=$(write_ms "$T0" "$p")
    LAST=$p
done
[ "${LAST:-expressive}" = expressive ] || { ipc profile set expressive >/dev/null; wait_file "$STATE" '.profile == "expressive"'; }
expect "state.json written at once, before the 500 ms delay (FR-PROF-02): ${LAT:-none} ms" test "${LAT:-9999}" -lt 500
check "status and get reflect it without a restart" '.profile == "expressive"' "$(status)"
check "get agrees" '.profile == "expressive"' "$(ipc profile get)"
[ "$PID" = "$H0" ] && alive && ok "same PID after the change" || bad "process changed"
HASH=$(sha "$STATE")
R=$(ipc profile set ghost)
check "an unknown id is refused and the previous profile is returned (FR-PROF-06)" '.ok == false and (.error | length > 0) and .profile == "expressive"' "$R"
check "status is unchanged" '.profile == "expressive"' "$(status)"
expect "state.json unchanged by the refusal" test "$(sha "$STATE")" = "$HASH"
sleep 0.2
expect "journal: ERROR for the rejected change" grep -qE 'ERROR.*\[state\] change rejected' <<<"$(clean)"
out=$(ipc profile nonexistent 2>&1)
expect "an action outside the catalogue is refused and changes nothing (FR-CORE-07)" bash -c '! jq -e .ok <<<"$1" >/dev/null 2>&1 && test "$(sha256sum "$2" | cut -d" " -f1)" = "$3"' _ "$out" "$STATE" "$HASH"
cp "$STATE" "$WORK/saved-state.json"
stop
start profile2 "$N1A/config-valid.json" "$WORK/saved-state.json" || exit 1
check "the profile is restored on restart (FR-PROF-02)" '.profile == "expressive"' "$(ipc profile get)"
stop

echo "FR-PROF-06: failed state.json write keeps the profile in memory and retries"
if [ "$(id -u)" = 0 ]; then
    echo "  skip running as root"
else
    start profro "$N1A/config-valid.json" - || exit 1
    chmod 555 "$W/state/alkshell"
    R=$(ipc profile set expressive)
    check "the IPC answers with the new profile" '.ok == true and .profile == "expressive"' "$R"
    sleep 1
    expect "journal: WARN [state] could not write state.json" grep -qE 'WARN.*\[state\] could not write state.json' <<<"$(clean)"
    check "the profile stays applied in memory" '.profile == "expressive"' "$(status)"
    chmod 755 "$W/state/alkshell"
    ipc profile set balanced >/dev/null
    expect "the next change writes state.json (retry)" wait_file "$STATE" '.profile == "balanced"'
    stop
fi

echo "FR-LAUN-07 / FR-SEC-06: argv of a launched desktop entry (stub for systemd-run)"
STUB_LOG=$WORK/stub.log
: >"$STUB_LOG"
EXTRA_ENV=(STUB_LOG="$STUB_LOG")
start launch "$N1A/config-valid.json" - harness || exit 1
# The stub writes one line per launch, its arguments separated by tabs; here a tab is "|".
launched() { tr '\t' '|' <"$STUB_LOG"; }
wait_launch() { local i; for i in $(seq 1 50); do launched | grep -qxE "$1" && return 0; sleep 0.1; done; return 1; }
HEAD='systemd-run\|--user\|--quiet\|--collect\|--expand-environment=no\|--slice=app-graphical\.slice\|--property=ExitType=cgroup\|--property=PartOf=graphical-session\.target'
AT='@[0-9a-f]{8}\.service'
# DesktopEntries fills in asynchronously after startup.
for i in $(seq 1 50); do [ "$(ipc harness launch plain)" = ok ] && break; sleep 0.1; done
expect "the approved command, argv from DesktopEntry.command without field codes" \
    wait_launch "$HEAD\|--unit=app-alkshell-plain$AT\|--description=Plain\|--\|env\|--\|true\|--flag\|"
ipc harness launch term >/dev/null
expect "Terminal=true puts exec.terminal in front" \
    wait_launch "$HEAD\|--unit=app-alkshell-term$AT\|--description=Term\|--\|env\|--\|foot\|-e\|true\|-x\|"
ipc harness launch 'work dir' >/dev/null
expect "Path= goes as WorkingDirectory=-, the id is escaped as systemd-escape does" \
    wait_launch "$HEAD\|--property=WorkingDirectory=-/nonexistent/with space\|--unit=app-alkshell-work\\\\x20dir$AT\|--description=Work dir\|--\|env\|--\|true\|"
ipc harness launch l0-relative.ñ >/dev/null
expect "a relative Path= counts as none" \
    wait_launch "$HEAD\|--unit=app-alkshell-l0\\\\x2drelative\.\\\\xc3\\\\xb1$AT\|--description=Relative\|--\|env\|--\|true\|"
ipc harness launch assign >/dev/null
sleep 0.3
expect "a program name with \"=\" is refused and launches nothing" bash -c 'grep -q "program name contains" <<<"$0" && ! grep -q app-alkshell-assign "$1"' "$(clean)" "$STUB_LOG"
expect "journal logs the launch" grep -qF '[exec] launch plain' <<<"$(clean)"
check "an unknown entry launches nothing" '. == "no such entry"' "\"$(ipc harness launch nonexistent)\""
expect "no launch ever goes through sh -c (FR-SEC-02)" bash -c '! grep -E "\[exec\].*(\"|^| )(ba)?sh\"?,? ?\"?-c" <<<"$0"' "$(clean)"
stop
EXTRA_ENV=()

echo "FR-MENU-10 / FR-CORE-09 / NFR-MNT-02: Exec.run and hyprDispatch (harmless stubs)"
EXTRA_ENV=(STUB_LOG="$STUB_LOG")
start exec "$N1A/config-valid.json" - harness || exit 1
sleep 0.3
R=$(result "$(ipc harness run '{"argv":["true"]}' '')")
check "run: exit code 0 and started" '.started == true and .exitCode == 0' "$R"
R=$(result "$(ipc harness run '{"argv":["false"]}' '')")
check "run: non-zero exit code is reported" '.started == true and .exitCode == 1' "$R"
expect "run without an owner: a failing command leaves no error entry" bash -c '! grep -qE "ERROR" <<<"$0"' "$(clean)"
R=$(result "$(ipc harness run '{"argv":["emit","7"]}' '')")
check "run: stdout, stderr and exit code are captured" '.exitCode == 7 and .stdout == "hello\n" and .stderr == "oops\n"' "$R"
R=$(result "$(ipc harness run '{"argv":["false"]}' 'adapter:test')")
check "run with an owner still returns the result" '.exitCode == 1' "$R"
sleep 0.2
expect "a failing adapter command is an error attributed to that adapter (FR-CORE-09)" grep -qE 'ERROR.*\[adapter:test\] \["false"\] exited with code 1' <<<"$(clean)"
R=$(result "$(ipc harness run '{"argv":["/nonexistent/prog"]}' 'adapter:test')")
check "run: a program that cannot start is reported" '.started == false' "$R"
expect "...and attributed to the adapter" grep -qE 'ERROR.*\[adapter:test\] could not start \["/nonexistent/prog"\]' <<<"$(clean)"
alive && ok "PID unchanged ($PID) after the failing commands (FR-CORE-09)" || bad "process died"
expect "journal: program and arguments of every run" bash -c 'grep -qF "[exec] run [\"emit\",\"7\"]" <<<"$0"' "$(clean)"
for t in ok:ok:true err:error:false warn:warning:false noconn:no-connection:false fail:failed:false odd:unknown:false; do
    IFS=: read -r arg kind okv <<<"$t"
    R=$(result "$(ipc harness hypr "{\"args\":[\"$arg\"]}")")
    check "hyprDispatch $arg -> $kind" ".kind == \"$kind\" and .ok == $okv" "$R"
done
R=$(result "$(ipc harness hypr '{"args":["noconn"]}')")
check "exit code 4 is reported as no connection" '.message == "no connection to Hyprland" and .exitCode == 4' "$R"
clean_log=$(clean)
expect "journal: error: on stdout is an ERROR [hyprland]" grep -qE 'ERROR.*\[hyprland\] hyprctl dispatch \["err"\]: error: invalid dispatcher' <<<"$clean_log"
expect "journal: warning: on stdout is a WARN [hyprland]" grep -qE 'WARN.*\[hyprland\] hyprctl dispatch \["warn"\]: warning: no matching window' <<<"$clean_log"
expect "journal: exit code 4 is ERROR no connection" grep -qE 'ERROR.*\[hyprland\].*no connection to Hyprland' <<<"$clean_log"
expect "journal: the dispatch program and arguments" grep -qF '[exec] run ["hyprctl","dispatch","ok"]' <<<"$clean_log"
check "the dispatch with exit code 0 and error: text is not ok" '.ok == false' "$(result "$(ipc harness hypr '{"args":["err"]}')")"
stop

echo "FR-DIST-06: warning outside Quickshell 0.3.x"
start version "$N1A/config-valid.json" - harness || exit 1
for v in "0 2 true" "0 3 false" "0 4 true" "1 0 true"; do
    read -r major minor want <<<"$v"
    check "Quickshell $major.$minor outside the range: $want" ". == $want" "$(ipc harness versionOutside "$major" "$minor")"
done
stop
start version-real "$N1A/config-valid.json" - || exit 1
expect "the Quickshell in use raises no warning" bash -c '! grep -q "outside the supported range" <<<"$0"' "$(clean)"

echo "FR-SEC-07 / NFR-MNT-02: Exec is not exposed by the real shell"
start sec "$N1A/config-valid.json" - || exit 1
SHOW=$(XDG_RUNTIME_DIR=$RUNTIME "$QUICKSHELL" ipc --pid "$PID" show)
# The approved `launcher` target (it only opens and closes a popout) is the one name left out.
expect "ipc show mentions no exec, launch, run or hypr function" bash -c '! grep -qiE "exec|launch|run|hypr" <<<"$0"' "${SHOW//target launcher/}"
stop

echo "SIGTERM and exit: what is written when the shell stops"
start term "$N1A/config-valid.json" - harness || exit 1
ipc harness setKey launcher.history '{"a":1}' >/dev/null
kill -TERM "$PID"
wait "$PID" 2>/dev/null
expect "SIGTERM ends the process at once (no QML runs on exit)" bash -c '! kill -0 "$0" 2>/dev/null' "$PID"
expect "...so a change still waiting for its delay is lost" bash -c '! test -s "$0" || ! jq -e ".launcher.history.a == 1" "$0" >/dev/null 2>&1' "$STATE"
start kill "$N1A/config-valid.json" - harness || exit 1
ipc harness setKey launcher.history '{"a":2}' >/dev/null
XDG_RUNTIME_DIR=$RUNTIME "$QUICKSHELL" kill --pid "$PID" >/dev/null 2>&1
sleep 1
expect "an orderly exit (quickshell kill) writes the pending change" jq -e '.launcher.history.a == 2' "$STATE"

echo
echo "passed: $PASS, failed: $FAIL"
[ "$FAIL" -eq 0 ]
