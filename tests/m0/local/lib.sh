# Shared helpers for the M0 stage 4 local tests (sourced; not run on its own).
# Needs a running Hyprland session with the alkshell unit, hyprctl, jq, grim, python3. Keys and clicks use
# wtype and wlrctl, taken with `nix shell` (nothing persistent, no daemon, no sudo).
#
# Rules kept by every script: Hyprland's configuration is not touched; only sentinel windows with the class
# alkshell-sentinel-* are created, and only those are closed (by PID); the cursor and the active window are
# put back at the end; the power policy is restored on exit (when the script changed it).
set -u

HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
SHOTPY=$HERE/../shot.py
OUT=${OUT:-/tmp/alkshell-m0-local-$(hostname)}
mkdir -p "$OUT"
PASS=0 FAIL=0 INFO=0
SENTINELS=()
START_POS=$(hyprctl cursorpos 2>/dev/null | tr -d ' ')
START_WIN=$(hyprctl activewindow -j 2>/dev/null | jq -r '.address // ""')
START_POLICY=""

# Keys and clicks: re-exec under `nix shell` when the tools are missing.
if ! command -v wtype >/dev/null || ! command -v wlrctl >/dev/null; then
    [ -n "${ALK_IN_NIX_SHELL:-}" ] && { echo "wtype/wlrctl not available after nix shell" >&2; exit 2; }
    exec env ALK_IN_NIX_SHELL=1 nix shell nixpkgs#wtype nixpkgs#wlrctl -c bash "$0" "$@"
fi
for t in hyprctl jq grim python3 journalctl; do command -v "$t" >/dev/null || { echo "$t not found" >&2; exit 2; }; done
hyprctl version >/dev/null 2>&1 || { echo "no running Hyprland" >&2; exit 2; }

# Ends `$1` and everything it started (a signal runs no QML: `swaync-client -swb` would be left running).
kill_tree() {
    local kids kid
    kids=$(awk -v p="$1" '$4 == p { print $1 }' /proc/[0-9]*/stat 2>/dev/null)
    kill "$1" 2>/dev/null
    for kid in $kids; do kill_tree "$kid"; done
    return 0
}

ok() { PASS=$((PASS + 1)); echo "  ok   $1"; }
bad() { FAIL=$((FAIL + 1)); echo "  FAIL $1"; shift; for l in "$@"; do echo "       $l"; done; }
info() { INFO=$((INFO + 1)); echo "  INFO $*"; }
sleepms() { python3 -I -c "import time,sys; time.sleep(int(sys.argv[1])/1000)" "$1"; }
nowms() { python3 -I -c 'import time; print(int(time.monotonic()*1000))'; }

ipc() { alkshell ipc call "$@"; }
# Journal of the unit since the last mark.
mark() { CURSOR=$(journalctl --user -u alkshell -n 0 --show-cursor 2>/dev/null | sed -n 's/^-- cursor: //p'); }
logs() { journalctl --user -u alkshell --after-cursor "$CURSOR" -o cat --no-pager 2>/dev/null | sed 's/\x1b\[[0-9;]*m//g'; }
log_has() { logs | grep -qE "$1"; }
# Warnings and errors in the log since the mark, minus the one the compositor-less grab gives.
log_problems() { logs | grep -E "^\s*(WARN|ERROR)" | grep -v "Learn why" || true; }

# ---- keys and clicks --------------------------------------------------------------------------------------
key() { wtype -k "$1"; }
click_at() { # x y (logical coordinates, global layout)
    hyprctl dispatch "hl.dsp.cursor.move({ x = $1, y = $2 })" >/dev/null
    wlrctl pointer move 1 0; wlrctl pointer move -1 0   # makes the compositor refresh the pointer focus
    sleepms 60
    wlrctl pointer click left
}

# ---- monitors ---------------------------------------------------------------------------------------------
# One line per monitor: name x y logicalW logicalH scale transform
monitors() {
    hyprctl monitors -j | jq -r '.[] | (if (.transform % 2) == 1 then [.height, .width] else [.width, .height] end) as $s | "\(.name) \(.x) \(.y) \(($s[0]/.scale)|floor) \(($s[1]/.scale)|floor) \(.scale) \(.transform)"'
}
mon_field() { monitors | awk -v n="$1" -v f="$2" '$1 == n { print $f }'; }

# ---- sentinel windows -------------------------------------------------------------------------------------
sentinel() { # name -> starts a kitty with class alkshell-sentinel-<name>, waits for it, keeps its PID
    kitty --class "alkshell-sentinel-$1" -o cursor_blink_interval=0 -e sleep 3600 >/dev/null 2>&1 &
    SENTINELS+=("$!")
    local i
    for i in $(seq 1 60); do
        hyprctl clients -j | jq -e --arg c "alkshell-sentinel-$1" '.[] | select(.class == $c)' >/dev/null && { sleepms 200; return 0; }
        sleepms 100
    done
    return 1
}
sentinel_addr() { hyprctl clients -j | jq -r --arg c "alkshell-sentinel-$1" '.[] | select(.class == $c) | .address' | head -1; }
sentinel_rect() { hyprctl clients -j | jq -r --arg c "alkshell-sentinel-$1" '.[] | select(.class == $c) | "\(.at[0]) \(.at[1]) \(.size[0]) \(.size[1])"' | head -1; }
focus_sentinel() { hyprctl dispatch "hl.dsp.focus({ window = \"address:$(sentinel_addr "$1")\" })" >/dev/null; sleepms 200; }
# Floats a sentinel and puts it at x y with size w h (global logical coordinates).
place() { local a; a=$(sentinel_addr "$1")
    hyprctl dispatch "hl.dsp.window.float({ action = \"enable\", window = \"address:$a\" })" >/dev/null
    hyprctl dispatch "hl.dsp.window.resize({ x = $4, y = $5, window = \"address:$a\" })" >/dev/null
    hyprctl dispatch "hl.dsp.window.move({ x = $2, y = $3, window = \"address:$a\" })" >/dev/null
    sleepms 200; }
# Sentinels A and B, floating at the left of monitor $1, on the current workspace.
sentinels_ab() { local x0 y0; read -r _ x0 y0 _ _ _ _ <<<"$(monitors | awk -v n="$1" '$1 == n')"
    sentinel A && place A $((x0 + 60)) $((y0 + 120)) 400 300 && sentinel B && place B $((x0 + 60)) $((y0 + 520)) 400 300; }
# The tests run on an empty workspace (97), so there is an empty desktop to click on; the cleanup goes back.
WS0=""
enter_empty_ws() { WS0=$(hyprctl activeworkspace -j | jq -r .id); hyprctl dispatch 'hl.dsp.focus({ workspace = 97 })' >/dev/null; sleepms 400; }
active_class() { hyprctl activewindow -j | jq -r '.class // "none"'; }
kill_sentinels() { local p; for p in "${SENTINELS[@]:-}"; do [ -n "$p" ] && kill "$p" 2>/dev/null; done; SENTINELS=(); }

# A point of monitor $1 (below the bar, above its bottom edge) that no window covers on that monitor's
# active workspace; empty if none.
free_point() {
    local read_mon x0 y0 w h
    read -r _ x0 y0 w h _ _ <<<"$(monitors | awk -v n="$1" '$1 == n')"
    local ws; ws=$(hyprctl monitors -j | jq -r --arg n "$1" '.[] | select(.name == $n) | .activeWorkspace.id')
    hyprctl clients -j | jq -r --argjson ws "$ws" --argjson x0 "$x0" --argjson y0 "$y0" --argjson w "$w" --argjson h "$h" '
      [ .[] | select(.mapped and .workspace.id == $ws) | {x: .at[0], y: .at[1], w: .size[0], h: .size[1]} ] as $c
      | [ range(80; $h - 40; 60) as $dy | range(40; $w - 40; 60) as $dx
          | {x: ($x0 + $dx), y: ($y0 + $dy)} as $p
          | select(all($c[]; ($p.x < .x or $p.x > .x + .w or $p.y < .y or $p.y > .y + .h)))
          | "\($p.x) \($p.y)" ] | first // empty'
}

# ---- popout and screenshots -------------------------------------------------------------------------------
popout_open() { ipc popout open "$1" "$2"; }
popout_close() { ipc popout close >/dev/null; }
open_state() { logs | awk '/\[popout\] open id=/ { s = 1 } /\[popout\] close id=/ { s = 0 } END { print s ? "open" : "closed" }'; }
wait_closed() { local i; for i in $(seq 1 40); do [ "$(open_state)" = closed ] && return 0; sleepms 50; done; return 1; }
wait_open() { local i; for i in $(seq 1 40); do [ "$(open_state)" = open ] && { sleepms 250; return 0; }; sleepms 50; done; return 1; }
shot() { grim -o "$1" -t ppm "$2"; }   # monitor, file
# Bounding box (x0 x1 y0 y1, screenshot pixels) of the largest block of pixels that differ between two
# screenshots below row $3. Small changes elsewhere (Waybar's clock, a terminal's text) are ignored.
diffbox() { python3 -I - "$1" "$2" "$3" <<'PY'
import sys
def rd(p):
    d = open(p, "rb").read(); f = d.split(None, 4); w, h = int(f[1]), int(f[2])
    return w, h, d[len(d) - w * h * 3:]
w, h, a = rd(sys.argv[1]); _, _, b = rd(sys.argv[2]); y0 = int(sys.argv[3])
C = 8  # cell size
cells = set()
for y in range(y0, h):
    ra, rb = a[y*w*3:(y+1)*w*3], b[y*w*3:(y+1)*w*3]
    if ra != rb:
        for x in range(w):
            if ra[x*3:x*3+3] != rb[x*3:x*3+3]:
                cells.add((x // C, y // C))
seen, best = set(), None
for c in cells:
    if c in seen: continue
    stack, comp = [c], []
    seen.add(c)
    while stack:
        cx, cy = stack.pop(); comp.append((cx, cy))
        for dx in (-1, 0, 1):
            for dy in (-1, 0, 1):
                n = (cx + dx, cy + dy)
                if n in cells and n not in seen:
                    seen.add(n); stack.append(n)
    if best is None or len(comp) > len(best): best = comp
if not best or len(best) < 100: print("none")
else:
    xs = [c[0] for c in best]; ys = [c[1] for c in best]
    print(min(xs)*C, (max(xs)+1)*C - 1, min(ys)*C, (max(ys)+1)*C - 1)
PY
}

# Centre x (logical, global) of the module's block in the bar: the longest run of the module's tone colour
# on a row near the top of the bar (accent for power, toneC for time, toneB for date).
module_x() { # id monitor
    local id=$1 mon=$2 hex x0 sc
    case $id in power) hex=68DDDD ;; time) hex=1C2D3E ;; date) hex=122131 ;; *) return 1 ;; esac
    read -r _ x0 _ _ _ sc _ <<<"$(monitors | awk -v n="$mon" '$1 == n')"
    grim -o "$mon" -t ppm "$OUT/bar.ppm"
    python3 -I "$SHOTPY" runs "$OUT/bar.ppm" "$(python3 -I -c "print(int(10*$sc))")" "$hex" 3 | python3 -I -c "
import json,sys
r=[x for x in json.load(sys.stdin) if x[1]-x[0]>=30]
print(round($x0 + (max(r,key=lambda a:a[1]-a[0])[0]+max(r,key=lambda a:a[1]-a[0])[1])/2/$sc)) if r else sys.exit(1)"
}
# Number of pixels that differ between two screenshots inside x0..x1, y0..y1 (screenshot pixels).
region_diff() { python3 -I - "$@" <<'PY'
import sys
def rd(p):
    d = open(p, "rb").read(); f = d.split(None, 4); w, h = int(f[1]), int(f[2])
    return w, h, d[len(d) - w * h * 3:]
w, h, a = rd(sys.argv[1]); _, _, b = rd(sys.argv[2])
x0, x1, y0, y1 = map(int, sys.argv[3:7]); n = 0
for y in range(y0, min(y1, h - 1) + 1):
    ra, rb = a[(y*w+x0)*3:(y*w+x1+1)*3], b[(y*w+x0)*3:(y*w+x1+1)*3]
    if ra != rb: n += sum(1 for i in range(0, len(ra), 3) if ra[i:i+3] != rb[i:i+3])
print(n)
PY
}

# ---- power ------------------------------------------------------------------------------------------------
power_get() { ipc power get | jq -r '.policy // "unavailable"'; }
# Only the first call counts: the policy the session had before any test touched it.
save_policy() { [ -z "$START_POLICY" ] && START_POLICY=$(power_get); }
restore_policy() { [ -n "$START_POLICY" ] && [ "$START_POLICY" != unavailable ] && ipc power set "$START_POLICY" >/dev/null 2>&1; }

# The unit must run the code of this checkout: its ExecStart package has the same shell/ as the repository
# (and the journal shows the start line after the unit's last start). Otherwise nothing counts.
preflight() {
    local repo bin pkg since
    repo=$(cd "$HERE/../../.." && pwd)
    bin=$(systemctl --user show alkshell -p ExecStart --value | sed -n 's/.*path=\([^ ;]*\).*/\1/p')
    pkg=$(dirname "$(dirname "$(readlink -f "$bin")")")
    echo "  unit ExecStart: $bin"
    echo "  repo commit:    $(git -C "$repo" rev-parse --short HEAD) ($(git -C "$repo" branch --show-current))"
    systemctl --user is-active --quiet alkshell || { echo "  the alkshell unit is not active"; return 1; }
    if diff -rq "$pkg/share/alkshell" "$repo/shell" >/dev/null 2>&1; then ok "the unit runs the shell/ of this checkout ($pkg)"; else bad "the unit does NOT run this checkout's shell/" "$(diff -rq "$pkg/share/alkshell" "$repo/shell" 2>&1 | head -3)"; return 1; fi
    since=$(systemctl --user show alkshell -p ActiveEnterTimestamp --value)
    journalctl --user -u alkshell --since "$since" -o cat --no-pager | grep -q '\[shell\] started' && ok "journal: \"[shell] started\" after the unit's last start ($since)" || { bad "no start line in the journal since $since"; return 1; }
    ipc popout close >/dev/null 2>&1 && ok "the popout IPC target answers (new code)" || { bad "popout.close does not answer: the unit runs old code"; return 1; }
}

cleanup() {
    ipc popout close >/dev/null 2>&1
    kill_sentinels
    restore_policy
    [ -n "$WS0" ] && hyprctl dispatch "hl.dsp.focus({ workspace = $WS0 })" >/dev/null 2>&1
    [ -n "$START_WIN" ] && hyprctl dispatch "hl.dsp.focus({ window = \"address:$START_WIN\" })" >/dev/null 2>&1
    [ -n "$START_POS" ] && hyprctl dispatch "hl.dsp.cursor.move({ x = ${START_POS%,*}, y = ${START_POS#*,} })" >/dev/null 2>&1
}
trap cleanup EXIT
summary() { echo; echo "$(basename "$0"): $PASS ok, $FAIL failed, $INFO informational. Evidence: $OUT"; [ "$FAIL" -eq 0 ]; }
