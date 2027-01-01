#!/usr/bin/env bash
# L0 automated tests (T) of the launcher's popout on a headless sway: the real shell plus a `harness`
# IPC target in a throwaway copy of shell/. Keys and text go through the same functions the field
# calls; the real keyboard is tests/l0/keys.py (nested Hyprland).
#
# Environment: see tests/n1a/run.sh, with COMPOSITOR=sway.
set -u

HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=../lib.sh
source "$HERE/../lib.sh"
clean() { sed 's/\x1b\[[0-9;]*m//g' "$LOG"; }

mkdir -p "$WORK/harness"
python3 - "$SHELL_DIR" "$WORK/harness" "$HERE" <<'PY'
import sys
shell, out, here = sys.argv[1:4]
s = open(shell + "/shell.qml").read().replace("import Quickshell\n", "import Quickshell\nimport Quickshell.Io\n", 1)
i = s.rindex("}")
open(out + "/shell.qml", "w").write(s[:i].rstrip("\n") + "\n" + open(here + "/popout-harness.qml").read() + "}\n")
PY
HARNESS_DIR=$WORK/harness
STUB_BIN=$ROOT/tests/n1b/bin
STUB_LOG=$WORK/stub.log

# The entries of tests/l0/fixtures plus two icons: a file that exists and one that does not.
FIX=$WORK/fix
mkdir -p "$FIX/desktop"
cp --no-preserve=mode "$HERE"/fixtures/desktop/*.desktop "$FIX/desktop/"
printf 'P6 4 4 255\n%048d' 0 >"$WORK/icon.ppm"
printf '[Desktop Entry]\nType=Application\nExec=true\nName=Aa with icon\nIcon=%s\n' "$WORK/icon.ppm" >"$FIX/desktop/aa.desktop"
printf '[Desktop Entry]\nType=Application\nExec=true\nName=Ab bad icon\nIcon=%s\n' "$WORK/none.png" >"$FIX/desktop/ab.desktop"

BASE='"version": 1, "monitors": {"default": {"modules": {"left": ["workspaces"], "center": ["time"], "right": []}}}'
config() { printf '{ %s%s }' "$BASE" "${2:-}" >"$WORK/$1.json"; echo "$WORK/$1.json"; }
popout() { ipc harness popout; }
# Waits until `jq -e <filter>` holds for what the popout shows.
shows() {
    local i
    for i in $(seq 1 50); do
        popout | jq -e "$1" >/dev/null 2>&1 && return 0
        sleep 0.1
    done
    return 1
}
key() { ipc harness key "$1" >/dev/null; }
query() { ipc harness type "$1" >/dev/null; }
selected() { popout | jq '.rows.selected'; }
# moves <key> <expected index>
moves() {
    key "$1"
    local got
    got=$(selected)
    [ "$got" = "$2" ] && ok "$1 -> cell $2" || bad "$1 -> cell $2" "got $got"
}

echo "FR-LAUN-09 / FR-MENU-08: the popout, with no menu module in the bar"
EXTRA_ENV=(STUB_LOG="$STUB_LOG" ALKSHELL_DEBUG=1)
lists() { grep -c '\[launcher\] application list:' <<<"$(clean)"; }
start base "$(config base)" - harness || exit 1
check "popout open launcher over IPC" '.ok == true and .id == "launcher"' "$(ipc popout open launcher '')"
expect "the grid lists the nine entries" shows '.rows.count == 9'
S=$(popout)
check "title, width 544, 5x3 cells of 104x100, icons of 44" \
    '.title == "Applications" and .width == 544 and .rows.grid == {columns:5,rows:3,cellWidth:104,cellHeight:100,iconSize:44}' "$S"
check "alphabetical, first cell selected" '.rows.names[0:3] == ["Aa with icon","Ab bad icon","Big Terminal"] and .rows.selected == 0' "$S"
expect "an icon is drawn; a missing or unreadable one is the generic glyph" shows '.rows.icons[0:3] == ["image","glyph","glyph"]'
expect "centred on the bar, attached to its bottom edge" grep -qE 'geometry id=launcher .* popout=368,42,544,' <<<"$(clean)"

echo "FR-LAUN-05: the grid's keys (9 entries, 5 columns)"
expect "the list reaches the grid once, not once per application" test "$(lists)" = 1
moves Right 1
moves Down 6
moves Down 6
moves Up 1
moves Up 1
moves Next 2
moves Previous 1
moves Left 0
moves Left 0
moves Previous 0
for _ in 1 2 3 4; do key Right; done
moves Down 8
moves Next 8

# The list is read again (a new entry that sorts last): the selection stays.
printf '[Desktop Entry]\nType=Application\nExec=true\nName=Zz new\n' >"$W/data/applications/zz.desktop"
expect "a list read again keeps the selection" shows '.rows.count == 10 and .rows.selected == 8'
rm "$W/data/applications/zz.desktop"
expect "...also when it shrinks" shows '.rows.count == 9 and .rows.selected == 8'
expect "each reading of the list reaches the grid once" test "$(lists)" = 3

echo "FR-LAUN-02 / FR-SEC-10: typing"
query ter
expect "typing filters and goes back to the first result" shows '.rows.selected == 0 and .rows.names[0:3] == ["Ter","Terminal","Big Terminal"]'
query zzzz
expect "no results: the message" shows '.rows.count == 0 and .rows.empty'
key Return
sleep 0.3
check "Enter with no results does nothing" '. != null and .id == "launcher"' "$(popout)"
query ALKMARK
expect "the query stays in the field" shows '.rows.query == "ALKMARK"'
query "$(printf 'a%.0s' $(seq 1 129))"
expect "the field keeps 128 characters (FR-SEC-11)" shows '.rows.query | length == 128'

echo "FR-LAUN-05 / 07: Enter launches and closes; Escape closes"
: >"$STUB_LOG"
query zed
shows '.rows.count == 1' >/dev/null
key Return
expect "the selected entry is launched" grep -q -- '--unit=app-alkshell-other@' "$STUB_LOG"
expect "and the popout is closed" shows '. == null'
ipc popout open launcher '' >/dev/null
expect "it opens again with an empty field" shows '.rows.query == "" and .rows.count == 9'
key Escape
expect "Escape closes it" shows '. == null'
expect "the marker is nowhere in the journal" bash -c '! grep -q ALKMARK <<<"$0"' "$(clean)"
# Expected: the unreadable icon of the fixture, and no focus grab on sway.
expect "no other warnings or errors of the launcher" bash -c '! grep -E "(WARN|ERROR).*(launcher|Launcher)" <<<"$0" | grep -vE "Cannot open: file://.*/none.png|focus grab is not active"' "$(clean)"
stop

echo "FR-MENU-03: a popout closed by a key waits for the release"
start release "$(config release)" - harness || exit 1
down() { ipc harness down "$1" >/dev/null; }
up() { ipc harness up "$1" >/dev/null; }
is_open() { test "$(status | jq -r '.popout.id // ""')" = launcher; }
ipc launcher open '' >/dev/null
down 9; key Escape
sleep 0.5
expect "Esc down: still open" is_open
up 9
expect "released: closed" bash -c '! "$@"' _ test "$(status | jq -r '.popout.id // ""')" = launcher
ipc launcher open '' >/dev/null
down 40; down 9; key Escape; up 9
expect "another key still down: still open" is_open
up 40
expect "every key released: closed" test "$(status | jq -r '.popout.id // ""')" = ""
ipc launcher open '' >/dev/null
down 9; key Escape
sleep 2.5
expect "a release that never comes: closed after 1.5 s" test "$(status | jq -r '.popout.id // ""')" = ""
ipc launcher open '' >/dev/null
down 9; key Escape
for _ in $(seq 1 7); do sleep 1; down 9; done
expect "a key that repeats keeps it open" is_open
for _ in $(seq 1 5); do sleep 1; down 9; done
expect "...but not beyond 10 s" test "$(status | jq -r '.popout.id // ""')" = ""
ipc launcher open '' >/dev/null
down 9; key Escape
ipc launcher close >/dev/null
ipc launcher open '' >/dev/null
sleep 2
expect "a close over IPC does not wait, nor leave the next one closing" is_open
stop

echo "FR-LAUN-01: the launcher IPC target"
start ipc "$(config ipc)" - harness || exit 1
open_id() { status | jq -r '.popout.id // ""'; }
check "toggle opens it" '.ok == true and .id == "launcher"' "$(ipc launcher toggle '')"
expect "it is open" test "$(open_id)" = launcher
check "open while open changes nothing" '.ok == true and .id == "launcher"' "$(ipc launcher open apps)"
expect "...and it stays open" test "$(open_id)" = launcher
check "toggle closes it" '.ok == true and .closed == true' "$(ipc launcher toggle apps)"
expect "it is closed" test "$(open_id)" = ""
check "open" '.ok == true' "$(ipc launcher open '')"
check "close" '.ok == true and .closed == true' "$(ipc launcher close)"
check "close with nothing open" '.ok == true and .closed == false' "$(ipc launcher close)"
check "an unknown mode is refused" '.ok == false' "$(ipc launcher toggle windows)"
expect "...and changes nothing" test "$(open_id)" = ""
ipc popout open date '' >/dev/null
check "close leaves another popout alone" '.closed == false' "$(ipc launcher close)"
expect "the calendar is still open" test "$(open_id)" = date
ipc launcher open '' >/dev/null
expect "the launcher replaces it" test "$(open_id)" = launcher
stop

echo "FR-BAR-04: the menu button"
BAR='"version": 1, "monitors": {"default": {"modules": {"left": ["menu", "workspaces"], "center": ["time"], "right": []}}}'
printf '{ %s }' "$BAR" >"$WORK/menu.json"
start menu "$WORK/menu.json" - harness || exit 1
open_id() { status | jq -r '.popout.id // ""'; }
ipc harness tap menu >/dev/null
expect "a click opens the launcher" test "$(open_id)" = launcher
expect "under the button, moved in from the bar's edge (FR-MENU-08)" grep -qE 'geometry id=launcher .* module=[0-9,]+ popout=4,42,544,' <<<"$(clean)"
ipc harness tap menu >/dev/null
expect "a second click closes it" test "$(open_id)" = ""
check "menu.activate opens it" '.ok == true' "$(ipc menu activate)"
expect "centred, with no button" grep -qE 'geometry id=launcher .* module=none popout=368,42,544,' <<<"$(clean)"
stop
printf '{ %s, "modules": {"menu": {"action": {"type": "exec", "argv": ["touch", "%s/menu-ran"]}}} }' "$BAR" "$WORK" >"$WORK/menuexec.json"
start menuexec "$WORK/menuexec.json" - harness || exit 1
ipc harness tap menu >/dev/null
expect "a configured exec action has priority on the click" grep -qF '[module:menu] exec action ["touch"' <<<"$(clean)"
ipc menu activate >/dev/null
sleep 0.3
expect "...and on menu.activate" test "$(grep -cF '[module:menu] exec action' <<<"$(clean)")" = 2
expect "and the launcher does not open" test "$(open_id)" = ""
stop

echo "FR-BAR-06: the launcher over a hidden bar"
open_id() { status | jq -r '.popout.id // ""'; }
reserved() {
    SWAYSOCK=$(ls "$SWAY_RUN"/sway-ipc.*.sock | head -1) "$(dirname "$SWAY")/swaymsg" -t get_workspaces -r | jq '[.[] | select(.output == "HEADLESS-1")][0].rect.y'
}
# bar <description> <shown> <on screen>
bar() {
    local i
    for i in $(seq 1 20); do
        status | jq -e ".bars[0].visible == $2 and .bars[0].mapped == $3" >/dev/null && { ok "$1"; return; }
        sleep 0.05
    done
    bad "$1" "bar: $(status | jq -c '.bars[0] | {visible, mapped}')"
}
CENTRED='geometry id=launcher .* module=none popout=368,42,544,'
start hidden "$(config hidden ', "monitors": {"default": {"visibility": "onDemand", "modules": {"left": ["workspaces"], "center": ["time"], "right": []}}}')" - harness || exit 1
bar "onDemand: hidden" false false
check "a popout of another module is still refused" '.ok == false' "$(ipc popout open date '')"
check "the launcher opens" '.ok == true' "$(ipc launcher open '')"
bar "...showing the bar" false true
sleep 0.5
check "without reserving space" '. == 0' "$(reserved)"
expect "centred, although the bar had no size yet" grep -qE "$CENTRED" <<<"$(clean)"
ipc launcher close >/dev/null
bar "closing hides it at once" false false
ipc launcher open '' >/dev/null
check "bar.open with the launcher open" '.ok == true and .visible == true' "$(ipc bar open '')"
sleep 0.5
check "reserves the space" '. == 42' "$(reserved)"
expect "and leaves the launcher open" test "$(open_id)" = launcher
ipc launcher close >/dev/null
bar "and the bar stays" true true
ipc launcher open '' >/dev/null
check "bar.close" '.ok == true and .visible == false' "$(ipc bar close '')"
expect "closes the launcher too" test "$(open_id)" = ""
bar "and hides the bar" false false
ipc launcher open '' >/dev/null
check "after bar.close the launcher shows it again" '.ok == true' "$(ipc bar close '')"
bar "bar.close closes both when the bar was already hidden" false false
expect "nothing is open" test "$(open_id)" = ""
stop
start auto "$(config auto ', "monitors": {"default": {"visibility": "auto", "hideDelay": 1500, "modules": {"left": ["workspaces"], "center": ["time"], "right": []}}}')" - harness || exit 1
ipc launcher open '' >/dev/null
bar "auto: the launcher shows the bar" false true
sleep 2
bar "and it stays past hideDelay while open" false true
ipc launcher close >/dev/null
bar "after closing it is still there" true true
sleep 2
bar "and hides after hideDelay" false false
check "with no space ever reserved" '. == 0' "$(reserved)"
stop

echo "FR-LAUN-02: launcher.hidden"
start nohidden "$(config nohidden ', "launcher": {"hidden": ["exact", "aa", "no-such-entry"]}')" - harness || exit 1
ipc launcher open '' >/dev/null
expect "the listed entries are not shown" shows '.rows.count == 7 and (.rows.names | index("Aa with icon") == null and index("Ter") == null)'
query ter
expect "nor found by typing" shows '.rows.count > 0 and (.rows.names | index("Ter") == null) and .rows.names[0] == "Terminal"'
expect "an id with no entry is not an error" bash -c '! grep -E "(WARN|ERROR).*(hidden|no-such-entry)" <<<"$0"' "$(clean)"
stop

echo "FR-LAUN-09: names are not split inside a word"
mkdir -p "$WORK/names/desktop"
printf '[Desktop Entry]\nType=Application\nExec=true\nName=Electroencefalografistas de red\n' >"$WORK/names/desktop/long.desktop"
printf '[Desktop Entry]\nType=Application\nExec=true\nName=Red avanzada\n' >"$WORK/names/desktop/short.desktop"
OLD_FIX=$FIX
FIX=$WORK/names
start names "$(config names)" - harness || exit 1
ipc launcher open '' >/dev/null
expect "both entries are drawn" shows '.rows.labels | length == 2 and all(. != null)'
S=$(popout)
check "a word that does not fit ends in an ellipsis; the next ones follow" \
    '.rows.labels[0] | (.text | test("^Electro[a-z]*… de red$")) and .lines == 2 and .width <= .room' "$S"
check "words that fit are untouched" '.rows.labels[1].text == "Red avanzada"' "$S"
stop
FIX=$OLD_FIX

echo "FR-LAUN-09: the grid follows config.json"
start grid "$(config grid ', "launcher": {"grid": {"columns": 4, "rows": 2, "cellWidth": 120, "iconSize": 32}}, "popouts": {"launcher": {"width": 300}}')" - harness || exit 1
ipc popout open launcher '' >/dev/null
expect "columns, rows, cell and icon sizes" shows '.rows.grid == {columns:4,rows:2,cellWidth:120,cellHeight:100,iconSize:32}'
check "a width narrower than the grid is ignored" '.width == 504' "$(popout)"
expect "...with a warning" grep -qE 'WARN.*popouts\.launcher\.width 300 is narrower' <<<"$(clean)"
stop
start wide "$(config wide ', "popouts": {"launcher": {"width": 700}}')" - harness || exit 1
ipc popout open launcher '' >/dev/null
expect "a wider one is used" shows '.width == 700 and .rows.grid.columns == 5'
stop

echo
echo "passed: $PASS, failed: $FAIL"
[ "$FAIL" -eq 0 ]
