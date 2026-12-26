.pragma library

// `ip -j -4 addr show dev <if>` -> "a.b.c.d/len" of the first IPv4 address, or "".
function ipv4(text) {
    let list;
    try {
        list = JSON.parse(text);
    } catch (e) {
        return "";
    }
    if (!Array.isArray(list))
        return "";
    for (const entry of list) {
        for (const a of entry.addr_info || []) {
            if (a.family === "inet" && typeof a.local === "string" && Number.isInteger(a.prefixlen))
                return a.local + "/" + a.prefixlen;
        }
    }
    return "";
}
