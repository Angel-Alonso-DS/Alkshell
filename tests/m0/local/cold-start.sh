#!/usr/bin/env bash
# M0 stage 4, FR-MENU-06 — RESTARTS THE SHELL (systemctl --user restart alkshell); run it yourself.
#
#   cold-start.sh                 opens the power popout by IPC ~80 ms and ~450 ms after a cold restart
#
# For each delay: a sentinel window is made active, the unit is restarted, the script waits the delay and
# retries the IPC call every 20 ms until it is accepted (the first attempt can find no instance yet: that is
# reported), then clicks on an empty point of the desktop so the focus restoration runs. It passes when the
# log since the restart has no warning or error (restored or not). Sentinels are closed at the end.
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=lib.sh
. "$HERE/lib.sh"
# shellcheck source=../../stop-ordered.sh
. "$(dirname "${BASH_SOURCE[0]}")/../../stop-ordered.sh"
require_hyprland_057
MON=${MON:-$(monitors | head -1 | cut -d' ' -f1)}
preflight || { summary; exit 1; }
enter_empty_ws   # an empty workspace, so there is an empty desktop to click on; the exit goes back
mkA() { local x0 y0; read -r _ x0 y0 _ _ _ _ <<<"$(monitors | awk -v n="$MON" '$1 == n')"; sentinel A && place A $((x0 + 60)) $((y0 + 120)) 400 300; }
mkA || { echo "sentinel did not start"; exit 1; }

for delay in 80 450; do
    echo "cold start, popout at ~${delay} ms"
    focus_sentinel A
    mark
    t0=$(nowms)
    unit_restart_ordered || stop_here
    t1=$(nowms)
    sleepms "$delay"
    first=""; accepted=""
    for _ in $(seq 1 200); do
        r=$(ipc popout open power "$MON" 2>&1)
        if echo "$r" | jq -e '.ok == true' >/dev/null 2>&1; then accepted=$(( $(nowms) - t1 )); break; fi
        [ -z "$first" ] && first="$r"
        sleepms 20
    done
    [ -n "$accepted" ] && ok "delay $delay ms: popout open accepted $accepted ms after 'restart' returned (restart itself took $((t1 - t0)) ms)" || bad "delay $delay ms: the IPC call was never accepted" "$first"
    [ -n "$first" ] && info "the first attempt was refused: $(echo "$first" | tr '\n' ' ' | cut -c1-160)"
    sleepms 1500
    p=$(free_point "$MON"); [ -n "$p" ] && { click_at $p; sleepms 700; }
    info "active window after the click: $(active_class); focus log: $(logs | grep '\[focus\]' | tr '\n' '|')"
    probs=$(log_problems)
    [ -z "$probs" ] && ok "delay $delay ms: no warnings or errors since the restart" || bad "delay $delay ms: log has problems" "$(echo "$probs" | head -5)"
    ipc popout close >/dev/null 2>&1
    kill_sentinels; mkA
done
summary
