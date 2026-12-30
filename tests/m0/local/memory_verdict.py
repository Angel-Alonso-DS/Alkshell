"""Memory verdict of memory.sh (FR-MENU-09, approved 2026-12-29 and 2026-12-30; warnings are the shell's part).

    memory_verdict.py <series> <rejected openings>

<series>: lines "cycle pss [uss]" (kB), one per open/close cycle. Prints one line per condition and exits 0 only
if all of them hold. A series that is not the cycles 1 to 10000 cannot be judged. Reads files only.
"""
import sys

CYCLES = 10000
SLOPE_FROM = 6000     # least squares over the cycles SLOPE_FROM to CYCLES
SLOPE_MAX = 0.25      # kB per cycle
EDGE = 250            # cycles averaged at each end of the series
GROWTH_MAX = 5120     # kB, mean of the last EDGE over the mean of the first EDGE

series, rejected = sys.argv[1], int(sys.argv[2])
rows = [tuple(map(int, line.split()[:2])) for line in open(series) if line.strip()]
if [n for n, _ in rows] != list(range(1, CYCLES + 1)):
    print(f"  FAIL memory: the series has {len(rows)} lines, not the cycles 1 to {CYCLES}: not judged")
    sys.exit(1)

tail = [(n, p) for n, p in rows if n >= SLOPE_FROM]
mx = sum(n for n, _ in tail) / len(tail)
my = sum(p for _, p in tail) / len(tail)
slope = sum((n - mx) * (p - my) for n, p in tail) / sum((n - mx) ** 2 for n, _ in tail)
growth = sum(p for _, p in rows[-EDGE:]) / EDGE - sum(p for _, p in rows[:EDGE]) / EDGE

checks = [
    (f"slope over cycles {SLOPE_FROM}-{CYCLES}: {slope:+.3f} kB/cycle (<= +{SLOPE_MAX})", slope <= SLOPE_MAX),
    (f"mean of the last {EDGE} cycles over the first {EDGE}: {growth:+.0f} kB (<= +{GROWTH_MAX})", growth <= GROWTH_MAX),
    (f"openings rejected: {rejected} (none allowed)", rejected == 0),
]
for text, good in checks:
    print(f"  {'ok  ' if good else 'FAIL'} memory: {text}")
sys.exit(0 if all(good for _, good in checks) else 1)
