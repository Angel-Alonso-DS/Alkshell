#!/usr/bin/env bash
# M0 stage 1, manual test (P) on the real system: FR-POL-01, FR-POL-02 and FR-POL-04 against
# `powerprofilesctl`. Run it by hand in the graphical session with Alkshell running (the
# `alkshell` unit or `alkshell` started from a terminal). No sudo. It changes the power
# profile and restores the initial one when it ends (also on Ctrl-C).
#
#   bash tests/m0/power-local.sh            # steps 1 and 3 (FR-POL-01, FR-POL-04)
#   bash tests/m0/power-local.sh --ac       # + FR-POL-02 with the charger: asks you to plug/unplug
#
# Needs: alkshell, powerprofilesctl, jq.
set -u

ASK_AC=0
[ "${1:-}" = --ac ] && ASK_AC=1

PASS=0
FAIL=0
ok() { PASS=$((PASS + 1)); echo "  ok   $1"; }
bad() { FAIL=$((FAIL + 1)); echo "  FAIL $1"; shift; for l in "$@"; do echo "       $l"; done; }

for tool in alkshell powerprofilesctl jq; do
    command -v "$tool" >/dev/null || { echo "missing: $tool" >&2; exit 2; }
done

# Policy <-> powerprofilesctl profile (FR-POL-01).
profile_of() { case $1 in normal) echo balanced ;; *) echo "$1" ;; esac; }
policy_of() { case $1 in balanced) echo normal ;; *) echo "$1" ;; esac; }

power() { alkshell ipc call power "$@"; }
ppd_get() { powerprofilesctl get; }
# wait_for <seconds> <description> <command...>
wait_for() {
    local t=$1 d=$2 i
    shift 2
    for i in $(seq 1 $((t * 10))); do "$@" >/dev/null 2>&1 && { ok "$d"; return 0; }; sleep 0.1; done
    bad "$d"
    return 1
}
shell_policy_is() { [ "$(power get | jq -r '.policy // "error"')" = "$1" ]; }
ppd_is() { [ "$(ppd_get)" = "$1" ]; }
shell_list_has_performance() { power list | jq -e '.policies | index("performance") != null'; }

INITIAL_PPD=$(ppd_get)
INITIAL_POLICY=$(policy_of "$INITIAL_PPD")
restore() {
    echo
    echo "restoring the initial profile: $INITIAL_PPD"
    powerprofilesctl set "$INITIAL_PPD"
    echo "passed: $PASS, failed: $FAIL"
    [ "$FAIL" -eq 0 ]
}
trap 'restore; exit $?' EXIT
trap 'exit 130' INT TERM

echo "initial: powerprofilesctl=$INITIAL_PPD"
echo
echo "state of the shell:"
alkshell ipc call shell capabilities | jq -c .capabilities.power
if ! power get | jq -e '.ok == true' >/dev/null; then
    echo "the shell does not report the power state (see the errors above): nothing to test" >&2
    exit 2
fi

echo
echo "FR-POL-01: each policy chosen in the shell matches powerprofilesctl get"
for policy in $(power list | jq -r '.policies[]'); do
    power set "$policy" >/dev/null
    wait_for 5 "set $policy -> powerprofilesctl get = $(profile_of "$policy")" ppd_is "$(profile_of "$policy")"
    wait_for 5 "power get = $policy" shell_policy_is "$policy"
done

echo
echo "FR-POL-04: a change made outside the shell is reflected (no polling)"
for profile in $(powerprofilesctl list | grep -oE '^[* ] (power-saver|balanced|performance)' | tr -d '* '); do
    powerprofilesctl set "$profile"
    wait_for 5 "powerprofilesctl set $profile -> power get = $(policy_of "$profile")" shell_policy_is "$(policy_of "$profile")"
done

echo
echo "FR-POL-02 (consistency): the list in the shell matches powerprofilesctl list"
PPD_HAS_PERF=no
powerprofilesctl list | grep -qE '^[* ] performance' && PPD_HAS_PERF=yes
SHELL_HAS_PERF=no
shell_list_has_performance >/dev/null && SHELL_HAS_PERF=yes
if [ "$PPD_HAS_PERF" = "$SHELL_HAS_PERF" ]; then ok "performance: powerprofilesctl=$PPD_HAS_PERF, shell=$SHELL_HAS_PERF"; else bad "performance: powerprofilesctl=$PPD_HAS_PERF, shell=$SHELL_HAS_PERF"; fi

if [ "$ASK_AC" -eq 1 ]; then
    echo
    echo "FR-POL-02 with and without power (laptop)"
    for state in "UNPLUG the charger" "PLUG the charger in"; do
        read -r -p "  $state, wait a few seconds and press Enter: " _
        PPD_HAS_PERF=no
        powerprofilesctl list | grep -qE '^[* ] performance' && PPD_HAS_PERF=yes
        SHELL_HAS_PERF=no
        shell_list_has_performance >/dev/null && SHELL_HAS_PERF=yes
        echo "       powerprofilesctl: performance=$PPD_HAS_PERF; shell: performance=$SHELL_HAS_PERF; active: ppd=$(ppd_get) shell=$(power get | jq -r '.policy // "error"')"
        if [ "$PPD_HAS_PERF" = "$SHELL_HAS_PERF" ] && [ "$(policy_of "$(ppd_get)")" = "$(power get | jq -r '.policy // "error"')" ]; then
            ok "$state: the shell agrees with powerprofilesctl"
        else
            bad "$state: the shell and powerprofilesctl disagree"
        fi
    done
fi
