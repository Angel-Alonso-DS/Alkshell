pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Wayland
import "../core"
import "../popouts"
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
        const box = zone => ({ x: content.x + zone.x, width: zone.width, cut: zone.clip });
        return { left: box(zoneLeft), center: box(zoneCenter), right: box(zoneRight) };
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
    onBarHoveredChanged: root.reveal()
    onEdgeHoveredChanged: root.reveal()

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
    visible: root.shown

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
    exclusiveZone: root.autoHide ? 0 : root.settings.height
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

    // The bar's only tooltip (FR-BAR-11), reused by every block.
    Tooltip {
        id: barTooltip

        bar: root
    }

    Item {
        anchors.fill: parent

        HoverHandler {
            id: barHover
        }
    }

    // Content area inside the border and the padding.
    Item {
        id: content

        // Between the centre zone and each side one.
        readonly property int zoneGap: zoneCenter.width > 0 ? 8 : 0
        // Right edge available to the zones (the problems indicator takes its own).
        readonly property real end: width - indicator.width
        // A bar that is not shown has no width to fit into: nothing is limited or hidden then.
        readonly property bool laidOut: root.shown && width > 0

        x: Theme.borderWidth + Theme.paddingSide
        y: Theme.paddingTop
        width: parent.width - 2 * (Theme.borderWidth + Theme.paddingSide)
        height: parent.height - Theme.paddingTop - Theme.paddingBottom - Theme.borderWidth

        Zone {
            id: zoneLeft

            anchors.left: parent.left
            canHide: true
            // With no centre zone each side has half, or whatever the other one leaves free.
            maxWidth: content.laidOut ? zoneCenter.width > 0 ? Math.max(0, zoneCenter.x - content.zoneGap) : Math.max(content.width / 2, content.end - zoneRight.naturalWidth) : Infinity
            ids: root.settings.modules.left
            screenName: root.connector
            tooltip: barTooltip
            barVisible: root.shown
        }

        Zone {
            id: zoneCenter

            // Centred on the screen; it has priority over the side zones.
            x: Math.max(0, Math.min(Math.round((content.width - width) / 2), content.end - width))
            maxWidth: content.laidOut ? content.end : Infinity
            ids: root.settings.modules.center
            screenName: root.connector
            tooltip: barTooltip
            barVisible: root.shown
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
            maxWidth: content.laidOut ? Math.max(0, content.end - (zoneCenter.width > 0 ? zoneCenter.x + zoneCenter.width + content.zoneGap : zoneLeft.width)) : Infinity
            ids: root.settings.modules.right
            screenName: root.connector
            tooltip: barTooltip
            barVisible: root.shown
        }
    }
}
