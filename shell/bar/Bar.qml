import QtQuick
import Quickshell
import Quickshell.Wayland
import "../core"
import "../theme"

// One bar per screen (FR-BAR-01): anchored top, left and right; the exclusive zone equals the
// height. The window is transparent and the background is a Rectangle of its own (FR-BAR-05;
// no MultiEffect, which draws nothing with the software renderer).
PanelWindow {
    id: root

    // Problems indicator state, read by the tests through shell status.
    readonly property var indicatorState: indicator.severity

    // The block of module `id`, or null; for the tests.
    function block(id: string): var {
        for (const zone of [zoneLeft, zoneCenter, zoneRight]) {
            const found = zone.blocks().find(b => b.moduleId === id);
            if (found)
                return found;
        }
        return null;
    }

    // Settings of this connector merged over monitors.default (FR-CONF-10).
    readonly property var settings: Monitors.settingsFor(root.screen.name)

    // FR-BAR-06. A hidden bar has no surface: its exclusive zone is released.
    readonly property bool shown: BarVisibility.visibleOn(root.screen.name, root.settings.visibility)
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
    exclusiveZone: root.settings.height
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

    // Content area inside the border and the padding.
    Item {
        id: content

        x: Theme.borderWidth + Theme.paddingSide
        y: Theme.paddingTop
        width: parent.width - 2 * (Theme.borderWidth + Theme.paddingSide)
        height: parent.height - Theme.paddingTop - Theme.paddingBottom - Theme.borderWidth

        Zone {
            id: zoneLeft

            anchors.left: parent.left
            ids: root.settings.modules.left
            screenName: root.screen.name
            tooltip: barTooltip
            barVisible: root.shown
        }

        Zone {
            id: zoneCenter

            anchors.horizontalCenter: parent.horizontalCenter
            ids: root.settings.modules.center
            screenName: root.screen.name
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
            ids: root.settings.modules.right
            screenName: root.screen.name
            tooltip: barTooltip
            barVisible: root.shown
        }
    }
}
