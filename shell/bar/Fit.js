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
