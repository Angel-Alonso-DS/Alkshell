#!/usr/bin/env bash
# P test of FR-CONF-07 (not part of `nix flake check`): the problems indicator on a real bar.
#
# Starts a TEMPORARY instance of the installed alkshell in your Hyprland session, with a test
# config.json that has an unknown module and an invalid value, so the bar shows the indicator
# (U+F071 and a count, as a warning). Your real config.json, state.json and the running alkshell
# unit are not touched. The temporary bar stacks with the real one (two layer surfaces anchored at
# the top: Hyprland places the second below the first). When you press Enter (or after HOLD seconds
# without a terminal) the instance is stopped and everything it created is removed.
#
#   indicator-local.sh          warnings: unknown module `ghost` + `monitors.default.height = "tall"`
#   indicator-local.sh error    a corrupt config.json instead: the indicator is critical (error)
#
# How Alkshell finds its files, and what isolates this instance:
#   config.json  $XDG_CONFIG_HOME/alkshell/config.json (~/.config when the variable is unset or
#                empty; core/Config.qml). Here XDG_CONFIG_HOME points to a temporary directory.
#   state.json   `//@ pragma StateDir $BASE/alkshell` makes it $XDG_STATE_HOME/alkshell/state.json.
#                Here XDG_STATE_HOME is temporary, so the real state is not read or written.
#   cache        XDG_CACHE_HOME is temporary (Quickshell's crash reports would go there).
#   IPC          Quickshell registers every instance under $XDG_RUNTIME_DIR/quickshell/by-id/<id>.
#                The real and the temporary instance run the same package, so a plain
#                `alkshell ipc call` is ambiguous; this script always selects the temporary one
#                with `quickshell ipc --pid <pid>` (the wrapper pins QS_CONFIG_PATH, which cannot
#                be combined with --pid, hence the quickshell binary behind it).
#   Not isolated: HOME, XDG_DATA_* (the icon theme lookup), WAYLAND_DISPLAY and XDG_RUNTIME_DIR
#                (needed to show the bar), and the QS_ICON_THEME / ALKSHELL_RENDERER the wrapper
#                defaults (hicolor, software), which may differ from the unit's.
set -u

MODE=${1:-warnings}
HOLD=${HOLD:-30}
PASS=0
FAIL=0
PID=""
TMP=""
ok() { PASS=$((PASS + 1)); echo "  ok   $1"; }
bad() { FAIL=$((FAIL + 1)); echo "  FAIL $1"; shift; for l in "$@"; do echo "       $l"; done; }

case $MODE in
warnings | error) ;;
*)
    echo "usage: $0 [warnings|error]   (HOLD=<seconds> when there is no terminal)" >&2
    exit 64
    ;;
esac

cleanup() {
    if [ -n "$PID" ] && kill -0 "$PID" 2>/dev/null; then
        # Orderly exit first, then the signal.
        "$QS" kill --pid "$PID" >/dev/null 2>&1
        for _ in $(seq 1 30); do kill -0 "$PID" 2>/dev/null || break; sleep 0.1; done
        kill "$PID" 2>/dev/null
        wait "$PID" 2>/dev/null
    fi
    [ -n "$TMP" ] && rm -rf "$TMP"
    echo "temporary instance stopped and $TMP removed"
}
trap cleanup EXIT

if [ -z "${WAYLAND_DISPLAY:-}" ] || [ -z "${XDG_RUNTIME_DIR:-}" ]; then
    echo "run it inside your Hyprland session (WAYLAND_DISPLAY and XDG_RUNTIME_DIR are needed)" >&2
    exit 2
fi
ALKSHELL=$(command -v alkshell) || {
    echo "alkshell is not in PATH" >&2
    exit 2
}
QS=$(grep -o '/nix/store/[^ "]*/bin/quickshell' "$ALKSHELL" | head -1)
if [ -z "$QS" ] || [ ! -x "$QS" ]; then
    echo "could not find the quickshell binary behind $ALKSHELL" >&2
    exit 2
fi

TMP=$(mktemp -d "${TMPDIR:-/tmp}/n2-indicator.XXXXXX")
mkdir -p "$TMP/config/alkshell" "$TMP/state" "$TMP/cache"
if [ "$MODE" = error ]; then
    printf '%s\n' '{ "version": 1, "monitors": { "default": ' >"$TMP/config/alkshell/config.json"
else
    cat >"$TMP/config/alkshell/config.json" <<'JSON'
{
  "version": 1,
  "monitors": {
    "default": {
      "height": "tall",
      "modules": { "left": ["workspaces", "ghost"], "center": ["time", "date"], "right": ["battery"] }
    }
  }
}
JSON
fi
echo "temporary instance: config $TMP/config/alkshell/config.json (mode: $MODE)"

XDG_CONFIG_HOME="$TMP/config" XDG_STATE_HOME="$TMP/state" XDG_CACHE_HOME="$TMP/cache" \
    "$ALKSHELL" >"$TMP/shell.log" 2>&1 &
PID=$!
ipc() { "$QS" ipc --pid "$PID" call "$@"; }

STATUS=""
for _ in $(seq 1 150); do
    STATUS=$(ipc shell status 2>/dev/null) && jq -e '.ok == true and (.bars | length) > 0' <<<"$STATUS" >/dev/null 2>&1 && break
    STATUS=""
    sleep 0.1
done
if [ -z "$STATUS" ]; then
    bad "the temporary instance did not show a bar in 15 s" "$(sed 's/\x1b\[[0-9;]*m//g' "$TMP/shell.log" | tail -8)"
    echo "passed: $PASS, failed: $FAIL"
    exit 1
fi
ok "the temporary bar exists (pid $PID): $(jq -c '[.bars[] | {screen, width, height}]' <<<"$STATUS")"

ERRORS=$(ipc shell errors)
N=$(jq '.errors | length' <<<"$ERRORS")
if [ "$MODE" = error ]; then
    jq -e '[.errors[] | .code] | index("corrupt") != null' <<<"$ERRORS" >/dev/null && ok "shell errors lists the corrupt config.json" || bad "no \"corrupt\" entry" "$ERRORS"
    jq -e '.bars[0].indicator.visible == true and .bars[0].indicator.level == "critical"' <<<"$STATUS" >/dev/null && ok "the indicator is shown, critical" || bad "indicator state" "$(jq -c '.bars[0].indicator' <<<"$STATUS")"
else
    jq -e '[.errors[] | .code] | (index("unknown-module") != null) and (index("invalid") != null)' <<<"$ERRORS" >/dev/null && ok "shell errors lists the unknown module and the invalid value" || bad "expected entries missing" "$ERRORS"
    jq -e '.bars[0].indicator.visible == true and .bars[0].indicator.level == "warning"' <<<"$STATUS" >/dev/null && ok "the indicator is shown, as a warning" || bad "indicator state" "$(jq -c '.bars[0].indicator' <<<"$STATUS")"
fi
jq -e ".bars[0].indicator.count == $N and $N > 0" <<<"$STATUS" >/dev/null && ok "the indicator count equals what shell errors lists ($N)" || bad "indicator count differs from $N" "$(jq -c '.bars[0].indicator' <<<"$STATUS")"

echo
echo "Look at the screen now: the temporary bar (stacked below the real one) must show U+F071 and $N."
echo "passed: $PASS, failed: $FAIL"
if [ -t 0 ]; then
    read -r -p "Press Enter to stop and clean up... " _
else
    echo "no terminal: closing in ${HOLD}s"
    sleep "$HOLD"
fi
[ "$FAIL" -eq 0 ]
