#!/usr/bin/env bash
# NFR-PERF-01 (D5), method M — run it yourself, once per host and per monitor count (~6 min per run).
#
#   perf.sh                 measures with the monitors connected now (3 runs)
#   SETTLE=30 RUNS=3 perf.sh
#
# What it compares, per run (spec rev 320): the RSS of the shell's process tree (the main process plus its
# live descendants) WITHOUT a config.json (FR-BAR-02: a hand-run instance with an empty XDG_CONFIG_HOME)
# against the RSS of the tree of Waybar run with this host's waybar.nix (the config Home Manager generated,
# `~/.config/waybar/config`), from which the modules the shell does not have are removed; they are listed
# below and in $OUT/perf-waybar-removed.txt. The Pss and the RSS of the main process alone are reported too,
# to compare with D5. Criterion: shell tree RSS <= 1.5 x Waybar tree RSS.
#
# Monitors: the spec asks for 1 and 2 monitors. The script measures with the monitors connected NOW and
# writes the count in the result. On a host with two monitors, run it again with one disabled by your own
# means (the script does not touch the monitors); on a host with only one, one measurement is the result.
#
# While it runs it STOPS the alkshell unit and, if it is active, the waybar unit, and starts one hand-run
# instance at a time (the shell with its own empty config and state under $OUT, Waybar with a modified copy
# of the config under $OUT). The shell, unit or hand-run, is stopped with `quickshell kill` (stop-ordered.sh);
# Waybar by signal, only the one it started. On exit it restarts the units it stopped.
# No sudo, no file outside $OUT is written, nothing is installed. Do not use the machine meanwhile.
#
# Aggregation: each run gives a ratio; the script prints every one and "ok" only when all of them are <= 1.5
# (the spec does not say how to combine the 3 runs: this is the strictest reading).
OUT=${OUT:-/tmp/alkshell-n3-perf-$(hostname)}
SETTLE=${SETTLE:-30}
RUNS=${RUNS:-3}
PASS=0
FAIL=0
ok() { PASS=$((PASS + 1)); echo "  ok   $1"; }
bad() { FAIL=$((FAIL + 1)); echo "  FAIL $1"; shift; for l in "$@"; do echo "       $l"; done; }
info() { echo "  INFO $*"; }
sleepms() { python3 -I -c "import time,sys; time.sleep(int(sys.argv[1])/1000)" "$1"; }

for t in hyprctl jq python3 systemctl; do command -v "$t" >/dev/null || { echo "$t not found" >&2; exit 2; }; done
hyprctl version >/dev/null 2>&1 || { echo "no running Hyprland" >&2; exit 2; }
# shellcheck source=../../stop-ordered.sh
. "$(dirname "${BASH_SOURCE[0]}")/../../stop-ordered.sh"
require_hyprland_057
mkdir -p "$OUT"
exec > >(tee "$OUT/perf.log") 2>&1

pkg_bin=$(systemctl --user show alkshell -p ExecStart --value | sed -n 's/.*path=\([^ ;]*\).*/\1/p')
waybar_bin=$(systemctl --user show waybar -p ExecStart --value 2>/dev/null | sed -n 's/.*path=\([^ ;]*\).*/\1/p')
[ -x "$pkg_bin" ] || { echo "cannot find the alkshell binary from the unit"; exit 2; }
[ -x "$waybar_bin" ] || waybar_bin=$(command -v waybar)
[ -x "$waybar_bin" ] || { echo "cannot find waybar"; exit 2; }
WAYBAR_CONFIG=${WAYBAR_CONFIG:-$HOME/.config/waybar/config}
WAYBAR_STYLE=${WAYBAR_STYLE:-$HOME/.config/waybar/style.css}
[ -r "$WAYBAR_CONFIG" ] && [ -r "$WAYBAR_STYLE" ] || { echo "cannot read $WAYBAR_CONFIG or $WAYBAR_STYLE"; exit 2; }
MONITORS=$(hyprctl monitors -j | jq length)
echo "NFR-PERF-01 on $(hostname): $MONITORS monitor(s) connected: $(hyprctl monitors -j | jq -r '[.[] | "\(.name) \(.width)x\(.height)"] | join(", ")')"
echo "  repo commit: $(git -C "$(dirname "${BASH_SOURCE[0]}")" rev-parse --short HEAD 2>/dev/null)  shell: $pkg_bin  waybar: $waybar_bin"
echo "  settle ${SETTLE} s, ${RUNS} runs; Waybar config $(readlink -f "$WAYBAR_CONFIG")"

# ---- Waybar without the modules the shell does not have -------------------------------------------------------
# Waybar module -> shell module. The "custom/*_div*" and "custom/*_inv*" modules only draw the dividers the
# shell draws itself, so they stay. Anything else the config uses is removed and listed.
python3 -I - "$WAYBAR_CONFIG" "$OUT/waybar-config.json" "$OUT/perf-waybar-removed.txt" <<'PY'
import json, re, sys
MAP = {
    "custom/menu": "menu", "hyprland/workspaces": "workspaces", "hyprland/window": "window",
    "custom/cputemp": "cputemp", "memory": "memory", "cpu": "cpu", "custom/distro": "power",
    "clock#time": "time", "clock#date": "date", "network": "network", "bluetooth": "bluetooth",
    "custom/bluetooth": "bluetooth", "mpris": "mpris", "pulseaudio": "audio", "backlight": "backlight",
    "battery": "battery", "custom/notification": "notifications", "custom/power": "powermenu",
    "custom/monitor": "monitor", "custom/usb": "usb",
}
text = re.sub(r"^\s*//.*$", "", open(sys.argv[1]).read(), flags=re.M)
bars = json.loads(text)
bars = bars if isinstance(bars, list) else [bars]
removed = []
for bar in bars:
    for zone in ("modules-left", "modules-center", "modules-right"):
        keep = []
        for name in bar.get(zone, []):
            if re.match(r"custom/(left|right)_(div|inv)(#\d+)?$", name) or name in MAP:
                keep.append(name)
            else:
                removed.append(f"{name} ({zone}{', output ' + str(bar['output']) if 'output' in bar else ''})")
        bar[zone] = keep
json.dump(bars, open(sys.argv[2], "w"), indent=1)
open(sys.argv[3], "w").write("\n".join(removed) + ("\n" if removed else ""))
print("  modules removed from Waybar (the shell does not have them): " + (", ".join(removed) if removed else "none"))
PY

# ---- measuring ------------------------------------------------------------------------------------------------
# "<tree RSS kB> <tree Pss kB> <main RSS kB> <main Pss kB> <processes>" of PID $1 and its live descendants.
stats() {
    python3 -I - "$1" <<'PY'
import os, sys
root = int(sys.argv[1])
parent = {}
for d in os.listdir("/proc"):
    if d.isdigit():
        try:
            parent[int(d)] = int(open(f"/proc/{d}/stat").read().rsplit(")", 1)[1].split()[1])
        except (OSError, ValueError, IndexError):
            pass
tree, todo = {root}, [root]
while todo:
    p = todo.pop()
    for k, v in parent.items():
        if v == p and k not in tree:
            tree.add(k)
            todo.append(k)
def rollup(pid):
    rss = pss = 0
    try:
        for line in open(f"/proc/{pid}/smaps_rollup"):
            if line.startswith("Rss:"):
                rss = int(line.split()[1])
            elif line.startswith("Pss:"):
                pss = int(line.split()[1])
    except OSError:
        pass
    return rss, pss
rows = [rollup(p) for p in tree]
main = rollup(root)
print(sum(r for r, _ in rows), sum(s for _, s in rows), main[0], main[1], len(tree))
PY
}
kill_tree() {
    local kids kid
    kids=$(python3 -I - "$1" <<'PY'
import os, sys
root = int(sys.argv[1]); parent = {}
for d in os.listdir("/proc"):
    if d.isdigit():
        try:
            parent[int(d)] = int(open(f"/proc/{d}/stat").read().rsplit(")", 1)[1].split()[1])
        except (OSError, ValueError, IndexError):
            pass
out, todo = [], [root]
while todo:
    p = todo.pop()
    for k, v in parent.items():
        if v == p and k not in out:
            out.append(k)
            todo.append(k)
print(*out)
PY
)
    kill "$1" 2>/dev/null
    # shellcheck disable=SC2086
    [ -n "$kids" ] && kill $kids 2>/dev/null
    return 0
}

WAS_ALKSHELL=$(systemctl --user is-active alkshell)
WAS_WAYBAR=$(systemctl --user is-active waybar 2>/dev/null)
CHILD=""
CHILD_IS_SHELL=""
# The shell stops in order; Waybar is the test's own and is signalled.
stop_child() {
    [ -n "$CHILD" ] || return 0
    if [ -n "$CHILD_IS_SHELL" ]; then stop_instance "$CHILD" || stop_here; else kill_tree "$CHILD"; fi
    wait "$CHILD" 2>/dev/null
    CHILD=""
}
restore() {
    stop_child
    [ "$WAS_ALKSHELL" = active ] && systemctl --user start alkshell
    [ "$WAS_WAYBAR" = active ] && systemctl --user start waybar
}
trap restore EXIT
unit_stop_ordered || stop_here
[ "$WAS_WAYBAR" = active ] && systemctl --user stop waybar
sleepms 1500

mkdir -p "$OUT/perf-config" "$OUT/perf-state"
tzdir=$(systemctl --user show-environment | sed -n 's/^TZDIR=//p')
wait_bars() { # the shell reports one bar per monitor
    local _
    for _ in $(seq 1 100); do
        [ "$(XDG_CONFIG_HOME=$OUT/perf-config "$pkg_bin" ipc call shell status 2>/dev/null | jq '.bars | length' 2>/dev/null)" = "$MONITORS" ] && return 0
        sleepms 300
    done
    return 1
}
sample() { # name -> last of three samples 5 s apart
    local out="" i
    sleepms $((SETTLE * 1000))
    for i in 1 2 3; do out=$(stats "$CHILD"); [ "$i" -lt 3 ] && sleepms 5000; done
    echo "$out"
}

RATIOS=()
for run in $(seq 1 "$RUNS"); do
    echo "run $run of $RUNS"
    env ${tzdir:+TZDIR="$tzdir"} QS_DISABLE_CRASH_HANDLER=1 XDG_CONFIG_HOME="$OUT/perf-config" XDG_STATE_HOME="$OUT/perf-state" "$pkg_bin" >"$OUT/perf-shell-$run.log" 2>&1 &
    CHILD=$!
    CHILD_IS_SHELL=1
    wait_bars || bad "run $run: the shell did not report $MONITORS bar(s)" "$(tail -5 "$OUT/perf-shell-$run.log")"
    read -r s_rss s_pss m_rss m_pss s_n <<<"$(sample)"
    stop_child
    sleepms 2000
    "$waybar_bin" -c "$OUT/waybar-config.json" -s "$WAYBAR_STYLE" >"$OUT/perf-waybar-$run.log" 2>&1 &
    CHILD=$!
    CHILD_IS_SHELL=""
    sleepms 3000
    read -r w_rss w_pss wm_rss wm_pss w_n <<<"$(sample)"
    stop_child
    sleepms 2000
    ratio=$(python3 -I -c "print(f'{$s_rss / $w_rss:.2f}')" 2>/dev/null || echo "nan")
    RATIOS+=("$ratio")
    echo "  shell : tree RSS $s_rss kB ($s_n processes); main process RSS $m_rss kB, Pss $m_pss kB; tree Pss $s_pss kB"
    echo "  waybar: tree RSS $w_rss kB ($w_n processes); main process RSS $wm_rss kB, Pss $wm_pss kB; tree Pss $w_pss kB"
    echo "  ratio shell/waybar (tree RSS): $ratio"
    python3 -I -c "import sys; sys.exit(not (float('$ratio') <= 1.5))" 2>/dev/null && ok "run $run: $ratio <= 1.5" || bad "run $run: $ratio is above 1.5 (or not measured)"
done
echo "result: $MONITORS monitor(s), ratios ${RATIOS[*]}; modules removed from Waybar: $(tr '\n' ';' <"$OUT/perf-waybar-removed.txt")"
[ "$MONITORS" -eq 1 ] && info "only one monitor connected: this is the 1-monitor measurement; the 2-monitor one needs a second monitor"
echo
echo "perf.sh: $PASS ok, $FAIL failed. Evidence: $OUT"
[ "$FAIL" -eq 0 ]
