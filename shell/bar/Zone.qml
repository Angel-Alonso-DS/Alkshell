pragma ComponentBehavior: Bound

import QtQuick
import "../core"
import "../core/Groups.js" as Groups
import "Fit.js" as Fit

// A bar zone: blocks in groups, with the dividers of the reference bar (FR-BAR-05). A group opens
// with U+E0B6 (or ▒▓ after a "fade-in") and closes with U+E0B4 (or ▓▒ before a "fade-out").
// Between neighbours it is U+E0B6, or U+E0B4 in a group opened with ▒▓, and nothing when both have
// the same tone. A block with tone "none"
// has no dividers and belongs to no group. Blocks that are not shown drop out, and a "fade-out" and
// a "fade-in" with no shown block between them are both ignored: the groups join.
//
// A zone is never wider than `maxWidth`: its elastic blocks (text of varying length) shrink first.
// A side zone (`canHide`) then hides whole blocks (Fit.hidden), and the dividers follow as with any
// block that is not shown. What still does not fit is cut at the zone's inner end.
Item {
    id: root

    // Module ids and the marks of core/Groups.js.
    required property var ids
    required property string screenName
    // Whether the bar is shown, passed on to the blocks.
    property bool barVisible: true
    // The bar's tooltip, passed on to the blocks.
    property var tooltip: null

    property real maxWidth: Infinity
    // Which end stays when the zone is cut: the right one for the right zone.
    property bool keepRight: false
    // Whether whole blocks may be hidden for lack of room (the side zones).
    property bool canHide: false

    // The blocks that have something to show, with their width. Nothing here depends on what is
    // hidden or limited, so there is no loop.
    readonly property var _items: {
        const out = [];
        for (let i = 0; i < repeater.count; i++) {
            const block = repeater.itemAt(i) as Block;
            if (block && block.present)
                out.push({ id: block.moduleId, tone: block.tone, fadeIn: block.fadeIn, fadeOut: block.fadeOut, elastic: block.elastic, body: block.bodyWidth });
        }
        return out;
    }
    readonly property var _glyphs: ({ capOpen: capOpen.width, capClose: capClose.width, fadeOpen: fadeOpen.width, fadeClose: fadeClose.width })
    readonly property var _hidden: root.canHide ? Fit.hidden(root._items, root.maxWidth, root.keepRight, root._glyphs) : []
    readonly property var _kept: root._items.filter(b => root._hidden.indexOf(b.id) < 0)

    // The width the zone would take with no limit.
    readonly property real naturalWidth: Fit.width(root._items, b => b.body, root._glyphs)
    readonly property real _elasticLimit: {
        const elastic = root._kept.filter(b => b.elastic).map(b => b.body);
        return Fit.limit(root.maxWidth - Fit.width(root._kept, b => b.elastic ? 0 : b.body, root._glyphs), elastic);
    }

    // For shell status.
    readonly property var hidden: root._hidden
    readonly property string hiddenIds: root._hidden.join(",")
    onHiddenIdsChanged: Log.debug("bar", root.screenName + " " + (root.keepRight ? "right" : "left") + " zone, hidden for lack of room: " + (root.hiddenIds || "none"))

    // To measure the dividers.
    Divider {
        id: capOpen

        visible: false
        glyph: "\uE0B6"
    }
    Divider {
        id: capClose

        visible: false
        glyph: "\uE0B4"
    }
    Divider {
        id: fadeOpen

        visible: false
        glyph: "\u2592\u2593"
    }
    Divider {
        id: fadeClose

        visible: false
        glyph: "\u2593\u2592"
    }

    // Blocks in order, for the tests.
    function blocks(): var {
        const out = [];
        for (let i = 0; i < repeater.count; i++)
            out.push(repeater.itemAt(i));
        return out;
    }

    implicitWidth: Math.min(row.implicitWidth, root.maxWidth)
    // Only when it does not fit: nothing changes otherwise.
    clip: row.implicitWidth > root.maxWidth
    implicitHeight: parent ? parent.height : 0

    // Tells each shown block how to open and whether it closes its group.
    function refresh(): void {
        const shown = root.blocks().filter(b => b && b.shown);
        const dividers = Fit.dividers(shown);
        for (let i = 0; i < shown.length; i++) {
            shown[i].opening = dividers[i].opening;
            shown[i].prevTone = dividers[i].prevTone;
            shown[i].closing = dividers[i].closing;
        }
    }

    Row {
        id: row

        x: root.keepRight ? root.width - row.implicitWidth : 0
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
                widthLimit: root._elasticLimit
                squeezed: root._hidden.indexOf(modelData.id) >= 0
                onShownChanged: root.refresh()
                onToneChanged: root.refresh()
            }
        }
    }
}
