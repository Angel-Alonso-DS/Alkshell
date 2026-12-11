#!/usr/bin/env bash
# M0 stage 4, ppd crash (stage 1 decision) — USES sudo; run it yourself.
#
#   ppd-crash.sh        records state before and after `sudo systemctl restart power-profiles-daemon`
#
# Records, before and after (and with the power popout open during the restart): `power get`,
# `shell.capabilities`, the popout state and the shell log. It fixes nothing and judges nothing: it only
# collects. The initial policy is restored at the end. Output: $OUT/ppd-crash.txt
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=lib.sh
. "$HERE/lib.sh"
MON=${MON:-$(monitors | head -1 | cut -d' ' -f1)}
preflight || { summary; exit 1; }
save_policy
F=$OUT/ppd-crash.txt; : >"$F"
snap() { { echo "== $1 ($(date +%T))"; echo "power.get:          $(ipc power get 2>&1)"; echo "power.list:         $(ipc power list 2>&1)"; echo "capabilities:       $(ipc shell capabilities 2>&1 | jq -c . 2>/dev/null)"; echo "ppd (system):       $(powerprofilesctl get 2>&1)"; echo "popout open attempt: $(ipc popout open power "$MON" 2>&1)"; sleepms 600; echo "popout state (log): $(open_state)"; echo "log since mark:"; logs | sed 's/^/  | /'; } | tee -a "$F"; }

ipc popout close >/dev/null; mark; snap "before, popout closed"
echo "-- sudo systemctl restart power-profiles-daemon (popout stays open)" | tee -a "$F"
mark; sudo systemctl restart power-profiles-daemon; sleepms 3000
snap "after, popout open during the restart"
ipc popout close >/dev/null; sleepms 400; mark
snap "after, popout reopened"
ipc popout close >/dev/null
info "evidence: $F (nothing was corrected)"
summary
