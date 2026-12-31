"""Memory verdict of memory.sh (FR-MENU-09; final criterion approved on 2026-12-31, before measuring it in the
real sessions; warnings are the shell's part).

    memory_verdict.py <series> <rejected openings>

<series>: one line per open/close cycle, "cycle pss uss [nofile]" (kB). nofile is on every multiple of SAMPLE:
the Pss without files, that is, the total Pss minus that of the mappings backed by a file with a path (memfd and
/dev/shm count as memory). Both memory conditions use only those samples. Prints one line per condition and exits
0 only if all of them hold. A series that is not the cycles 1 to 20000 with every sample cannot be judged. Reads
files only.

History of the limits: the growth limit went from 5120 to 8192 kB on 2026-12-31, after series without any
simulated leak showed up to 5879 kB over 20000 cycles. That growth is mostly warm-up (the first 250 cycles are
cold: the JavaScript heap goes from about 3.9 MB to more than 6 MB), plus the phase of the heap's oscillation and
a small libwayland leak. No further changes: if it fails, the failure is documented.
"""
import sys

CYCLES = 20000
SAMPLE = 50           # cycles between samples of the Pss without files
SLOPE_FROM = 4000     # least squares over the samples of the cycles SLOPE_FROM to CYCLES
SLOPE_MAX = 0.2       # kB per cycle
EDGE = 250            # cycles whose samples are averaged at each end of the series
GROWTH_MAX = 8192     # kB, mean of the last EDGE cycles over the mean of the first EDGE

series, rejected = sys.argv[1], int(sys.argv[2])
rows = [tuple(map(int, line.split())) for line in open(series) if line.strip()]
samples = [(r[0], r[3]) for r in rows if r[0] % SAMPLE == 0 and len(r) == 4]
if [r[0] for r in rows] != list(range(1, CYCLES + 1)) or [n for n, _ in samples] != list(range(SAMPLE, CYCLES + 1, SAMPLE)):
    print(f"  FAIL memory: the series has {len(rows)} lines and {len(samples)} samples, "
          f"not the cycles 1 to {CYCLES} with a sample every {SAMPLE}: not judged")
    sys.exit(1)

tail = [(n, p) for n, p in samples if n >= SLOPE_FROM]
mx = sum(n for n, _ in tail) / len(tail)
my = sum(p for _, p in tail) / len(tail)
slope = sum((n - mx) * (p - my) for n, p in tail) / sum((n - mx) ** 2 for n, _ in tail)
first = [p for n, p in samples if n <= EDGE]
last = [p for n, p in samples if n > CYCLES - EDGE]
growth = sum(last) / len(last) - sum(first) / len(first)

checks = [
    (f"slope over cycles {SLOPE_FROM}-{CYCLES}: {slope:+.3f} kB/cycle (<= +{SLOPE_MAX})", slope <= SLOPE_MAX),
    (f"mean of the last {EDGE} cycles over the first {EDGE}: {growth:+.0f} kB (<= +{GROWTH_MAX})", growth <= GROWTH_MAX),
    (f"openings rejected: {rejected} (none allowed)", rejected == 0),
]
for text, good in checks:
    print(f"  {'ok  ' if good else 'FAIL'} memory: {text}")
sys.exit(0 if all(good for _, good in checks) else 1)
