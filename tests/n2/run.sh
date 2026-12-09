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

# =========================================================================
echo "FR-BAR-01 (geometry only; FR-BAR-05 is a manual P test)"
if [ "$COMPOSITOR" = sway ]; then
    start geometry - - || exit 1
    S=$(status)
    check "one bar, as wide as the output minus the 4 px side margins, 42 px high" \
        '.bars | length == 1 and .[0].width == 1272 and .[0].height == 42' "$S"
    grab "$W/shot.ppm"
    G=$(python3 -I "$HERE/geometry.py" "$W/shot.ppm")
    check "screenshot: bar height is 42 +-1 px" '.bar_height >= 41 and .bar_height <= 43' "$G"
    check "screenshot: side margins are 4 px" '.left_margin == 4 and .right_margin == 4' "$G"
    stop
else
    echo "  skipped: needs COMPOSITOR=sway"
fi

echo "FR-CONF-19: configured font"
if [ -n "$FONTCONFIG_FILE" ]; then
    start font-present - - harness || exit 1
    F=$(ipc harness font)
    check "the resolved family equals the configured one" '.resolved == .configured and .configured == "JetBrainsMono Nerd Font"' "$F"
    check "U+E0B6 has a width greater than 0" '.width > 0' "$F"
    expect "no font warning is logged" bash -c '! sed "s/\x1b\[[0-9;]*m//g" "$0" | grep -qE "WARN.*\[theme\]"' "$LOG"
    stop
    cat >"$WORK/config-nofont.json" <<'JSON'
{ "version": 1, "theme": { "font": { "family": "No Such Font Family" } } }
JSON
    start font-absent "$WORK/config-nofont.json" - harness || exit 1
    F=$(ipc harness font)
    check "a missing family resolves to a different one" '.resolved != .configured' "$F"
    expect "the warning names both families" grep -qE 'WARN.*\[theme\] configured font "No Such Font Family" resolved to "[^"]+"' <<<"$(clean)"
    stop
else
    echo "  skipped: needs FONTCONFIG_FILE with the test font"
fi

echo
echo "N2: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
