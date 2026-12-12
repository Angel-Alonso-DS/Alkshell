import QtQuick
import Quickshell
import "../core"
import "../theme"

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
        if (root.visible)
            root.place();
        else
            timer.restart();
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
        timer.stop();
        root.target = null;
        if (root.visible) {
            root.visible = false;
            Log.info("tooltip", "hidden");
        }
    }

    // Anchors the popup centred under the target, in the bar window's coordinates.
    function place(): void {
        const p = root.target.mapToItem(null, 0, 0);
        root.anchor.rect = Qt.rect(p.x, root.bar.height, root.target.width, 1);
    }

    anchor.window: root.bar
    anchor.edges: Edges.Bottom
    anchor.gravity: Edges.Bottom
    anchor.adjustment: PopupAdjustment.SlideX
    implicitWidth: label.implicitWidth + 24
    implicitHeight: label.implicitHeight + 12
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
            root.place();
            root.visible = true;
            Log.info("tooltip", "shown");
        }
    }

    Rectangle {
        anchors.fill: parent
        radius: Theme.cornerRadius
        color: Qt.rgba(Theme.background.r, Theme.background.g, Theme.background.b, Math.max(Theme.barOpacity, 0.9))
        border.width: Theme.borderWidth
        border.color: Qt.rgba(Theme.border.r, Theme.border.g, Theme.border.b, Theme.borderAlpha)

        Text {
            id: label

            anchors.centerIn: parent
            text: root.text
            textFormat: Text.PlainText
            color: Theme.foreground
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fontSize
            font.bold: Theme.fontBold
        }
    }
}
