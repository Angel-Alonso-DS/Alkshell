.pragma library

// Search of the launcher (FR-LAUN-02, FR-SEC-11). Pure: it takes plain objects with `id`, `name`,
// `genericName` and `keywords` (desktop entries) and logs nothing (FR-SEC-10).

const LIMIT_QUERY = 128;
const LIMIT_RESULTS = 200;

// Ranks, best first.
const EXACT = 0, NAME_START = 1, WORD_START = 2, INSIDE = 3, SUBSEQUENCE = 4, OTHER = 5, NONE = -1;

// Characters after which a word of a name starts.
const SEPARATOR = /[\s\-_.\/()\[\]:+,&'"|]/;

// Without case or accents.
function fold(text) {
    return String(text).normalize("NFD").replace(/[\u0300-\u036f]/g, "").toLowerCase();
}

// The query as it is kept: at most LIMIT_QUERY characters.
function clamp(query) {
    return Array.from(String(query)).slice(0, LIMIT_QUERY).join("");
}

// The index `search` reads; build it once per list of entries.
function prepare(entries) {
    const index = entries.map(entry => ({
                entry: entry,
                id: String(entry.id),
                name: fold(entry.name),
                fields: [entry.genericName].concat(Array.from(entry.keywords || [])).filter(f => f).map(fold)
            }));
    // Alphabetical order: what an empty query lists, and what settles the ties of a rank.
    index.sort((a, b) => a.name < b.name ? -1 : a.name > b.name ? 1 : a.id < b.id ? -1 : a.id > b.id ? 1 : 0);
    return index;
}

function isSubsequence(word, name) {
    let at = 0;
    for (let i = 0; i < name.length && at < word.length; i++) {
        if (name[i] === word[at])
            at++;
    }
    return at === word.length;
}

function rankWord(item, word) {
    let at = item.name.indexOf(word);
    if (at === 0)
        return NAME_START;
    if (at > 0) {
        for (; at > 0; at = item.name.indexOf(word, at + 1)) {
            if (SEPARATOR.test(item.name[at - 1]))
                return WORD_START;
        }
        return INSIDE;
    }
    if (isSubsequence(word, item.name))
        return SUBSEQUENCE;
    return item.fields.some(field => field.indexOf(word) >= 0) ? OTHER : NONE;
}

// Every word must match; the entry ranks as its worst word, unless the whole query is its name or
// starts it.
function rank(item, words) {
    let worst = NAME_START;
    for (const word of words) {
        const r = rankWord(item, word);
        if (r === NONE)
            return NONE;
        worst = Math.max(worst, r);
    }
    const phrase = words.join(" ");
    return item.name === phrase ? EXACT : item.name.startsWith(phrase) ? NAME_START : worst;
}

// The matching entries, best first, at most LIMIT_RESULTS.
function search(index, query) {
    const words = fold(clamp(query)).split(/\s+/).filter(w => w !== "");
    if (words.length === 0)
        return index.slice(0, LIMIT_RESULTS).map(item => item.entry);
    const ranked = [[], [], [], [], [], []];
    for (const item of index) {
        const r = rank(item, words);
        if (r !== NONE)
            ranked[r].push(item.entry);
    }
    return [].concat(...ranked).slice(0, LIMIT_RESULTS);
}
