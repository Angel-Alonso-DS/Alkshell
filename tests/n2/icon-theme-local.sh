#!/usr/bin/env bash
# Local test of S1 / FR-CONF-18 (not part of `nix flake check`): programs.alkshell.iconTheme pointing
# to a theme that does not exist. It never touches your session: nothing is installed, no unit is
# started, and the shell runs on the offscreen platform.
#   1. The Home Manager module evaluates and the unit passes QS_ICON_THEME=<theme>.
#   2. The package builds.
#   3. The shell starts with that theme, keeps answering IPC (no crash) and logs the warning.
#   4. Qt falls back: an icon that exists in your hicolor theme still resolves.
#   (core/IconTheme logs the warning: Qt and Quickshell say nothing about a missing theme.)
set -u

HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
ROOT=$(cd "$HERE/../.." && pwd)
THEME=${1:-NoSuchIconTheme}
PASS=0
FAIL=0
ok() { PASS=$((PASS + 1)); echo "  ok   $1"; }
bad() { FAIL=$((FAIL + 1)); echo "  FAIL $1"; shift; for l in "$@"; do echo "       $l"; done; }

echo "1. module evaluation with iconTheme = \"$THEME\""
env_list=$(nix eval --impure --json --expr "
  let
    flake = builtins.getFlake \"path:$ROOT\";
    pkgs = flake.inputs.nixpkgs.legacyPackages.x86_64-linux;
    cfg = (flake.inputs.home-manager.lib.homeManagerConfiguration {
      inherit pkgs;
      modules = [
        flake.homeManagerModules.default
        {
          home.username = \"alk\";
          home.homeDirectory = \"/home/alk\";
          home.stateVersion = \"26.05\";
          programs.alkshell = { enable = true; iconTheme = \"$THEME\"; };
        }
      ];
    }).config;
  in cfg.systemd.user.services.alkshell.Service.Environment" 2>&1)
if jq -e --arg t "QS_ICON_THEME=$THEME" 'index($t) != null' <<<"$env_list" >/dev/null 2>&1; then
    ok "the module evaluates and the unit sets QS_ICON_THEME=$THEME"
else
    bad "module evaluation" "$env_list"
fi

echo "2. package build"
QUICKSHELL=$(nix build --inputs-from "$ROOT" nixpkgs#quickshell --no-link --print-out-paths)/bin/quickshell || exit 2
if nix build "$ROOT#default" --no-link 2>&1; then ok "the package builds"; else bad "the package does not build"; fi

TMP=$(mktemp -d "${TMPDIR:-/tmp}/n2-icon.XXXXXX")
trap 'kill "${PID:-0}" 2>/dev/null; rm -rf "$TMP"' EXIT
mkdir -p -m 700 "$TMP/run"
mkdir -p "$TMP/state" "$TMP/config" "$TMP/cache"
run_env=(env XDG_RUNTIME_DIR="$TMP/run" XDG_STATE_HOME="$TMP/state" XDG_CONFIG_HOME="$TMP/config" XDG_CACHE_HOME="$TMP/cache"
    QT_QPA_PLATFORM=offscreen QT_QUICK_BACKEND=software QS_ICON_THEME="$THEME")

echo "3. the shell starts with that theme"
"${run_env[@]}" "$QUICKSHELL" --no-color -p "$ROOT/shell" >"$TMP/shell.log" 2>&1 &
PID=$!
up=no
for _ in $(seq 1 100); do
    if XDG_RUNTIME_DIR="$TMP/run" "$QUICKSHELL" ipc --pid "$PID" call shell status 2>/dev/null | jq -e .ok >/dev/null 2>&1; then up=yes; break; fi
    sleep 0.1
done
if [ "$up" = yes ] && kill -0 "$PID" 2>/dev/null; then ok "IPC answers and the process is alive"; else bad "the shell did not start" "$(tail -5 "$TMP/shell.log")"; fi
if sed 's/\x1b\[[0-9;]*m//g' "$TMP/shell.log" | grep -qE "WARN.*\[icons\] icon theme \"$THEME\" not found"; then
    ok "the log has the warning: icon theme \"$THEME\" not found"
else
    bad "no icon theme warning in the log" "$(sed 's/\x1b\[[0-9;]*m//g' "$TMP/shell.log" | grep -i icon | head -3)"
fi
kill "$PID" 2>/dev/null
wait "$PID" 2>/dev/null

echo "4. Qt falls back to hicolor"
probe() { # theme -> resolved path of a standard icon, or empty
    env XDG_RUNTIME_DIR="$TMP/run" XDG_STATE_HOME="$TMP/state" XDG_CONFIG_HOME="$TMP/config" XDG_CACHE_HOME="$TMP/cache" \
        QT_QPA_PLATFORM=offscreen QT_QUICK_BACKEND=software QS_ICON_THEME="$1" \
        timeout 10 "$QUICKSHELL" --no-color -p "$HERE/icon-probe" 2>&1 | sed -n 's/.*ICON_PATH=//p'
}
control=$(probe hicolor)
path=$(probe "$THEME")
echo "     hicolor (control): ${control:-<empty>}"
echo "     $THEME: ${path:-<empty>}"
if [ -z "$control" ]; then
    echo "  skip the hicolor icon \"text-x-generic\" does not resolve with the control either: inconclusive here"
    echo "       (pick another icon in tests/n2/icon-probe/shell.qml, or check hicolor is in XDG_DATA_DIRS)"
elif [ "$path" = "$control" ]; then
    ok "the missing theme resolves the same icon as hicolor ($path)"
else
    bad "the missing theme resolves differently" "hicolor: $control" "$THEME: ${path:-<empty>}"
fi

echo
echo "passed: $PASS, failed: $FAIL"
[ "$FAIL" -eq 0 ]
