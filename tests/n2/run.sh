#!/usr/bin/env bash
# N2 automated tests (T): schema keys, Theme, modules and bar, on the offscreen platform.
#
# Environment: see tests/n1a/run.sh (QUICKSHELL, SHELL_DIR, N1A_QPA_PLATFORM).
# Needs: bash, coreutils, jq, grep, sed.
set -u

HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=../lib.sh
source "$HERE/../lib.sh"
clean() { sed 's/\x1b\[[0-9;]*m//g' "$LOG"; }

# =========================================================================
echo "N2 schema: defaults"
start defaults - - || exit 1
S=$(status)
check "monitors.default.height defaults to 42" '.config.monitors.default.height == 42' "$S"
check "default module lists (FR-BAR-02 subset)" \
    '.config.monitors.default.modules == {left:["workspaces"],center:["time","date"],right:["battery"]}' "$S"
check "theme.font defaults" '.config.theme.font == {family:"JetBrainsMono Nerd Font",size:16}' "$S"
check "modules.<id>.tone has no schema default" '.config.modules == {}' "$S"
stop

echo "N2 schema: valid values"
start valid config-n2-valid.json - || exit 1
S=$(status)
check "tone is accepted" '.config.modules.time.tone == "a" and .config.modules.battery.tone == "b"' "$S"
check "theme.font is accepted" '.config.theme.font == {family:"Monospace",size:20}' "$S"
check "no issues for valid values" '.errors == []' "$(errors)"
stop

echo "N2 schema: invalid values (warning, lower layer wins)"
start invalid config-n2-invalid.json - || exit 1
S=$(status)
E=$(errors)
check "invalid tone is dropped, valid sibling kept" '.config.modules.time == {} and .config.modules.date.tone == "c"' "$S"
check "invalid font family -> default" '.config.theme.font.family == "JetBrainsMono Nerd Font"' "$S"
check "out-of-range font size -> default" '.config.theme.font.size == 16' "$S"
check "one warning per invalid key (3)" '[.errors[] | select(.code == "invalid")] | length == 3' "$E"
check "the tone warning names the path" '.errors[] | select(.path == "modules.time.tone") | .rejected == "z"' "$E"
stop

echo
echo "N2: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
