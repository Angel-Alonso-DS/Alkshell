.pragma library

// The words a zone list takes besides module ids (FR-BAR-05): "fade-out" closes the group of the
// module written before it with ▓▒ and "fade-in" opens the group of the module after it with ▒▓.
const FADE_OUT = "fade-out";
const FADE_IN = "fade-in";

function isMark(entry) {
    return entry === FADE_OUT || entry === FADE_IN;
}

// A zone list as modules: [{ id, fadeIn, fadeOut }]. A mark belongs to the module beside it on its
// own side (not to one further away), so it goes with that module when it is not shown.
function parse(entries) {
    const out = [];
    for (let i = 0; i < entries.length; i++) {
        if (!isMark(entries[i]))
            out.push({ id: entries[i], fadeIn: entries[i - 1] === FADE_IN, fadeOut: entries[i + 1] === FADE_OUT });
    }
    return out;
}

// The list without the ids that fail `known` and without the marks that belonged to them.
function clean(entries, known) {
    return entries.filter((entry, i) => {
        if (entry === FADE_OUT)
            return i > 0 && !isMark(entries[i - 1]) && known(entries[i - 1]);
        if (entry === FADE_IN)
            return i + 1 < entries.length && !isMark(entries[i + 1]) && known(entries[i + 1]);
        return known(entry);
    });
}
