.pragma library

// Pure formatting and state logic of the N2 modules, kept free of Quickshell types so the
// tests can call it with injected values.

const GLYPH = {
    workspaceActive: "",
    workspaceDefault: "",
    time: "",
    date: String.fromCodePoint(0xF0E17),
    batteryCharging: String.fromCodePoint(0xF0241)
};

// Battery icons, from empty to full (10 levels).
const BATTERY_ICONS = [0xF008E, 0xF007B, 0xF007C, 0xF007D, 0xF007E, 0xF007F, 0xF0080, 0xF0081, 0xF0082, 0xF0079].map(c => String.fromCodePoint(c));

function pad2(n) {
    return (n < 10 ? "0" : "") + n;
}

// "<icon> HH:mm"
function timeText(date) {
    return GLYPH.time + " " + pad2(date.getHours()) + ":" + pad2(date.getMinutes());
}

// "hh:mm AM/PM" as Waybar's {:%I:%M %p} (tooltip of the time module, FR-BAR-11)
function time12Text(date) {
    const h = date.getHours();
    return pad2(h % 12 === 0 ? 12 : h % 12) + ":" + pad2(date.getMinutes()) + " " + (h < 12 ? "AM" : "PM");
}

// " <icon> dd-MM"
function dateText(date) {
    return " " + GLYPH.date + " " + pad2(date.getDate()) + "-" + pad2(date.getMonth() + 1);
}

// Battery from a fraction (0 to 1) and the charging flag.
// Returns { percent, icon, text, tone }: tone is "charging", "critical", "warning" or "normal".
// The icon index is min(9, floor(percent / 10)) over the displayed (rounded) percentage.
function battery(fraction, charging) {
    const percent = Math.max(0, Math.min(100, Math.round(fraction * 100)));
    const icon = charging ? GLYPH.batteryCharging : BATTERY_ICONS[Math.min(9, Math.floor(percent / 10))];
    let tone = "normal";
    if (charging)
        tone = "charging";
    else if (percent <= 10)
        tone = "critical";
    else if (percent <= 20)
        tone = "warning";
    return { percent: percent, icon: icon, text: icon + " " + percent + "%", tone: tone };
}

// Look of one workspace: { glyph, state } with state "focused" (accent, large), "visible"
// (text colour) or "idle".
function workspaceLook(ws) {
    if (ws.focused)
        return { glyph: GLYPH.workspaceActive, state: "focused" };
    if (ws.active)
        return { glyph: GLYPH.workspaceActive, state: "visible" };
    return { glyph: GLYPH.workspaceDefault, state: "idle" };
}
