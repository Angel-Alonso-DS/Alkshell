.pragma library

// The narrowest an elastic block gets (an icon and "…") before its zone is cut instead.
const MIN_ELASTIC = 48;

// The width limit of each elastic block, given the `space` they share and the widths they would
// take without a limit: the ones that fit in an equal share keep their width and leave the rest to
// the others. Infinity when all of them fit.
function limit(space, wants) {
    const sorted = wants.slice().sort((a, b) => a - b);
    let left = space;
    for (let i = 0; i < sorted.length; i++) {
        const share = left / (sorted.length - i);
        if (sorted[i] > share)
            return Math.max(MIN_ELASTIC, Math.floor(share));
        left -= sorted[i];
    }
    return Infinity;
}

// The dividers of a zone's shown blocks, `items` = [{ tone, fadeIn, fadeOut }] in order (the rules
// in Zone.qml): [{ opening, prevTone, closing }].
function dividers(items) {
    const fadeIn = items.map(b => b.fadeIn);
    const fadeOut = items.map(b => b.fadeOut);
    // Where a pair of cuts is dropped the groups join with the divider, even between equal tones.
    const joined = items.map(() => false);
    for (let i = 1; i < items.length; i++) {
        if (fadeOut[i - 1] && fadeIn[i]) {
            fadeOut[i - 1] = fadeIn[i] = false;
            joined[i] = true;
        }
    }
    const out = [];
    let previous = null;
    let fadedIn = false;
    for (let i = 0; i < items.length; i++) {
        const block = items[i];
        const flat = block.tone === "none";
        const starts = previous === null || previous.tone === "none" || fadeOut[i - 1] || fadeIn[i];
        if (starts)
            fadedIn = fadeIn[i];
        const next = i + 1 < items.length ? items[i + 1] : null;
        const ends = next === null || next.tone === "none" || fadeIn[i + 1] || fadeOut[i];
        out.push({
            opening: flat ? "" : starts ? (fadeIn[i] ? "fade" : "cap") : previous.tone === block.tone && !joined[i] ? "" : fadedIn ? "after" : "before",
            prevTone: !starts && !flat ? previous.tone : "",
            closing: flat || !ends ? "" : fadeOut[i] ? "fade" : "cap"
        });
        previous = block;
    }
    return out;
}

// The width of a zone showing `items`, each with the body `body(item)`; `glyphs` are the divider
// widths { capOpen, capClose, fadeOpen, fadeClose }.
function width(items, body, glyphs) {
    const opening = { "": 0, cap: glyphs.capOpen, fade: glyphs.fadeOpen, before: glyphs.capOpen, after: glyphs.capClose };
    const closing = { "": 0, cap: glyphs.capClose, fade: glyphs.fadeClose };
    return dividers(items).reduce((sum, d, i) => sum + opening[d.opening] + body(items[i]) + closing[d.closing], 0);
}

// Never hidden for lack of room.
const ALWAYS = ["menu", "workspaces", "powermenu"];

// The ids to hide, one by one, until the rest fits in `space` with its elastic blocks at their
// narrowest: first mpris, then window, then from the zone's inner end (its left one for the right
// zone, `keepRight`).
function hidden(items, space, keepRight, glyphs) {
    const narrowest = b => b.elastic ? Math.min(b.body, MIN_ELASTIC) : b.body;
    const kept = items.slice();
    const out = [];
    while (width(kept, narrowest, glyphs) > space + 0.5) {
        const inner = keepRight ? kept : kept.slice().reverse();
        const victim = kept.find(b => b.id === "mpris") || kept.find(b => b.id === "window") || inner.find(b => ALWAYS.indexOf(b.id) < 0);
        if (!victim)
            break;
        out.push(victim.id);
        kept.splice(kept.indexOf(victim), 1);
    }
    return out;
}
