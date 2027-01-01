pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Wayland
import "../core"
import "../popouts"
import "../services"
import "../theme"

// One bar per screen (FR-BAR-01): anchored top, left and right; the exclusive zone equals the
// height. The window is transparent and the background is a Rectangle of its own (FR-BAR-05;
// no MultiEffect, which draws nothing with the software renderer).
PanelWindow {
    id: root

    // Problems indicator state, read by the tests through shell status.
    readonly property var indicatorState: indicator.severity
    // Where each zone is, in the bar's coordinates, and whether it had to be cut (shell status).
    readonly property var zoneState: {
        const box = zone => ({ x: content.x + zone.x, width: zone.width, cut: zone.clip, hidden: zone.hidden });
        return { left: box(zoneLeft), center: box(zoneCenter), right: box(zoneRight) };
    }

    // Where each shown block's body is, in the coordinates of the screen the bar is on (for shell
    // status: the tests and the scripts find a block by its id, not by its colour).
    function boxes(): var {
        const out = [];
        for (const zone of [zoneLeft, zoneCenter, zoneRight]) {
            for (const b of zone.blocks()) {
                if (!b || !b.shown)
                    continue;
                const p = b.button.mapToItem(null, 0, 0);
                out.push({ id: b.moduleId, x: p.x + Theme.sideMargin, y: p.y, width: b.button.width, height: b.button.height, tone: b.tone });
            }
        }
        return out;
    }

    // The block of module `id`, or null; for the tests.
    function block(id: string): var {
        for (const zone of [zoneLeft, zoneCenter, zoneRight]) {
            const found = zone.blocks().find(b => b.moduleId === id);
            if (found)
                return found;
        }
        return null;
    }

    // The connector, as a value of its own. Showing the window makes Quickshell emit `screenChanged`
    // for the same screen; reading `screen.name` directly, `settings` and `shown` would be
    // re-evaluated while `shown` is still being applied to `visible` (a binding loop).
    readonly property string connector: root.screen.name
    // Settings of this connector merged over monitors.default (FR-CONF-10).
    readonly property var settings: Monitors.settingsFor(root.connector)

    // "auto" (FR-BAR-06): hidden until the pointer touches the top edge, hidden again `hideDelay`
    // after it leaves (never while a popout of this bar is open), and it reserves no space.
    readonly property bool autoHide: root.settings.visibility === "auto"
    // Writable for the tests: sway headless has no pointer.
    property bool barHovered: barHover.hovered
    property bool edgeHovered: false
    readonly property bool pointerOver: root.barHovered || root.edgeHovered
    readonly property bool held: root.pointerOver || PopoutController.openMonitor === root.connector

    function countDown(): void {
        if (root.autoHide && root.shown && !root.held)
            hideTimer.restart();
        else
            hideTimer.stop();
    }

    function reveal(): void {
        // Not `pointerOver`: it may not be re-evaluated yet inside these handlers.
        if (root.autoHide && (root.barHovered || root.edgeHovered) && !root.shown)
            BarVisibility.set(root.connector, true);
    }

    onShownChanged: root.countDown()
    onHeldChanged: root.countDown()
    onBarHoveredChanged: {
        root.logPointer();
        root.reveal();
    }
    onEdgeHoveredChanged: {
        root.logPointer();
        root.reveal();
    }

    // Debug: what an "auto" bar knows about the pointer.
    function logPointer(): void {
        if (root.autoHide)
            Log.debug("bar", "pointer " + root.connector + " bar=" + root.barHovered + " edge=" + root.edgeHovered);
    }

    Timer {
        id: hideTimer

        interval: root.settings.hideDelay
        onTriggered: BarVisibility.set(root.connector, false)
    }

    Connections {
        target: BarVisibility

        function onOpened(screenName: string): void {
            if (screenName === root.connector)
                root.countDown();
        }
    }

    // The strip that reveals an "auto" bar: 1 px at the top edge, the only thing left of the bar
    // while it is hidden. It stays mapped so the pointer keeps a surface under it.
    Loader {
        active: root.autoHide
        sourceComponent: PanelWindow {
            screen: root.screen
            anchors {
                top: true
                left: true
                right: true
            }
            implicitHeight: 1
            exclusiveZone: 0
            color: "transparent"
            WlrLayershell.namespace: "alkshell-bar-edge"

            Item {
                anchors.fill: parent

                HoverHandler {
                    onHoveredChanged: root.edgeHovered = hovered
                }
            }
        }
    }

    // FR-BAR-06. A hidden bar has no surface: its exclusive zone is released.
    readonly property bool shown: BarVisibility.visibleOn(root.connector, root.settings.visibility)
    // The launcher is the exception: it shows the bar of its monitor without reserving space.
    readonly property bool revealed: PopoutController.revealMonitor === root.connector
    readonly property bool onScreen: root.shown || root.revealed
    // Over a fullscreen window the bar is mapped again, in the overlay layer. Changing the layer of the
    // mapped surface does not do it: Quickshell 0.3.2 commits that only with a frame, and a covered
    // surface gets none (seen in a nested Hyprland 0.57.2).
    property bool raised: false
    property bool remapping: false
    visible: root.onScreen && !root.remapping
    WlrLayershell.layer: root.raised || (root.revealed && !root.shown) ? WlrLayer.Overlay : WlrLayer.Top

    // Called by PopoutController before a popout opens on this bar, and after the launcher closes: never
    // while a popup is anchored to the window that goes away.
    function prepare(reveals: bool): void {
        const raise = reveals && root.shown && Focus.fullscreenOn(root.connector);
        if (raise === root.raised)
            return;
        barTooltip.held = true;
        root.remapping = true;
        root.raised = raise;
        root.remapping = false;
        barTooltip.held = false;
    }

    function lower(): void {
        if (!root.revealed)
            root.prepare(false);
    }

    onRevealedChanged: {
        if (!root.revealed && root.raised)
            Qt.callLater(root.lower);
    }

    // An "auto" bar the launcher was showing stays for `hideDelay` once it closes.
    Connections {
        target: PopoutController

        function onAboutToClose(id: string, monitor: string, reason: string): void {
            if (monitor === root.connector && root.revealed && root.autoHide && !root.shown && reason !== "bar-hidden" && reason !== "error")
                BarVisibility.set(root.connector, true);
        }
    }

    anchors {
        top: true
        left: true
        right: true
    }
    margins {
        left: Theme.sideMargin
        right: Theme.sideMargin
    }
    implicitHeight: root.settings.height
    exclusiveZone: root.autoHide || !root.shown ? 0 : root.settings.height
    color: "transparent"
    WlrLayershell.namespace: "alkshell-bar"

    // The bottom corners are rounded and the top edge is flush with the screen: the rounded
    // rectangle extends above the window by the radius and the parent clips it.
    Item {
        anchors.fill: parent
        clip: true

        Rectangle {
            y: -Theme.cornerRadius
            width: parent.width
            height: parent.height + Theme.cornerRadius
            radius: Theme.cornerRadius
            color: Qt.rgba(Theme.background.r, Theme.background.g, Theme.background.b, Theme.barOpacity)
        }

        // Border over the background (as CSS border-box): fill transparent, 1 px ring.
        Rectangle {
            y: -Theme.cornerRadius
            width: parent.width
            height: parent.height + Theme.cornerRadius
            radius: Theme.cornerRadius
            color: "transparent"
            border.width: Theme.borderWidth
            border.color: Qt.rgba(Theme.border.r, Theme.border.g, Theme.border.b, Theme.borderAlpha)
        }
    }

    // FR-COMP-11: the renderer Qt Quick runs this window with (Software with the default).
    Item {
        id: renderer

        readonly property var names: ({
                [GraphicsInfo.Software]: "Software",
                [GraphicsInfo.OpenGL]: "OpenGL",
                [GraphicsInfo.Vulkan]: "Vulkan",
                [GraphicsInfo.Direct3D11]: "Direct3D11",
                [GraphicsInfo.Metal]: "Metal",
                [GraphicsInfo.Null]: "Null"
            })

        function report(): void {
            const name = renderer.names[GraphicsInfo.api];
            if (name !== undefined)
                Monitors.logRenderer(name);
        }

        GraphicsInfo.onApiChanged: renderer.report()
        Component.onCompleted: renderer.report()
    }

    // The bar's own destruction (monitor unplugged, shell stopping): the tooltip is unmapped first (see
    // Tooltip.detach) and the bar leaves the list `shell status` reads.
    Component.onDestruction: {
        barTooltip.detach();
        Monitors.dropBar(root);
    }

    // The bar's only tooltip (FR-BAR-11), reused by every block.
    Tooltip {
        id: barTooltip

        bar: root
    }

    // The whole surface. The bar's hover is on an ancestor of the content: on a sibling below it,
    // the HoverHandler of each block takes the pointer and the bar saw it only between blocks.
    Item {
        anchors.fill: parent

        HoverHandler {
            id: barHover
        }

        // Content area inside the border and the padding.
        Item {
            id: content

            // Where the centre zone goes (centred on the screen; it has priority) and the room left to
            // each side. In one binding, from the current width: apart, a side would be computed for
            // a moment with the new width and the old position of the centre, and hide blocks.
            readonly property var room: {
                const full = content.width;
                const centre = zoneCenter.width;
                // The problems indicator takes its own space at the right.
                const end = full - indicator.width;
                const x = Math.max(0, Math.min(Math.round((full - centre) / 2), end - centre));
                // A bar that is not on screen has no width to fit into: nothing is limited or hidden then.
                if (!root.onScreen || full <= 0)
                    return { centerX: x, center: Infinity, left: Infinity, right: Infinity };
                // With no centre zone each side has half, or whatever the other one leaves free.
                if (centre <= 0)
                    return { centerX: x, center: end, left: Math.max(full / 2, end - zoneRight.naturalWidth), right: Math.max(0, end - zoneLeft.width) };
                // 8 px between the centre zone and each side one.
                return { centerX: x, center: end, left: Math.max(0, x - 8), right: Math.max(0, end - x - centre - 8) };
            }

            x: Theme.borderWidth + Theme.paddingSide
            y: Theme.paddingTop
            width: parent.width - 2 * (Theme.borderWidth + Theme.paddingSide)
            height: parent.height - Theme.paddingTop - Theme.paddingBottom - Theme.borderWidth

            Zone {
                id: zoneLeft

                anchors.left: parent.left
                canHide: true
                maxWidth: content.room.left
                ids: root.settings.modules.left
                screenName: root.connector
                tooltip: barTooltip
                barVisible: root.onScreen
            }

            Zone {
                id: zoneCenter

                x: content.room.centerX
                maxWidth: content.room.center
                ids: root.settings.modules.center
                screenName: root.connector
                tooltip: barTooltip
                barVisible: root.onScreen
            }

            Indicator {
                id: indicator

                anchors.right: parent.right
            }

            Zone {
                id: zoneRight

                anchors.right: indicator.left
                keepRight: true
                canHide: true
                maxWidth: content.room.right
                ids: root.settings.modules.right
                screenName: root.connector
                tooltip: barTooltip
                barVisible: root.onScreen
            }
        }
    }
}
