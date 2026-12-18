.pragma library

// Where an item is in its window, read through the chain of `x` of its ancestors: used in a binding,
// it is evaluated again whenever the item or any ancestor moves or resizes (`mapToItem` is not
// reactive), so a tooltip or a popout hung from a block follows it.
function left(item) {
    let x = 0;
    for (let it = item; it; it = it.parent)
        x += it.x;
    return x;
}

function centre(item) {
    return left(item) + item.width / 2;
}
