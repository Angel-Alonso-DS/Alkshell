.pragma library

// Name of the transient unit of a launched application (FR-LAUN-07), in the form systemd defines for
// applications: app-<launcher>-<ApplicationID>@<random>.service, the id escaped as `systemd-escape` does.

// A unit name holds at most 255 bytes; this is what is left after "app-alkshell-", "@<8>.service".
const MAX_ID = 222;

// UTF-8 bytes of one character (`for…of` already joins surrogate pairs).
function utf8(ch) {
    return encodeURIComponent(ch).replace(/%([0-9A-F]{2})|[\s\S]/g, (m, hex) => String.fromCharCode(hex ? parseInt(hex, 16) : m.charCodeAt(0)));
}

function escapeId(id) {
    let out = "";
    for (const ch of String(id)) {
        let piece = "";
        if (ch === "/")
            piece = "-";
        else if (/^[A-Za-z0-9:_]$/.test(ch) || (ch === "." && out !== ""))
            piece = ch;
        else
            for (const byte of utf8(ch))
                piece += "\\x" + (0x100 + byte.charCodeAt(0)).toString(16).slice(1);
        if (out.length + piece.length > MAX_ID)
            break;
        out += piece;
    }
    return out;
}

// `random`: a number in [0, 1).
function appUnit(id, random) {
    const suffix = (0x100000000 + Math.floor(random * 0x100000000)).toString(16).slice(1);
    return "app-alkshell-" + escapeId(id) + "@" + suffix + ".service";
}
