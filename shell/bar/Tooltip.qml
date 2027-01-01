import QtQuick
import Quickshell
import "../core"
import "../theme"
import "Place.js" as Place

// Bar tooltip (FR-BAR-11): one instance per bar, reused for every block. A popup with no focus
// grab and an empty input region, so it takes neither keyboard focus nor pointer events (and a
// popout's grab is not touched). It appears `delay` ms after `request` and goes away on `release`.
// The popup is mapped once, with the bar, and stays mapped: hiding only stops drawing (transparent
// window, nothing inside), so no surface is created and destroyed at each appearance.
PopupWindow {
    id: root

    // The bar window the popup hangs from.
    required property var bar
    property int delay: 400
    // The block body the tooltip belongs to, and its text; empty while nothing is requested.
    property Item target: null
    property string text: ""
    // Whether the tooltip is up (read by the tests). The popup itself stays mapped: only what it draws
    // changes.
    property bool open: false
    readonly property bool shown: root.open

    // The pointer entered `item`: show `text` after the delay.
    function request(item: Item, text: string): void {
        root.target = item;
        root.text = text;
        if (!root.open) {
            timer.restart();
            Log.debug("tooltip", "request");
        }
    }

    // Unmapped while the bar is mapped again (Bar.prepare), for the reason `detach` gives.
    property bool held: false
    onHeldChanged: {
        if (root.held) {
            timer.stop();
            root.target = null;
            root.open = false;
        }
    }

    // The bar is going away: unmap before its window is destroyed. A popup still mapped when its anchor
    // window dies is hidden from inside that window's destructor (PopupAnchor::onWindowDestroyed), and
    // Quickshell 0.3.0 crashed there (SIGSEGV in QGuiApplicationPrivate::processExposeEvent, seen on
    // Hyprland when the shell stopped). Ends the binding on `visible`: the tooltip is not used again.
    function detach(): void {
        timer.stop();
        root.target = null;
        root.open = false;
        root.visible = false;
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
        if (root.open) {
            root.open = false;
            Log.info("tooltip", "hidden");
        }
    }

    anchor.window: root.bar
    // Centred under the target, in the bar window's coordinates, and following it when it moves
    // (the zone changes width). The rect is the bar's last row: the popup hangs from the rect's
    // bottom edge, which is the bar's bottom edge. Without a target it rests under the left end of the
    // bar, never over a block.
    anchor.rect: root.target ? Qt.rect(Place.left(root.target), root.bar.height - 1, root.target.width, 1) : Qt.rect(0, root.bar.height - 1, 1, 1)
    anchor.edges: Edges.Bottom
    anchor.gravity: Edges.Bottom
    anchor.adjustment: PopupAdjustment.SlideX
    // 1 x 1 while hidden: the mapped popup is not repainted when its content goes away (it kept the last
    // frame, cropped, in sway), so what is left of it must be a single transparent corner pixel.
    implicitWidth: root.open ? label.implicitWidth + 2 * (Theme.tooltipPaddingX + Theme.tooltipBorderWidth) : 1
    implicitHeight: root.open ? label.implicitHeight + 2 * Theme.tooltipBorderWidth : 1
    // Mapped once with the bar and kept: no unmap and map at each appearance. Transparent, with an empty
    // input region, so while hidden it neither covers nor receives anything.
    visible: root.bar.visible && !root.held
    color: "transparent"
    // Empty input region: the pointer goes through to whatever is below.
    mask: Region {}

    Timer {
        id: timer

        interval: root.delay
        onTriggered: {
            if (!root.target)
                return;
            root.open = true;
            Log.info("tooltip", "shown");
        }
    }

    Rectangle {
        anchors.fill: parent
        visible: root.open
        radius: Theme.tooltipRadius
        color: Theme.background
        border.width: Theme.tooltipBorderWidth
        border.color: Theme.tooltipBorder

        Text {
            id: label

            anchors.centerIn: parent
            // Empty while hidden: the text and the size change when it appears, which is what makes the
            // mapped popup draw again (hiding or showing the rectangle alone is not repainted: measured in
            // sway).
            text: root.open ? root.text : ""
            textFormat: Text.PlainText
            color: Theme.foreground
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fontSize
            font.bold: false
        }
    }
}
