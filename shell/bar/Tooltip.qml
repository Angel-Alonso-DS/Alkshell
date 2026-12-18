import QtQuick
import Quickshell
import "../core"
import "../theme"
import "Place.js" as Place

// Bar tooltip (FR-BAR-11): one instance per bar, reused for every block. A popup with no focus
// grab and an empty input region, so it takes neither keyboard focus nor pointer events (and a
// popout's grab is not touched). It appears `delay` ms after `request` and goes away on `release`.
PopupWindow {
    id: root

    // The bar window the popup hangs from.
    required property var bar
    property int delay: 400
    // The block body the tooltip belongs to, and its text; empty while nothing is requested.
    property Item target: null
    property string text: ""
    // Whether the popup is mapped (read by the tests).
    readonly property bool shown: root.visible

    // The pointer entered `item`: show `text` after the delay.
    function request(item: Item, text: string): void {
        root.target = item;
        root.text = text;
        if (!root.visible) {
            timer.restart();
            Log.debug("tooltip", "request");
        }
    }

    // The text of the hovered block changed.
    function update(item: Item, text: string): void {
        if (root.target === item)
            root.text = text;
    }

    // The pointer left `item` (or it was clicked): hide.
    function release(item: Item): void {
        if (root.target !== item)
            return;
        if (timer.running)
            Log.debug("tooltip", "cancelled");
        timer.stop();
        root.target = null;
        if (root.visible) {
            root.visible = false;
            Log.info("tooltip", "hidden");
        }
    }

    anchor.window: root.bar
    // Centred under the target, in the bar window's coordinates, and following it when it moves
    // (the zone changes width). The rect is the bar's last row: the popup hangs from the rect's
    // bottom edge, which is the bar's bottom edge.
    anchor.rect: root.target ? Qt.rect(Place.left(root.target), root.bar.height - 1, root.target.width, 1) : Qt.rect(0, 0, 1, 1)
    anchor.edges: Edges.Bottom
    anchor.gravity: Edges.Bottom
    anchor.adjustment: PopupAdjustment.SlideX
    implicitWidth: label.implicitWidth + 2 * (Theme.tooltipPaddingX + Theme.tooltipBorderWidth)
    implicitHeight: label.implicitHeight + 2 * Theme.tooltipBorderWidth
    visible: false
    color: "transparent"
    // Empty input region: the pointer goes through to whatever is below.
    mask: Region {}

    Timer {
        id: timer

        interval: root.delay
        onTriggered: {
            if (!root.target)
                return;
            root.visible = true;
            Log.info("tooltip", "shown");
        }
    }

    Rectangle {
        anchors.fill: parent
        radius: Theme.tooltipRadius
        color: Theme.background
        border.width: Theme.tooltipBorderWidth
        border.color: Theme.tooltipBorder

        Text {
            id: label

            anchors.centerIn: parent
            text: root.text
            textFormat: Text.PlainText
            color: Theme.foreground
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fontSize
            font.bold: false
        }
    }
}
