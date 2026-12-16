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
check "default module lists: the reference bar, in its order (FR-BAR-02)" \
    '.config.monitors.default.modules == {left:["menu","workspaces","window"],center:["cputemp","memory","cpu","fade-out","power","fade-in","time","date","network","bluetooth"],right:["mpris","audio","backlight","battery","fade-out","notifications","powermenu"]}' "$S"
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
    # No ppd, SwayNC, PipeWire or NetworkManager in the test environment: the default lists would
    # leave their warnings, so this test (no problems, no indicator) uses lists without those modules.
    start geometry config-nopower.json - || exit 1
    S=$(status)
    check "FR-CONF-07: without problems the indicator is not shown" '.bars[0].indicator.visible == false and .bars[0].indicator.count == 0' "$S"
    check "one bar, as wide as the output minus the 4 px side margins, 42 px high" \
        '.bars | length == 1 and .[0].width == 1272 and .[0].height == 42' "$S"
    grab "$W/shot.ppm"
    G=$(python3 -I "$HERE/geometry.py" "$W/shot.ppm")
    check "screenshot: bar height is 42 +-1 px" '.bar_height >= 41 and .bar_height <= 43' "$G"
    check "screenshot: side margins are 4 px" '.left_margin == 4 and .right_margin == 4' "$G"
    expect "FR-COMP-11: the log names the renderer (Software by default)" grep -q "\[shell\] renderer: Software" <<<"$(clean)"
    stop

    echo "FR-CONF-18 / S1: icon theme warning"
EXTRA_ENV=(QS_ICON_THEME=NoSuchIconTheme)
start icon-missing - - || exit 1
expect "a missing theme logs a warning and the shell keeps running" grep -qE 'WARN.*\[icons\] icon theme "NoSuchIconTheme" not found' <<<"$(clean)"
alive && ok "the process is alive" || bad "the process died"
stop
EXTRA_ENV=(QS_ICON_THEME=TestTheme)
W_ICONS=$WORK/icons-present
mkdir -p "$W_ICONS/icons/TestTheme"
printf '[Icon Theme]\nName=TestTheme\nDirectories=\n' >"$W_ICONS/icons/TestTheme/index.theme"
EXTRA_ENV+=(XDG_DATA_DIRS="$W_ICONS")
start icon-present - - || exit 1
expect "an existing theme (found in XDG_DATA_DIRS) logs no warning" bash -c '! sed "s/\x1b\[[0-9;]*m//g" "$0" | grep -qE "WARN.*\[icons\]"' "$LOG"
expect "and says it was found" grep -q '\[icons\] icon theme "TestTheme" found' <<<"$(clean)"
stop
EXTRA_ENV=(QS_ICON_THEME=a/b)
start icon-invalid - - || exit 1
expect "a theme name with a slash is rejected with a warning" grep -qE 'WARN.*\[icons\] icon theme "a/b" is not a valid' <<<"$(clean)"
stop
EXTRA_ENV=()

echo "FR-CONF-07: configuration errors never leave the shell without a bar"
    cat >"$WORK/config-broken.json" <<'JSON'
{ "version": 1, "profile": "nope", "monitors": { "default": { "height": "tall", "modules": { "left": ["ghost"] } } }
JSON
    start broken "$WORK/config-broken.json" - || exit 1
    check "FR-CONF-07: a corrupt config.json is an error, so the indicator is critical" \
        '.bars[0].indicator.visible == true and .bars[0].indicator.level == "critical"' "$(status)"
    check "a corrupt config.json still gives one bar, with the default height" '(.bars | length) == 1 and .bars[0].height == 42' "$(status)"
    check "the errors are listed over IPC" '[.errors[] | .code] | index("corrupt") != null' "$(errors)"
    expect "the error is in the log" grep -qE 'ERROR.*\[config\] config.json: invalid JSON' <<<"$(clean)"
    stop
    cat >"$WORK/config-invalid.json" <<'JSON'
{ "version": 1, "profile": "nope", "monitors": { "default": { "height": "tall", "modules": { "left": ["ghost"] } } } }
JSON
    start invalid "$WORK/config-invalid.json" - || exit 1
    check "invalid values and an unknown module still give a bar, with defaults" '(.bars | length) == 1 and .bars[0].height == 42' "$(status)"
    S=$(status)
    E=$(errors_raw) # the indicator counts everything, the power warning included
    check "FR-CONF-07: the indicator exists, as a warning, and counts what shell errors lists" \
        '(.bars[0].indicator.visible == true) and (.bars[0].indicator.level == "warning")' "$S"
    N=$(jq '.errors | length' <<<"$E")
    check "the indicator count is $N" ".bars[0].indicator.count == $N and $N > 0" "$S"
    check "invalid keys and the discarded module are listed over IPC" '([.errors[] | .code] | sort | unique) == ["invalid","unknown-module"]' "$(errors)"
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

# =========================================================================
echo "FR-BAR-05: divider sequence with fake modules of known tones"
HARNESS_DIR=$HERE/harness-modules
A='"#0a131d"' B='"#122131"' C='"#1c2d3e"' T='"#00000000"'
CAP_L='\uE0B6' CAP_R='\uE0B4' FADE_OUT='\u2593\u2592' FADE_IN='\u2592\u2593'
# opening <n> <name> <glyph> <colour> <behind>, closing <n> <name> <glyph> <colour>, on the zone in $Z.
opening() { check "$2" ".blocks[$1].open == {glyph: \"$3\", color: $4, background: $5}" "$Z"; }
closing() { check "$2" ".blocks[$1].close.glyph == \"$3\"${4:+ and .blocks[$1].close.color == $4}" "$Z"; }
start zones config-zones.json - harness || exit 1
sleep 0.5
Z=$(ipc harness zone left)
check "left: all shown, tones a b c from the module defaults" '[.blocks[] | select(.shown) | .tone] == ["a","b","c"]' "$Z"
opening 0 "left: opens with U+E0B6 in the first tone over nothing" "$CAP_L" "$A" "$T"
opening 1 "left: between neighbours U+E0B6, next tone over the previous one" "$CAP_L" "$B" "$A"
opening 2 "left: second neighbour" "$CAP_L" "$C" "$B"
closing 0 "left: no closing inside the group" ""
closing 2 "left: closes with U+E0B4 in the last tone" "$CAP_R" "$C"
Z=$(ipc harness zone center)
check "center: a block that is not available is dropped from the group" '[.blocks[] | select(.shown) | .id] == ["fa","fc"] and ([.blocks[] | select(.id == "hidden")] | .[0].shown == false)' "$Z"
opening 2 "center: the neighbours join as if it did not exist" "$CAP_L" "$C" "$A"
closing 2 "center: closes in the last shown tone" "$CAP_R" "$C"
Z=$(ipc harness zone right)
opening 1 "right: a hidden first block does not open the group; the next one does" "$CAP_L" "$B" "$T"
opening 2 "right: modules.<id>.tone overrides the module's default tone" "$CAP_L" "$C" "$B"
closing 2 "right: closing divider" "$CAP_R" "$C"
check "each fake module is reported once to Modules (an unavailable one still loads)" '.modules == ["fa","fb","fc","fd","hidden"]' "$(status)"
stop

echo "FR-BAR-05: fade-out, fade-in and tone none"
start groups config-groups.json - harness || exit 1
sleep 0.5
Z=$(ipc harness zone left)
closing 1 "fade-out closes the group with ▓▒ in its last tone" "$FADE_OUT" "$B"
opening 2 "the isolated block opens with U+E0B6" "$CAP_L" "$C" "$T"
closing 2 "and closes with U+E0B4" "$CAP_R" "$C"
opening 3 "fade-in opens the next group with ▒▓" "$FADE_IN" "$A" "$T"
opening 4 "in that group U+E0B4 between neighbours, previous tone over the next" "$CAP_R" "$A" "$B"
closing 4 "which closes with U+E0B4" "$CAP_R" "$B"
Z=$(ipc harness zone center)
check "marks beside a hidden module go with it: one group" '[.blocks[] | select(.shown) | .open.glyph] == ["\uE0B6","\uE0B6","\uE0B6"] and [.blocks[] | select(.shown) | .close.glyph] == ["","","\uE0B4"]' "$Z"
Z=$(ipc harness zone right)
check "tone none: no dividers, no background" '[.blocks[] | select(.tone == "none") | [.open.glyph, .close.glyph, .background]] == [["","","#00000000"],["","","#00000000"]]' "$Z"
closing 0 "the group before a flat block closes with U+E0B4" "$CAP_R" "$A"
opening 2 "and the one after it opens with U+E0B6" "$CAP_L" "$C" "$T"
closing 2 "a fade-out before a flat block is drawn" "$FADE_OUT" "$C"
check "only the unknown id is reported, not the reserved words" '[.errors[] | select(.code == "unknown-module") | .module] == ["nope"]' "$(errors_raw)"
stop

echo "FR-BAR-05: a fade-out and a fade-in with no shown block between them are both ignored"
start joined config-joined.json - harness || exit 1
sleep 0.5
for zone in "left:a hidden module between" "right:nothing between"; do
    Z=$(ipc harness zone "${zone%%:*}")
    check "${zone#*:}: one group" '[.blocks[] | select(.shown) | [.open.glyph, .close.glyph]] == [["\uE0B6",""],["\uE0B6","\uE0B4"]]' "$Z"
    check "${zone#*:}: joined with the normal divider" '[.blocks[] | select(.shown)][1].open | .color == "#122131" and .background == "#0a131d"' "$Z"
done
Z=$(ipc harness zone center)
check "with a shown block between, both marks stay" '[.blocks[] | select(.shown) | [.open.glyph, .close.glyph]] == [["\uE0B6","\u2593\u2592"],["\uE0B6","\uE0B4"],["\u2592\u2593","\uE0B4"]]' "$Z"
stop

echo "FR-BAR-04: without a Hyprland session the Workspaces adapter is unavailable and the module is hidden"
start ws-nohypr - - harness || exit 1
W_STATE=$(ipc harness workspacesState)
check "available is false and ready is false" '.available == false and .ready == false' "$W_STATE"
check "forMonitor is empty" '.list == []' "$W_STATE"
check "the workspaces module is loaded and reports itself unavailable (the block hides)" '.module == {available: false, shown: []}' "$W_STATE"
expect "Hyprland is never touched: no connection attempt in the log" bash -c '! grep -q "HYPRLAND_INSTANCE_SIGNATURE" "$1"' _ "$LOG"
stop

echo "FR-BAR-02: time and date formats (injected time)"
start logic - - harness || exit 1
L() { ipc harness logic "$1" "$2"; }
check "time: <icon> HH:mm with zero padding" '. == "\uF43A 07:05"' "$(L timeText '{"a":[2026,12,9,7,5]}')"
check "time: 23:59" '. == "\uF43A 23:59"' "$(L timeText '{"a":[2026,1,1,23,59]}')"
check "date: leading space, <icon> dd-MM" '. == " \udb83\ude17 09-12"' "$(L dateText '{"a":[2026,12,9,7,5]}')"
check "date: 1 January" '. == " \udb83\ude17 01-01"' "$(L dateText '{"a":[2026,1,1,0,0]}')"

echo "FR-BAR-02: battery icon table and states (simulated values)"
# Icons from empty to full (U+F008E U+F007B ... U+F0079), as UTF-16 surrogate pairs for jq.
ICONS='["\udb80\udc8e","\udb80\udc7b","\udb80\udc7c","\udb80\udc7d","\udb80\udc7e","\udb80\udc7f","\udb80\udc80","\udb80\udc81","\udb80\udc82","\udb80\udc79"]'
for pair in 0:0 5:0 9:0 10:1 19:1 20:2 55:5 89:8 90:9 95:9 100:9; do
    pct=${pair%%:*}
    idx=${pair##*:}
    check "icon index for $pct% is $idx" ".icon == $ICONS[$idx] and .percent == $pct" "$(L battery "{\"a\":[$(awk "BEGIN{print $pct/100}"),false]}")"
done
check "charging: icon U+F0241 and charging colour, whatever the level" \
    '.icon == "\udb80\ude41" and .tone == "charging"' "$(L battery '{"a":[0.05,true]}')"
check "<= 10%: critical" '.tone == "critical"' "$(L battery '{"a":[0.10,false]}')"
check "11%: warning" '.tone == "warning"' "$(L battery '{"a":[0.11,false]}')"
check "<= 20%: warning" '.tone == "warning"' "$(L battery '{"a":[0.20,false]}')"
check "21%: normal" '.tone == "normal"' "$(L battery '{"a":[0.21,false]}')"
check "text format" '.text | endswith(" 42%")' "$(L battery '{"a":[0.42,false]}')"

echo "FR-BAR-04: workspaces (plain objects)"
WS='[{"id":3,"monitor":{"name":"A"}},{"id":1,"monitor":{"name":"A"}},{"id":2,"monitor":{"name":"B"}},{"id":-98,"monitor":{"name":"A"}},{"id":4,"monitor":null}]'
check "only the monitor's workspaces, ordered by id, special ones left out" '. == [1,3]' "$(L workspacesOf "{\"a\":[$WS,\"A\"]}")"
check "the adapter normalizes each entry to { id, active, focused }" \
    '. == [{id:1,active:false,focused:false},{id:3,active:true,focused:true}]' \
    "$(L workspaceList '{"a":[[{"id":3,"active":true,"focused":true,"monitor":{"name":"A"},"name":"<b>x</b>"},{"id":1,"monitor":{"name":"A"}}],"A"]}')"
check "the other monitor" '. == [2]' "$(L workspacesOf "{\"a\":[$WS,\"B\"]}")"
check "focused: U+EA71, large" '.glyph == "\uEA71" and .state == "focused"' "$(L workspaceLook '{"a":[{"focused":true,"active":true}]}')"
check "visible on another monitor: U+EA71, text colour" '.glyph == "\uEA71" and .state == "visible"' "$(L workspaceLook '{"a":[{"focused":false,"active":true}]}')"
check "idle: U+EC07" '.glyph == "\uEC07" and .state == "idle"' "$(L workspaceLook '{"a":[{"focused":false,"active":false}]}')"
check "click expression is the Lua dispatch" '. == "hl.dsp.focus({ workspace = 7 })"' "$(L focusExpression '{"a":[7]}')"
check "a non-integer id yields no expression" '. == null' "$(L focusExpression '{"a":["7; reboot"]}')"
check "an id <= 0 yields no expression" '. == null' "$(L focusExpression '{"a":[0]}')"
stop

echo "Theme: the bundled profile cannot be read (missing, or a directory where the file should be) -> built-in values and an error in the log"
HARNESS_DIR=$HERE/harness
SAVED_SHELL_DIR=$SHELL_DIR
for variant in missing unreadable; do
    SHELL_DIR=$WORK/shell-$variant
    mkdir -p "$SHELL_DIR"
    cp -r "$SAVED_SHELL_DIR/." "$SHELL_DIR/"
    chmod -R u+w "$SHELL_DIR"
    if [ "$variant" = missing ]; then rm "$SHELL_DIR/theme/profiles/balanced.json"; else rm "$SHELL_DIR/theme/profiles/balanced.json" && mkdir "$SHELL_DIR/theme/profiles/balanced.json"; fi
    start "profile-$variant" - - harness || exit 1
    T=$(ipc harness theme)
    check "$variant: the shell still starts with the configured profile id" '.profile == "balanced"' "$T"
    check "$variant: built-in values (transparency 0.2, animations on, shadows off)" \
        '.values == {animations:{enabled:true,intensity:0.5,durationScale:1},transparency:0.2,shadows:{enabled:false}} and .barOpacity == 0.8' "$T"
    expect "$variant: the error is in the log" grep -qE 'ERROR.*\[theme\] profile balanced cannot be read \(error [^)]*\); using built-in values' <<<"$(clean)"
    stop
done
SHELL_DIR=$SAVED_SHELL_DIR

echo
echo "N2: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
