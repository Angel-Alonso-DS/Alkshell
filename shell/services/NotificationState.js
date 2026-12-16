.pragma library

// One line of `swaync-client -swb`: { "text": "<count>", "alt": "[dnd-]none|notification|…" }.
// Returns { count, dnd }, or null for a line that is not that.
function parse(line) {
    let data;
    try {
        data = JSON.parse(line);
    } catch (e) {
        return null;
    }
    const count = data ? parseInt(data.text, 10) : NaN;
    if (isNaN(count) || typeof data.alt !== "string")
        return null;
    return { count: count, dnd: data.alt.indexOf("dnd") >= 0 };
}
