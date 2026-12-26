#!/usr/bin/env bash
# FR-BAR-05 (P) in the Hyprland session — run it yourself, once per machine.
#
#   mechabar.sh
#
# Checks that the zones do not overlap (shell status) with long titles, then captures the alkshell bar and the Waybar bar of every monitor, one PNG each, and asks you to compare
# them. It only reads: it does not start, stop or configure either bar. Start Waybar yourself if it is not
# running (with both up, one sits below the other).
#
# FR-BAR-05 colours, from pixels: on every monitor whose alkshell bar is shown, (1) one interior pixel of each
# block (2 px under its top edge, in the middle: far from the text) is compared with the tone `shell status`
# reports for that block, +-2 per channel (toneA #0A131D, toneB #122131, toneC #1C2D3E, accent #68DDDD; tone `none` has no
# background and is skipped); (2) one pixel in the widest gap between blocks, at mid height, is compared with
# 0.8 * #0A131D + 0.2 * C +-2 per channel, where C is the same pixel with the bar closed (`bar close`, taken on
# an empty workspace: it goes to a free one of 90-97 on that monitor by `hl.dsp.focus` and comes back, restoring the
# monitor focus and the active window) and the bar is opened again afterwards. Each failure prints the measured
# colour. It changes only that: the bar close/open and the workspace for a moment (an "auto" bar is skipped).
OUT=${OUT:-/tmp/alkshell-n3-mechabar-$(hostname)}
mkdir -p "$OUT"
PASS=0 FAIL=0
for t in hyprctl jq grim; do command -v "$t" >/dev/null || { echo "$t not found" >&2; exit 2; }; done
ask() { local a; read -r -p "  $1 [y/n] " a </dev/tty; if [ "$a" = y ]; then PASS=$((PASS + 1)); else FAIL=$((FAIL + 1)); echo "       failed: $1"; fi; }

layers=$(hyprctl -j layers)
missing=0
for mon in $(hyprctl -j monitors | jq -r '.[].name'); do
    for ns in alkshell-bar waybar; do
        geo=$(jq -r --arg m "$mon" --arg n "$ns" '[.[$m].levels[][] | select(.namespace == $n)][0] | select(. != null) | "\(.x),\(.y) \(.w)x\(.h)"' <<<"$layers")
        if [ -z "$geo" ]; then
            echo "  no $ns surface on $mon"
            missing=1
            continue
        fi
        grim -g "$geo" "$OUT/$mon-$ns.png" && echo "  $OUT/$mon-$ns.png ($geo)"
    done
done
[ "$missing" = 0 ] || echo "  Both bars are needed on a monitor to compare it."

echo "Zones never over each other (long titles): play something with a long title and focus a window with"
echo "a long one on each monitor."
read -r -p "  (Enter) " _ </dev/tty
apart='.bars | length > 0 and all(.zones as $z | .width as $w
    | $z.left.x + $z.left.width <= $z.center.x and $z.center.x + $z.center.width <= $z.right.x
    and $z.left.x >= 0 and $z.right.x + $z.right.width <= $w and ($z.center.cut | not))'
status=$(alkshell ipc call shell status)
jq -c '.bars[] | {screen, width, zones}' <<<"$status" | sed 's/^/  /'
if jq -e "$apart" <<<"$status" >/dev/null; then PASS=$((PASS + 1)); echo "  ok   the three zones do not cross, and the centre (time, date) is whole";
else FAIL=$((FAIL + 1)); echo "  FAIL the zones cross or the centre is cut"; fi
ask "Are the time and the date fully visible, with nothing drawn over them?"
ask "Are the long titles cut with … as in Waybar?"

echo "Compare each pair of PNGs (open them one above the other):"
ask "Workspaces alone in its group (U+E0B6 ... U+E0B4); menu and window without a background?" 
ask "Centre: temperature, memory and cpu joined with U+E0B6 caps, then ▓▒; the NixOS logo alone between U+E0B6 and U+E0B4?"
ask "Then ▒▓ opens the time, and time and date join with U+E0B4?"
ask "Right: the backlight and battery group ends in ▓▒ (laptop); the power menu button without a background?"
ask "Same tones block by block, and dividers of the same size as Waybar's?"

echo "FR-BAR-05 colours (pixels)"
TONE_A=0A131D TONE_B=122131 TONE_C=1C2D3E TONE_ACCENT=68DDDD BAR_BG=0A131D
PX=$OUT/pixels.py
cat >"$PX" <<'PY'
import json, sys

def read_ppm(path):
    data = open(path, "rb").read()
    fields, pos = [], 0
    while len(fields) < 4:
        while data[pos:pos + 1].isspace():
            pos += 1
        start = pos
        while not data[pos:pos + 1].isspace():
            pos += 1
        fields.append(data[start:pos])
    pos += 1
    assert fields[0] == b"P6" and fields[3] == b"255", fields
    return int(fields[1]), int(fields[2]), data[pos:]

def hexrgb(h):
    return [int(h[i:i + 2], 16) for i in (0, 2, 4)]

def fmt(c):
    return "#%02x%02x%02x" % tuple(c)

mode, ppm, statusf, screen, ox, oy = sys.argv[1:7]
ox, oy = int(ox), int(oy)  # the bar window's origin on the monitor, logical px
bar = next(b for b in json.load(open(statusf))["bars"] if b["screen"] == screen)
w, h, px = read_ppm(ppm)
sc = w / bar["width"]

def at(img, lx, ly):
    x, y = int(round(lx * sc)), int(round(ly * sc))
    i = (y * img[0] + x) * 3
    return list(img[2][i:i + 3]), x, y

img = (w, h, px)
fails = 0
if mode == "tones":
    palette = {"a": hexrgb(sys.argv[7]), "b": hexrgb(sys.argv[8]), "c": hexrgb(sys.argv[9]), "accent": hexrgb(sys.argv[10])}
    for b in bar["blocks"]:
        if b.get("tone") not in palette:
            continue
        got, x, y = at(img, ox + b["x"] + b["width"] / 2, oy + b["y"] + 2)
        want = palette[b["tone"]]
        good = all(abs(g - t) <= 2 for g, t in zip(got, want))
        fails += not good
        print("%s %s tone %s: want %s, measured %s at (%d,%d)" % ("ok  " if good else "FAIL", b["id"], b["tone"], fmt(want), fmt(got), x, y))
else:
    closed = read_ppm(sys.argv[7])
    bg = hexrgb(sys.argv[8])
    blocks = sorted(bar["blocks"], key=lambda b: b["x"])
    gaps = [(blocks[i + 1]["x"] - (blocks[i]["x"] + blocks[i]["width"]), blocks[i]["x"] + blocks[i]["width"]) for i in range(len(blocks) - 1)]
    gaps = [g for g in gaps if g[0] >= 20]
    if not gaps:
        print("SKIP no gap of 20 px or more between blocks")
        sys.exit(2)
    width, start = max(gaps)
    lx, ly = ox + start + width / 2, oy + bar["height"] / 2
    got, x, y = at(img, lx, ly)
    under, _, _ = at(closed, lx, ly)
    want = [int(round(0.8 * a + 0.2 * c)) for a, c in zip(bg, under)]
    good = all(abs(g - t) <= 2 for g, t in zip(got, want))
    fails += not good
    print("%s gap pixel (%d,%d): C (bar closed) %s, want 0.8*%s + 0.2*C = %s, measured %s" % ("ok  " if good else "FAIL", x, y, fmt(under), fmt(bg), fmt(want), fmt(got)))
sys.exit(1 if fails else 0)
PY
printf '%s' "$status" >"$OUT/status.json"
for mon in $(jq -r '.bars[] | select(.visible) | .screen' <<<"$status"); do
    read -r mx my < <(hyprctl -j monitors | jq -r --arg m "$mon" '.[] | select(.name == $m) | "\(.x) \(.y)"')
    read -r ox oy < <(jq -r --arg m "$mon" --argjson mx "$mx" --argjson my "$my" '[.[$m].levels[][] | select(.namespace == "alkshell-bar")][0] | "\(.x - $mx) \(.y - $my)"' <<<"$layers")
    if [ -z "${ox:-}" ] || [ "$ox" = null ]; then echo "  $mon: no alkshell-bar layer, skipped"; continue; fi
    echo "  $mon (bar window at $ox,$oy)"
    grim -o "$mon" -t ppm "$OUT/$mon-open.ppm"
    if out=$(python3 -I "$PX" tones "$OUT/$mon-open.ppm" "$OUT/status.json" "$mon" "$ox" "$oy" $TONE_A $TONE_B $TONE_C $TONE_ACCENT); then PASS=$((PASS + 1)); else FAIL=$((FAIL + 1)); fi
    sed 's/^/    /' <<<"$out"
    # The mix needs the wallpaper under the bar: go to an empty workspace of this monitor (by dispatch,
    # no Enter), take C with the bar closed and the mix with it open, and come back.
    dispatch() { hyprctl dispatch "$1" >/dev/null; }
    ws0=$(hyprctl -j monitors | jq -r --arg m "$mon" '.[] | select(.name == $m) | .activeWorkspace.id')
    mon0=$(hyprctl -j monitors | jq -r '.[] | select(.focused) | .name')
    win0=$(hyprctl activewindow -j | jq -r '.address // empty')
    target=""
    for id in 97 96 95 94 93 92 91 90; do
        [ "$(hyprctl -j clients | jq --argjson ws "$id" '[.[] | select(.workspace.id == $ws)] | length')" = 0 ] && { target=$id; break; }
    done
    [ -n "$target" ] || { echo "    translucent mix skipped on $mon: no empty workspace number free (90-97)"; continue; }
    restore() {
        [ -n "${CLOSED:-}" ] && { alkshell ipc call bar open "$CLOSED" >/dev/null; CLOSED=""; }
        dispatch "hl.dsp.focus({ monitor = \"$mon\" })"
        dispatch "hl.dsp.focus({ workspace = $ws0 })"
        [ "$mon0" != "$mon" ] && dispatch "hl.dsp.focus({ monitor = \"$mon0\" })"
        [ -n "$win0" ] && dispatch "hl.dsp.focus({ window = \"address:$win0\" })"
    }
    trap 'restore' EXIT
    dispatch "hl.dsp.focus({ monitor = \"$mon\" })"
    dispatch "hl.dsp.focus({ workspace = $target })"
    sleep 0.6
    now=$(hyprctl -j monitors | jq -r --arg m "$mon" '.[] | select(.name == $m) | .activeWorkspace.id')
    if [ "$now" != "$target" ]; then
        echo "    translucent mix skipped on $mon: could not go to workspace $target (it shows $now)"
        restore
        trap - EXIT
        continue
    fi
    sleep 0.5
    grim -o "$mon" -t ppm "$OUT/$mon-open-empty.ppm"
    CLOSED=$mon
    alkshell ipc call bar close "$mon" >/dev/null
    sleep 0.8
    grim -o "$mon" -t ppm "$OUT/$mon-closed.ppm"
    alkshell ipc call bar open "$mon" >/dev/null
    CLOSED=""
    restore
    trap - EXIT
    sleep 0.5
    back=$(hyprctl -j monitors | jq -r --arg m "$mon" '.[] | select(.name == $m) | .activeWorkspace.id')
    if [ "$back" = "$ws0" ]; then echo "    back on workspace $ws0"; else echo "    WARNING: $mon shows workspace $back, it was $ws0"; fi
    if out=$(python3 -I "$PX" mix "$OUT/$mon-open-empty.ppm" "$OUT/status.json" "$mon" "$ox" "$oy" "$OUT/$mon-closed.ppm" $BAR_BG); then PASS=$((PASS + 1)); else
        [ $? -eq 2 ] || FAIL=$((FAIL + 1))
    fi
    sed 's/^/    /' <<<"$out"
done

echo
echo "mechabar.sh: $PASS ok, $FAIL failed. Screenshots: $OUT"
[ "$FAIL" -eq 0 ]
