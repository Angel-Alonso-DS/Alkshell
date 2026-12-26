.pragma library

// Parsers of the kernel files the polled adapters read.

// The aggregate "cpu" line of /proc/stat -> { total, idle } in ticks, or null.
// idle includes iowait; guest ticks are already counted in user and nice.
function stat(text) {
    const m = /^cpu +(.*)$/m.exec(text);
    if (!m)
        return null;
    const v = m[1].trim().split(/ +/).slice(0, 8).map(Number);
    if (v.length < 4 || v.some(n => !isFinite(n)))
        return null;
    return { total: v.reduce((a, b) => a + b, 0), idle: v[3] + (v[4] || 0) };
}

// Busy share, 0 to 100, between two stat() samples; null when no time passed.
function usage(prev, cur) {
    const total = cur.total - prev.total;
    if (total <= 0)
        return null;
    return Math.max(0, Math.min(100, Math.round(100 * (total - (cur.idle - prev.idle)) / total)));
}

// /proc/meminfo -> used share, 0 to 100 (MemTotal - MemAvailable), or null.
function memory(text) {
    const total = /^MemTotal: +(\d+) kB/m.exec(text);
    const free = /^MemAvailable: +(\d+) kB/m.exec(text);
    if (!total || !free || Number(total[1]) <= 0)
        return null;
    return Math.max(0, Math.min(100, Math.round(100 * (1 - Number(free[1]) / Number(total[1])))));
}

// /proc/meminfo -> { totalKb, usedKb } (used = MemTotal - MemAvailable), or null.
function memoryKb(text) {
    const total = /^MemTotal: +(\d+) kB/m.exec(text);
    const free = /^MemAvailable: +(\d+) kB/m.exec(text);
    if (!total || !free || Number(total[1]) <= 0)
        return null;
    const t = Number(total[1]);
    return { totalKb: t, usedKb: Math.max(0, Math.min(t, t - Number(free[1]))) };
}

// A sysfs value that is one integer, or null.
function integer(text) {
    const s = String(text).trim();
    return /^-?\d+$/.test(s) ? Number(s) : null;
}
