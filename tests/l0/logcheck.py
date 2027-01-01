#!/usr/bin/env python3
"""The warnings of a shell log, as the launcher's memory tests judge them (FR-LAUN-11).

    logcheck.py <log>     prints them by kind; exits 1 if there is one of no known kind

- icons: Qt's complaint about a defective icon file of the user's theme. Not a failure (spec rev 362):
  counted and shown apart.
- known: not the launcher's and documented in CLAUDE.md: playerctld with no player, and the one refusal of
  the desktop portal at start. Counted and shown apart too.
- other: anything else. A failure.

qt.svg is not silenced anywhere: a warning about any file outside an `icons` directory is "other".
"""
import re, sys

ANSI = re.compile(r"\x1b\[[0-9;]*m")
WARNING = re.compile(r"^\s*(WARN|ERROR)\b")
ICON = re.compile(r"^\s*WARN qt\.svg: /\S*/icons/[^:]+\.svgz?:\d+:\d+: ")
KNOWN = (
    re.compile(r"^\s*WARN quickshell\.dbus\.properties: .*playerctld"),
    re.compile(r"^\s*WARN qt\.qpa\.services: Failed to register with host portal .*App info not found for "),
)


def classify(lines):
    kinds = {"icons": [], "known": [], "other": []}
    for line in lines:
        line = ANSI.sub("", line).rstrip("\n")
        if not WARNING.match(line):
            continue
        kind = "icons" if ICON.match(line) else "known" if any(k.match(line) for k in KNOWN) else "other"
        kinds[kind].append(line.strip())
    return kinds


def report(lines):
    """Prints the three kinds; true when there is no "other" one."""
    kinds = classify(lines)
    files = sorted({re.sub(r"^WARN qt\.svg: (.*?):\d+:\d+: .*", r"\1", w) for w in kinds["icons"]})
    print(f"  INFO icon file warnings (theme): {len(kinds['icons'])}" + "".join(f"\n         {f}" for f in files))
    print(f"  INFO known warnings: {len(kinds['known'])}" + "".join(f"\n         {w[:150]}" for w in sorted(set(kinds["known"]))))
    other = kinds["other"]
    print(f"  {'ok  ' if not other else 'FAIL'} other warnings or errors: {len(other)}" + "".join(f"\n         {w[:200]}" for w in other[:5]))
    return not other


if __name__ == "__main__":
    with open(sys.argv[1], errors="replace") as f:
        sys.exit(0 if report(f) else 1)
