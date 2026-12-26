.pragma library

// Pure formatting and state logic of the N2 modules, kept free of Quickshell types so the
// tests can call it with injected values.

const GLYPH = {
    workspaceActive: "",
    workspaceDefault: "",
    time: "",
    date: String.fromCodePoint(0xF0E17),
    batteryCharging: String.fromCodePoint(0xF0241),
    menu: String.fromCodePoint(0xF40E),
    powermenu: String.fromCodePoint(0x23FB),
    monitor: String.fromCodePoint(0xF0379),
    usb: String.fromCodePoint(0xF02CA),
    volumeMuted: String.fromCodePoint(0xF075F),
    mediaPlaying: String.fromCodePoint(0xF03E4),
    mediaPaused: String.fromCodePoint(0xF040A),
    notifications: String.fromCodePoint(0xF009A),
    notificationsOff: String.fromCodePoint(0xF009B),
    networkEthernet: String.fromCodePoint(0xF0200),
    networkDisconnected: String.fromCodePoint(0xF092F),
    networkDisabled: String.fromCodePoint(0xF092E),
    bluetoothOff: String.fromCodePoint(0xF00B2),
    bluetoothOn: String.fromCodePoint(0xF00B0),
    bluetoothConnected: String.fromCodePoint(0xF00B1)
};

// Polled indicators: icons per level, as the reference waybar.nix.
const LEVEL_ICONS = {
    cputemp: { normal: 0xF10C3, warning: 0xF0E03, critical: 0xF0E01 },
    memory: { normal: 0xF061A, warning: 0xF0027, critical: 0xF0027 },
    cpu: { normal: 0xF035B, warning: 0xF0028, critical: 0xF0028 }
};
const BACKLIGHT_ICONS = [0xE38D, 0xE3D3, 0xE3D1, 0xE3CF, 0xE3CE, 0xE3CD, 0xE3CA, 0xE3C8, 0xE39B].map(c => String.fromCodePoint(c));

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

// Tooltips (FR-BAR-11), text as the reference's tooltip-format in English; "" means no tooltip.

// "Discharging: 2h 5min" / "Charging: 0h 40min" as Waybar's "{H}h {M}min" (truncated minutes); without
// an estimate, or when it is not charging or discharging, the state alone.
function batteryTooltip(state, seconds) {
    const labels = { charging: "Charging", discharging: "Discharging", full: "Fully charged", empty: "Empty", idle: "Not charging" };
    const label = labels[state];
    if (label === undefined)
        return "";
    if ((state === "charging" || state === "discharging") && seconds > 0) {
        const minutes = Math.floor(seconds / 60);
        return label + ": " + Math.floor(minutes / 60) + "h " + (minutes % 60) + "min";
    }
    return label;
}

// "Memory: 6/15 GiB", GiB with no decimals as Waybar's {used:0.0f}/{total:0.0f}.
function memoryTooltip(usedKb, totalKb) {
    if (!(totalKb > 0))
        return "";
    return "Memory: " + (usedKb / 1048576).toFixed(0) + "/" + (totalKb / 1048576).toFixed(0) + " GiB";
}

// "Power profile: performance"; the policy as the popout names it (power-saver, normal, performance).
function powerTooltip(policy) {
    return policy ? "Power profile: " + policy : "";
}

// Wi-Fi: "Network: <essid>", "IP: a/len" and "Signal: N%"; wired: "Ethernet" and the IP; otherwise the state.
// The IP line is left out when the address is not known.
function networkTooltip(state, essid, address, signal) {
    const ip = address ? "IP: " + address : "";
    const lines = state === "wifi" ? ["Network: " + essid, ip, "Signal: " + signal + "%"] : state === "ethernet" ? ["Ethernet", ip] : state === "disabled" ? ["Wi-Fi disabled"] : state === "disconnected" ? ["Disconnected"] : [];
    return lines.filter(l => l !== "").join("\n");
}

// "Device: <name>" for each connected device; otherwise the state ("off" or "on", with none connected).
function bluetoothTooltip(state, names) {
    if (state === "off")
        return "Bluetooth off";
    if (state === "on")
        return "No device connected";
    if (state === "connected" && names.length > 0)
        return names.map(n => "Device: " + n).join("\n");
    return "";
}

// "Output: <sink description>".
function audioTooltip(sinkName) {
    return sinkName ? "Output: " + sinkName : "";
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

function level(value, warning, critical) {
    return value >= critical ? "critical" : value >= warning ? "warning" : "normal";
}

function indicator(kind, value, shownValue, warning, critical) {
    const tone = level(value, warning, critical);
    return { text: String.fromCodePoint(LEVEL_ICONS[kind][tone]) + " " + shownValue, tone: tone };
}

// "<icon> 43.6°C": warning from 65, critical from 80. Only critical changes the colour (style.css).
function cpuTemperature(celsius) {
    const out = indicator("cputemp", celsius, celsius.toFixed(1) + "°C", 65, 80);
    return { text: out.text, tone: out.tone === "warning" ? "normal" : out.tone };
}

// "<icon> NN%": warning from 75, critical from 90.
function memory(percent) {
    return indicator("memory", percent, percent + "%", 75, 90);
}

function cpu(percent) {
    return indicator("cpu", percent, percent + "%", 75, 90);
}

// "<icon> NN%": nine icons, one every 11 points (Waybar's format-icons).
function backlight(percent) {
    return { text: BACKLIGHT_ICONS[Math.max(0, Math.min(8, Math.floor(percent / 11)))] + " " + percent + "%", tone: "normal" };
}

// The focused window's title on one line, at most 50 characters (the last one an ellipsis);
// "Desktop" without a window or a title (FR-BAR-04). Counts code points, not UTF-16 units.
function windowTitle(title) {
    const text = String(title).replace(/\s*[\r\n]+\s*/g, " ");
    if (text === "")
        return "Desktop";
    const chars = Array.from(text);
    return chars.length > 50 ? chars.slice(0, 49).join("") + "…" : text;
}

// Volume from quiet to loud, and Wi-Fi signal from weak to strong (waybar.nix).
const VOLUME_ICONS = [0xF057F, 0xF0580, 0xF057E].map(c => String.fromCodePoint(c));
const WIFI_ICONS = [0xF091F, 0xF0922, 0xF0925, 0xF0928].map(c => String.fromCodePoint(c));

// The icon for `percent` in a list ordered from low to high, in equal steps.
function levelIcon(icons, percent) {
    return icons[Math.max(0, Math.min(icons.length - 1, Math.floor(percent * icons.length / 100)))];
}

// "<icon> NN%"; muted has its own icon (FR-BAR-10).
function audio(percent, muted) {
    return (muted ? GLYPH.volumeMuted : levelIcon(VOLUME_ICONS, percent)) + " " + percent + "%";
}

// "<icon> title - artist" on one line, at most 60 characters (the last one an ellipsis).
function media(title, artist, paused) {
    const track = [title, artist].filter(t => t !== "").join(" - ").replace(/\s*[\r\n]+\s*/g, " ");
    const chars = Array.from((paused ? GLYPH.mediaPaused : GLYPH.mediaPlaying) + " " + track);
    return chars.length > 60 ? chars.slice(0, 59).join("") + "…" : chars.join("");
}

function network(state, signalStrength, essid) {
    if (state === "wifi") {
        const icon = levelIcon(WIFI_ICONS, signalStrength);
        return essid ? icon + " " + essid.replace(/\s*[\r\n]+\s*/g, " ") : icon;
    }
    return state === "ethernet" ? GLYPH.networkEthernet : state === "disabled" ? GLYPH.networkDisabled : GLYPH.networkDisconnected;
}

function bluetooth(state) {
    return state === "connected" ? GLYPH.bluetoothConnected : state === "on" ? GLYPH.bluetoothOn : GLYPH.bluetoothOff;
}

// A bell, struck through with "do not disturb", and the count when there is any.
function notifications(count, dnd) {
    return (dnd ? GLYPH.notificationsOff : GLYPH.notifications) + (count > 0 ? " " + count : "");
}
