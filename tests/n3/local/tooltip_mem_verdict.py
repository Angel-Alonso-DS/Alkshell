"""Memory verdict of tooltip.sh (FR-BAR-11, conditions 1 to 3; the fourth, no warnings in the log, is the shell's).

    tooltip_mem_verdict.py <series> <mem-summary> <cycles>

<series>: lines "cycle pss rss" (kB). <mem-summary>: lines "idle rss pss" and "aftergc rss pss" (kB).
Prints one line per condition and exits 0 only if all of them hold. Reads files only: it can re-process a saved run.
"""
import sys

SLOPE_MAX = 0.5   # kB per cycle, least squares over the second half of the series
PEAK_MAX = 512    # kB over the idle Pss, highest Pss of the whole series
GC_MAX = 256      # kB over the idle Pss, after two collections

series, summary, n = sys.argv[1], sys.argv[2], int(sys.argv[3])
rows = [tuple(map(int, line.split())) for line in open(series) if line.strip()]
saved = {}
for line in open(summary):
    k, *v = line.split()
    saved[k] = int(v[1])   # the Pss column (the line is "name rss pss")

idle = saved.get("idle")
h = [r for r in rows if r[0] > n // 2]
mx = sum(r[0] for r in h) / len(h)
my = sum(r[1] for r in h) / len(h)
slope = sum((r[0] - mx) * (r[1] - my) for r in h) / sum((r[0] - mx) ** 2 for r in h)
peak = max(r[1] for r in rows) - idle
gc = saved.get("aftergc")
checks = [
    (f"slope over cycles {n // 2 + 1}-{n}: {slope:+.2f} kB/cycle (<= +{SLOPE_MAX})", slope <= SLOPE_MAX),
    (f"peak over idle: {peak:+d} kB (idle {idle} kB, highest {idle + peak} kB; <= +{PEAK_MAX})", peak <= PEAK_MAX),
    (f"after two collections: {gc - idle:+d} kB over idle ({gc} kB; <= +{GC_MAX})" if gc is not None
     else "after two collections: no figure (the unit needs ALKSHELL_DEBUG=1)",
     gc is not None and gc - idle <= GC_MAX),
]
for text, good in checks:
    print(f"  {'ok  ' if good else 'FAIL'} memory: {text}")
sys.exit(0 if all(g for _, g in checks) else 1)
