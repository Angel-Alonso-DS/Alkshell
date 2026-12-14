#!/usr/bin/env bash
# FR-BAR-05 (P) in the Hyprland session — run it yourself, once per machine.
#
#   mechabar.sh
#
# Captures the alkshell bar and the Waybar bar of every monitor, one PNG each, and asks you to compare
# them. It only reads: it does not start, stop or configure either bar. Start Waybar yourself if it is not
# running (with both up, one sits below the other).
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

echo "Compare each pair of PNGs (open them one above the other):"
ask "Workspaces alone in its group (U+E0B6 ... U+E0B4); menu and window without a background?" 
ask "Centre: temperature, memory and cpu joined with U+E0B6 caps, then ▓▒; the NixOS logo alone between U+E0B6 and U+E0B4?"
ask "Then ▒▓ opens the time, and time and date join with U+E0B4?"
ask "Right: the backlight and battery group ends in ▓▒ (laptop); the power menu button without a background?"
ask "Same tones block by block, and dividers of the same size as Waybar's?"
echo "  Expected differences until stage C: no network, bluetooth, mpris, audio or notifications."
echo
echo "mechabar.sh: $PASS ok, $FAIL failed. Screenshots: $OUT"
[ "$FAIL" -eq 0 ]
