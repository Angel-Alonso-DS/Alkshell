#!/usr/bin/env bash
# Laptop, unattended: popouts, tooltip, tooltip memory (3000 cycles) and memory, one after another (~150 min).
# Only memory.sh, the last one, restarts the shell (in order, before each popout). Until then, testing stops if
# the unit stops being active or restarts.
# Each test has a time limit. A test fails on a non-zero exit, any line with FAIL, a missing summary or the
# limit; the script then exits 1.
# Needs ALKSHELL_DEBUG=1 in the unit. Logs: ~/alkshell-pruebas/<date>/ (DIR=... to change it).
set -u
ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)
# No lock, screen off or suspend while it runs (hypridle honours logind's inhibitors).
if [ -z "${ALK_INHIBITED:-}" ]; then
    exec systemd-inhibit --what=idle:sleep:handle-lid-switch --who=alkshell-tests --why="unattended tests" --mode=block \
        env ALK_INHIBITED=1 bash "${BASH_SOURCE[0]}"
fi
PID=$(systemctl --user show alkshell -p MainPID --value)
alive() { systemctl --user is-active --quiet alkshell && [ "$(systemctl --user show alkshell -p MainPID --value)" = "$PID" ]; }
die() { echo "NO SE EJECUTA NADA: $1" >&2; exit 2; }
alive || die "la unidad alkshell no está activa"
tr '\0' '\n' <"/proc/$PID/environ" | grep -qx ALKSHELL_DEBUG=1 || die "la shell no tiene ALKSHELL_DEBUG=1"
grep -q nvidia "/proc/$PID/maps" && die "la shell tiene NVIDIA cargada: no es el paquete con el cambio"
pgrep -x hyprlock >/dev/null && die "la pantalla está bloqueada"

DIR=${DIR:-$HOME/alkshell-pruebas/$(date +%Y%m%d-%H%M)}
mkdir -p "$DIR" || die "no se puede crear $DIR"
RESULTS=() STOP="" JOB="" FAILED=0
WATCH=alive # what must stay true while a test runs
trap '[ -n "$JOB" ] && kill "$JOB" 2>/dev/null; exit 130' INT TERM HUP

run() { # name, time limit in seconds, command...
    local name=$1 limit=$2 rc line fails verdict=OK why=""
    shift 2
    if [ -n "$STOP" ]; then
        FAILED=1
        RESULTS+=("$name: NO EJECUTADO")
        return
    fi
    echo "$(date +%T) $name"
    # timeout signals the test's whole process group (its sentinels included); the shell is not in it.
    OUT="$DIR/$name" timeout --kill-after=60 "$limit" "$@" >"$DIR/$name.log" 2>&1 &
    JOB=$!
    while kill -0 "$JOB" 2>/dev/null; do
        "$WATCH" || { STOP=1; kill "$JOB" 2>/dev/null; break; }
        sleep 5
    done
    wait "$JOB"
    rc=$?
    JOB=""
    "$WATCH" || STOP=1
    line=$(grep -E ': [0-9]+ ok, [0-9]+ failed' "$DIR/$name.log" | tail -1 | sed 's/.*sh: //; s/\. Evidence.*//')
    fails=$(grep -c 'FAIL' "$DIR/$name.log")
    case $rc in 124 | 137) why=", LÍMITE DE ${limit}s AGOTADO" ;; esac
    if [ "$rc" != 0 ] || [ "$fails" != 0 ] || [ -z "$line" ] || [ -n "$STOP" ]; then
        verdict=FALLO
        FAILED=1
    fi
    RESULTS+=("$name: $verdict, rc=$rc, líneas FAIL=$fails, ${line:-SIN RESUMEN (abortado)}$why${STOP:+, LA SHELL DEJÓ DE ESTAR ACTIVA}")
}

echo "registros en $DIR; duración aproximada: 150 min. No uses el equipo."
for part in grab keys close restore geometry power other; do
    run "popouts-$part" 600 bash "$ROOT/tests/m0/local/popouts.sh" "$part"
done
run tooltip 900 bash "$ROOT/tests/n3/local/tooltip.sh"
run tooltip-mem 4500 env MEM_ONLY=1 bash "$ROOT/tests/n3/local/tooltip.sh" 3000
# memory.sh restarts the shell and checks itself that each popout runs on one process.
WATCH=true
run memory 9000 bash "$ROOT/tests/m0/local/memory.sh"
systemctl --user is-active --quiet alkshell || { FAILED=1; RESULTS+=("la shell no quedó activa: FALLO"); }

{
    echo "commit $(git -C "$ROOT" rev-parse --short HEAD), fin $(date '+%F %T')"
    printf '%s\n' "${RESULTS[@]}"
    echo
    grep -H 'FAIL' "$DIR"/*.log || echo "ninguna línea FAIL"
} | tee "$DIR/resumen.txt"
exit "$FAILED"
