# Ordered stop of the session's shell, for the local tests that stop or restart it (NixOS 26.11
# milestone). Sourced, not run. Rules: only on Hyprland 0.57.x; never with a popout open (confirmed with
# `shell status`); only `quickshell kill`, so systemd and this script never signal the shell. When that
# does not end it, the script says so and stops there.

require_hyprland_057() {
    local tag
    tag=$(hyprctl version -j 2>/dev/null | jq -r '.tag // ""')
    case $tag in
        v0.57.*) return 0 ;;
        *) echo "This script stops the session's shell: it only runs on Hyprland 0.57.x (running: ${tag:-unknown})." >&2; exit 2 ;;
    esac
}

# The quickshell the unit's ExecStop uses (the unit's ExecStart is the alkshell wrapper).
unit_quickshell() { systemctl --user show alkshell -p ExecStop --value | sed -n 's/.*path=\([^ ;]*\).*/\1/p'; }
unit_pid() { systemctl --user show alkshell -p MainPID --value; }
# A process that exists and is not a zombie.
pid_alive() { local s; s=$(sed 's/.*) //' "/proc/$1/stat" 2>/dev/null) && [ -n "$s" ] && [ "${s%% *}" != Z ]; }
STOP_PAUSE() { python3 -I -c "import time; time.sleep(0.1)"; }

# Stops the shell with PID $1 (unit or hand-run). 0: it is gone. 1: it is still running, untouched by signals.
stop_instance() {
    local pid=$1 qs i
    [ -n "$pid" ] && [ "$pid" != 0 ] && pid_alive "$pid" || return 0
    qs=$(unit_quickshell)
    [ -x "$qs" ] || { echo "  STOP: cannot find the unit's quickshell; pid $pid left running" >&2; return 1; }
    "$qs" ipc --pid "$pid" call popout close >/dev/null 2>&1
    for i in $(seq 1 30); do
        "$qs" ipc --pid "$pid" call shell status 2>/dev/null | jq -e 'has("popout") and .popout == null' >/dev/null 2>&1 && break
        [ "$i" = 30 ] && { echo "  STOP: cannot confirm that no popout is open; pid $pid left running" >&2; return 1; }
        STOP_PAUSE
    done
    "$qs" kill --pid "$pid" >/dev/null 2>&1
    for i in $(seq 1 50); do pid_alive "$pid" || return 0; STOP_PAUSE; done
    echo "  STOP: quickshell kill did not end pid $pid in 5 s; no signal is sent. Check it yourself." >&2
    return 1
}
# `systemctl stop` and `restart` only once the main process is gone, so that they have nothing to signal.
unit_stop_ordered() { stop_instance "$(unit_pid)" && systemctl --user stop alkshell; }
unit_restart_ordered() { unit_stop_ordered && systemctl --user start alkshell; }
# Ends the script without running its cleanup: every part of it could touch the shell that did not stop.
stop_here() {
    trap - EXIT
    echo "  The script stops here, without cleanup. Left as they are: the shell, any sentinel window, and" >&2
    echo "  ALKSHELL_DEBUG (systemctl --user unset-environment ALKSHELL_DEBUG)." >&2
    exit 1
}
