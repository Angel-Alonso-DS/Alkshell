import QtQuick
import Quickshell
import "../services"
import "../theme"
import "registry.js" as Registry

// The popout window (FR-MENU-02): a popup anchored to the bar, with a focus grab whose window
// list holds only this window. It hangs from the bottom edge of the bar at `request.left`
// (FR-MENU-08; the controller computed it). Created by PopoutHost, only while it is open.
PopupWindow {
    id: root

    // The request this window was created for (PopoutController.current at that moment).
    property var request: null
    readonly property var content: contentLoader.item

    function show(): void {
        root.request = PopoutController.current;
        root.visible = true;
    }

    // Keys the controller forwards (FR-MENU-03): move the selection and activate it.
    function handleKey(name: string): void {
        if (!root.content)
            return;
        if (name === "Up" || name === "Left")
            root.content.move(-1);
        else if (name === "Down" || name === "Right")
            root.content.move(1);
        else if (name === "Return" || name === "Enter")
            root.content.activateSelected();
    }

    // What the popout shows, for the tests.
    function describe(): var {
        return { id: root.request.id, monitor: root.request.monitor, title: root.content ? root.content.title : "", width: root.width, height: root.height, rows: root.content ? root.content.describe() : [] };
    }

    function _keyName(key: int): string {
        switch (key) {
        case Qt.Key_Escape:
            return "Escape";
        case Qt.Key_Up:
            return "Up";
        case Qt.Key_Down:
            return "Down";
        case Qt.Key_Left:
            return "Left";
        case Qt.Key_Right:
            return "Right";
        case Qt.Key_Return:
            return "Return";
        case Qt.Key_Enter:
            return "Enter";
        }
        return "";
    }

    anchor.window: root.request ? root.request.window : null
    anchor.rect: root.request ? Qt.rect(root.request.left, root.request.window.height, 1, 1) : Qt.rect(0, 0, 1, 1)
    anchor.edges: Edges.Top | Edges.Left
    anchor.gravity: Edges.Bottom | Edges.Right
    anchor.adjustment: PopupAdjustment.None
    implicitWidth: root.request ? root.request.width : 0
    implicitHeight: frame.implicitHeight
    visible: false
    color: "transparent"

    Component.onCompleted: {
        PopoutController.surface = root;
        root.show();
    }
    Component.onDestruction: {
        if (PopoutController.surface === root)
            PopoutController.surface = null;
    }

    FocusGrab {
        windows: [root]
        active: root.visible
        onCleared: PopoutController.grabCleared()
    }

    Rectangle {
        id: frame

        readonly property int padding: 12

        anchors.fill: parent
        implicitHeight: header.height + contentLoader.height + 2 * frame.padding
        radius: Theme.cornerRadius
        color: Qt.rgba(Theme.background.r, Theme.background.g, Theme.background.b, Theme.barOpacity)
        border.width: Theme.borderWidth
        border.color: Qt.rgba(Theme.border.r, Theme.border.g, Theme.border.b, Theme.borderAlpha)

        Item {
            id: keys

            anchors.fill: parent
            focus: true
            Keys.onPressed: event => {
                const name = root._keyName(event.key);
                if (name !== "") {
                    PopoutController.key(name);
                    event.accepted = true;
                }
            }
        }

        Item {
            id: header

            x: frame.padding
            y: frame.padding
            width: parent.width - 2 * frame.padding
            height: 28

            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: root.content ? root.content.title : ""
                textFormat: Text.PlainText
                color: Theme.foreground
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontSize
                font.bold: Theme.fontBold
            }

            Rectangle {
                id: closeButton

                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                width: 28
                height: 28
                radius: 6
                color: closeHover.hovered ? Theme.hoverBackground : "transparent"

                Text {
                    anchors.centerIn: parent
                    text: ""
                    textFormat: Text.PlainText
                    color: closeHover.hovered ? Theme.hoverForeground : Theme.foreground
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.fontSize
                    font.bold: Theme.fontBold
                }

                HoverHandler {
                    id: closeHover
                }

                TapHandler {
                    onTapped: PopoutController.close("button")
                }
            }
        }

        Loader {
            id: contentLoader

            x: frame.padding
            y: frame.padding + header.height
            width: parent.width - 2 * frame.padding
            height: contentLoader.implicitHeight
            source: root.request ? Qt.resolvedUrl(Registry.POPOUTS[root.request.id].file) : ""
            onStatusChanged: {
                if (status === Loader.Error)
                    PopoutController.windowFailed("the content of \"" + root.request.id + "\" failed to load: " + Qt.createComponent(source).errorString());
            }
        }
    }
}
