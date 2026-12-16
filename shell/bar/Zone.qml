pragma ComponentBehavior: Bound

import QtQuick
import "../core/Groups.js" as Groups

// A bar zone: blocks in groups, with the dividers of the reference bar (FR-BAR-05). A group opens
// with U+E0B6 (or ▒▓ after a "fade-in") and closes with U+E0B4 (or ▓▒ before a "fade-out").
// Between neighbours it is U+E0B6, or U+E0B4 in a group opened with ▒▓, and nothing when both have
// the same tone. A block with tone "none"
// has no dividers and belongs to no group. Blocks that are not shown drop out, and a "fade-out" and
// a "fade-in" with no shown block between them are both ignored: the groups join.
Item {
    id: root

    // Module ids and the marks of core/Groups.js.
    required property var ids
    required property string screenName
    // Whether the bar is shown, passed on to the blocks.
    property bool barVisible: true
    // The bar's tooltip, passed on to the blocks.
    property var tooltip: null

    // Blocks in order, for the tests.
    function blocks(): var {
        const out = [];
        for (let i = 0; i < repeater.count; i++)
            out.push(repeater.itemAt(i));
        return out;
    }

    implicitWidth: row.implicitWidth
    implicitHeight: parent ? parent.height : 0

    // Tells each shown block how to open and whether it closes its group.
    function refresh(): void {
        const shown = root.blocks().filter(b => b && b.shown);
        const fadeIn = shown.map(b => b.fadeIn);
        const fadeOut = shown.map(b => b.fadeOut);
        // Where a pair of cuts is dropped the groups join with the divider, even between equal tones.
        const joined = shown.map(() => false);
        for (let i = 1; i < shown.length; i++) {
            if (fadeOut[i - 1] && fadeIn[i]) {
                fadeOut[i - 1] = fadeIn[i] = false;
                joined[i] = true;
            }
        }
        let previous = null;
        let fadedIn = false;
        for (let i = 0; i < shown.length; i++) {
            const block = shown[i];
            const flat = block.tone === "none";
            const starts = previous === null || previous.tone === "none" || fadeOut[i - 1] || fadeIn[i];
            if (starts)
                fadedIn = fadeIn[i];
            block.opening = flat ? "" : starts ? (fadeIn[i] ? "fade" : "cap") : previous.tone === block.tone && !joined[i] ? "" : fadedIn ? "after" : "before";
            block.prevTone = !starts && !flat ? previous.tone : "";
            const next = i + 1 < shown.length ? shown[i + 1] : null;
            const ends = next === null || next.tone === "none" || fadeIn[i + 1] || fadeOut[i];
            block.closing = flat || !ends ? "" : fadeOut[i] ? "fade" : "cap";
            previous = block;
        }
    }

    Row {
        id: row

        height: root.height

        Repeater {
            id: repeater

            model: Groups.parse(root.ids)
            onItemAdded: root.refresh()
            onItemRemoved: root.refresh()

            delegate: Block {
                required property var modelData

                moduleId: modelData.id
                fadeIn: modelData.fadeIn
                fadeOut: modelData.fadeOut
                screenName: root.screenName
                tooltip: root.tooltip
                barVisible: root.barVisible
                onShownChanged: root.refresh()
                onToneChanged: root.refresh()
            }
        }
    }
}
