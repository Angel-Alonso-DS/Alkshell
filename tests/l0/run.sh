#!/usr/bin/env bash
# L0 automated tests (T) of the launcher's applications and search, on the offscreen platform.
#
# Environment: see tests/n1a/run.sh. Needs: bash, coreutils, jq, grep, sed.
set -u

HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=../lib.sh
source "$HERE/../lib.sh"
clean() { sed 's/\x1b\[[0-9;]*m//g' "$LOG"; }
# Waits until the instance knows `n` entries.
wait_count() {
    local i
    for i in $(seq 1 100); do
        [ "$(ipc harness count)" = "$1" ] && return 0
        sleep 0.1
    done
    return 1
}
# finds <description> <query> <JSON array of names, in order>
finds() { check "$1" ".names == $3" "$(ipc harness search "$2")"; }

echo "FR-LAUN-02: which entries, and their order"
start search - - harness || exit 1
expect "seven entries: NoDisplay and Hidden are left out" wait_count 7
finds "no query: every entry, alphabetical without accents" "" '["Big Terminal","Éditeur Ñandú","Ter","Terminal","Timer","Xterm","Zed"]'
finds "order: exact, start of name, start of word, inside, skipped letters" "ter" '["Ter","Terminal","Big Terminal","Xterm","Éditeur Ñandú","Timer"]'
finds "case is ignored" "TERMINAL" '["Terminal","Big Terminal"]'
finds "letters skipped, in order, in the name" "trml" '["Big Terminal","Terminal"]'
finds "a keyword, contiguous" "console" '["Zed"]'
finds "keywords take no skipped letters" "cnsl" '[]'
finds "the generic name, contiguous" "text ed" '["Zed"]'
finds "accents are ignored in the entry" "editeur nandu" '["Éditeur Ñandú"]'
finds "...and in the query" "tímer" '["Timer"]'
finds "...and in keywords" "ecrire" '["Éditeur Ñandú"]'
finds "all words, in any order" "terminal big" '["Big Terminal"]'
finds "a word that matches nothing excludes the entry" "terminal nothing" '[]'

echo "FR-SEC-10: queries are not logged"
ipc harness search ALKMARK >/dev/null
sleep 0.3
expect "the marker is nowhere in the journal" bash -c '! grep -q ALKMARK <<<"$0"' "$(clean)"
check "...nor in the in-memory log" '. | tostring | contains("ALKMARK") | not' "$(errors)"
stop

echo "FR-SEC-11: limits"
FIX=$WORK/many
mkdir -p "$FIX/desktop"
for i in $(seq 1 205); do printf '[Desktop Entry]\nType=Application\nExec=true\nName=App %03d\n' "$i" >"$FIX/desktop/app$i.desktop"; done
start many - - harness || exit 1
expect "205 entries are read" wait_count 205
check "no query: 200 results" '.names | length == 200' "$(ipc harness search "")"
check "a query that matches them all: 200 results" '.names | length == 200' "$(ipc harness search app)"
check "a query of 129 characters stays at 128" '.length == 128' "$(ipc harness search "$(printf 'a%.0s' $(seq 1 129))")"
check "...and one of 128 is kept whole" '.length == 128' "$(ipc harness search "$(printf 'a%.0s' $(seq 1 128))")"
stop

echo "FR-LAUN-11: the warnings the memory tests allow"
ICON_W='  WARN qt.svg: /home/u/.local/share/icons/Theme/apps/scalable/x.svg:38:6: Could not resolve property: a'
MPRIS_W='  WARN quickshell.dbus.properties: QDBusError("com.github.altdesktop.playerctld.NoActivePlayer", "none")'
PORTAL_W="  WARN qt.qpa.services: Failed to register with host portal QDBusError(\"x\", \"App info not found for 'alkshell'\")"
logcheck() { printf '%s\n' "$@" >"$WORK/logcheck.log"; python3 "$HERE/logcheck.py" "$WORK/logcheck.log" >"$WORK/logcheck.out"; }
expect "icon and known warnings pass" logcheck '  INFO qml: fine' "$ICON_W" "$MPRIS_W" "$PORTAL_W"
expect "...and are counted apart" grep -qF 'icon file warnings (theme): 1' "$WORK/logcheck.out"
for w in '  WARN qml: something new' '  ERROR qml: broken' '  WARN qt.svg: /tmp/drawing.svg:1:1: Could not resolve property: a'; do
    # The verdict line, not just a non-zero status: a script that cannot run has one too.
    logcheck "$ICON_W" "$w"
    expect "fails: ${w:0:40}" grep -qF 'FAIL other warnings or errors: 1' "$WORK/logcheck.out"
done

echo
echo "passed: $PASS, failed: $FAIL"
[ "$FAIL" -eq 0 ]
