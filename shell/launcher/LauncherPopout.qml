pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import "../core"
import "../popouts"
import "../services"
import "../theme"
import "Search.js" as Search

// The launcher (FR-LAUN-09): a popout with a search field and a grid of applications. The field
// always has the keyboard (FR-LAUN-05), so it handles the navigation keys itself. It exists only
// while the popout is open (FR-LAUN-11). Nothing here logs what is typed (FR-SEC-10).
Item {
    id: root

    readonly property string title: "Applications"
    readonly property var grid: Config.effective.launcher.grid
    readonly property var index: Search.prepare(Applications.entries)
    readonly property var results: Search.search(root.index, field.text)
    // Index into `results`. Typing goes back to the first one (FR-LAUN-02); the list being read again
    // does not: Quickshell empties and refills it, for instance when a keyboard is plugged in.
    property int cursor: 0
    readonly property int selected: Math.max(0, Math.min(root.cursor, root.results.length - 1))
    onSelectedChanged: root.reveal()
    onResultsChanged: Qt.callLater(root.reveal)

    function reveal(): void {
        view.positionViewAtIndex(root.selected, GridView.Contain);
    }

    readonly property int fieldHeight: 32
    readonly property int spacing: 8
    implicitHeight: root.fieldHeight + root.spacing + root.grid.rows * root.grid.cellHeight

    // Keys (FR-LAUN-05): Up, Down, Left, Right move in the grid, Next and Previous cell by cell
    // (Tab, Shift+Tab); Return and Enter launch. Nothing wraps.
    function handleKey(name: string): void {
        const count = root.results.length;
        if (count === 0)
            return;
        const columns = root.grid.columns;
        let next = root.selected;
        if (name === "Return" || name === "Enter") {
            root.launch(root.selected);
            return;
        } else if (name === "Left" || name === "Previous") {
            next -= 1;
        } else if (name === "Right" || name === "Next") {
            next += 1;
        } else if (name === "Up") {
            if (next >= columns)
                next -= columns;
        } else if (name === "Down") {
            if (next + columns < count)
                next += columns;
            else if (Math.floor(next / columns) < Math.floor((count - 1) / columns))
                next = count - 1;
        }
        root.cursor = Math.max(0, Math.min(count - 1, next));
    }

    // Launches the entry `at` and closes: at once for a click, after the key's release for a key.
    function launch(at: int): void {
        const entry = root.results[at];
        if (!entry)
            return;
        Applications.launch(entry);
        PopoutController.closeByKey("launch");
    }

    // The name of the key this event stands for, or "" when the field keeps it.
    function keyName(event: var): string {
        const ctrl = (event.modifiers & Qt.ControlModifier) !== 0;
        const shift = (event.modifiers & Qt.ShiftModifier) !== 0;
        switch (event.key) {
        case Qt.Key_Escape:
            return "Escape";
        case Qt.Key_Return:
            return "Return";
        case Qt.Key_Enter:
            return "Enter";
        case Qt.Key_Tab:
            return shift ? "Previous" : "Next";
        case Qt.Key_Backtab:
            return "Previous";
        case Qt.Key_Up:
            return "Up";
        case Qt.Key_Down:
            return "Down";
        // With Shift they select text (changing modes with them comes with the second mode).
        case Qt.Key_Left:
            return shift ? "" : "Left";
        case Qt.Key_Right:
            return shift ? "" : "Right";
        case Qt.Key_J:
            return ctrl ? "Down" : "";
        case Qt.Key_K:
            return ctrl ? "Up" : "";
        }
        return "";
    }

    function setQuery(text: string): void {
        field.text = text;
    }

    // A name is wrapped between words only: a word wider than the cell is cut with an ellipsis first.
    // Each name is measured once: the grid is rebuilt many times while the applications are first read.
    readonly property var fitted: new Map()
    function fitWords(name: string, width: real): string {
        if (width <= 0)
            return name;
        const key = width + " " + name;
        let text = root.fitted.get(key);
        if (text === undefined) {
            text = name.split(" ").map(word => nameMetrics.elidedText(word, Qt.ElideRight, width)).join(" ");
            root.fitted.set(key, text);
        }
        return text;
    }

    FontMetrics {
        id: nameMetrics

        font.family: Theme.fontFamily
        font.pixelSize: Math.round(Theme.fontSize * 13 / 16)
    }

    // What a cell draws, for the tests.
    function iconKind(cell: var): string {
        return cell ? (cell.hasIcon ? "image" : "glyph") : "none";
    }

    function labelOf(cell: var): var {
        return cell ? cell.label : null;
    }

    // What the popout shows, for the tests.
    function describe(): var {
        const icons = [];
        const labels = [];
        for (let i = 0; i < Math.min(root.results.length, 10); i++) {
            icons.push(root.iconKind(view.itemAtIndex(i)));
            labels.push(root.labelOf(view.itemAtIndex(i)));
        }
        return {
            query: field.text,
            count: root.results.length,
            selected: root.selected,
            names: root.results.slice(0, 10).map(e => e.name),
            icons: icons,
            labels: labels,
            grid: { columns: view.width / view.cellWidth, rows: view.height / view.cellHeight, cellWidth: view.cellWidth, cellHeight: view.cellHeight, iconSize: root.grid.iconSize },
            empty: emptyText.visible
        };
    }

    Rectangle {
        width: parent.width
        height: root.fieldHeight
        radius: 8
        color: Theme.hoverBackground

        TextInput {
            id: field

            anchors.fill: parent
            leftPadding: 10
            rightPadding: 10
            verticalAlignment: TextInput.AlignVCenter
            clip: true
            maximumLength: Search.LIMIT_QUERY
            color: Theme.foreground
            selectionColor: Theme.accent
            selectedTextColor: Theme.background
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fontSize
            Component.onCompleted: field.forceActiveFocus()
            onTextChanged: root.cursor = 0

            Keys.onReleased: event => PopoutController.keyReleased(event)
            Keys.onPressed: event => {
                PopoutController.keyPressed(event);
                const name = root.keyName(event);
                if (name === "")
                    return;
                event.accepted = true;
                // A held Enter must not launch twice.
                if ((name === "Return" || name === "Enter") && event.isAutoRepeat)
                    return;
                PopoutController.key(name);
            }
        }

        Text {
            x: 10
            anchors.verticalCenter: parent.verticalCenter
            visible: field.text === ""
            text: "Search applications"
            textFormat: Text.PlainText
            color: Theme.foreground
            opacity: 0.5
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fontSize
        }
    }

    GridView {
        id: view

        y: root.fieldHeight + root.spacing
        anchors.horizontalCenter: parent.horizontalCenter
        width: root.grid.columns * root.grid.cellWidth
        height: root.grid.rows * root.grid.cellHeight
        cellWidth: root.grid.cellWidth
        cellHeight: root.grid.cellHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        keyNavigationEnabled: false
        model: root.results

        delegate: Rectangle {
            id: cell

            required property var modelData
            required property int index
            readonly property string source: {
                const icon = cell.modelData.icon;
                if (!icon)
                    return "";
                return icon.startsWith("/") ? "file://" + icon : Quickshell.iconPath(icon, true);
            }
            // No icon, or one that cannot be read: the generic glyph (FR-LAUN-02).
            readonly property bool hasIcon: cell.source !== "" && image.status !== Image.Error

            readonly property var label: ({ text: nameText.text, lines: nameText.lineCount, width: Math.ceil(nameText.contentWidth), room: Math.floor(nameText.width) })

            width: view.cellWidth
            height: view.cellHeight
            radius: 6
            color: cell.index === root.selected || hover.hovered ? Theme.hoverBackground : "transparent"

            Item {
                id: iconBox

                y: 10
                anchors.horizontalCenter: parent.horizontalCenter
                width: root.grid.iconSize
                height: root.grid.iconSize

                Image {
                    id: image

                    anchors.fill: parent
                    visible: cell.hasIcon
                    source: cell.source
                    sourceSize.width: root.grid.iconSize
                    sourceSize.height: root.grid.iconSize
                    fillMode: Image.PreserveAspectFit
                    asynchronous: true
                }

                Text {
                    anchors.centerIn: parent
                    visible: !cell.hasIcon
                    text: "\uF2D0"
                    textFormat: Text.PlainText
                    color: Theme.foreground
                    font.family: Theme.fontFamily
                    font.pixelSize: Math.round(root.grid.iconSize * 0.75)
                }
            }

            Text {
                id: nameText

                x: 4
                anchors.top: iconBox.bottom
                anchors.topMargin: 4
                width: parent.width - 8
                height: parent.height - y
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.WordWrap
                maximumLineCount: 2
                elide: Text.ElideRight
                text: root.fitWords(cell.modelData.name, width)
                textFormat: Text.PlainText
                color: cell.index === root.selected ? Theme.accent : Theme.foreground
                font: nameMetrics.font
            }

            HoverHandler {
                id: hover
            }

            TapHandler {
                onTapped: {
                    Applications.launch(cell.modelData);
                    PopoutController.close("launch");
                }
            }
        }
    }

    Text {
        id: emptyText

        anchors.centerIn: view
        visible: root.results.length === 0
        text: "No results"
        textFormat: Text.PlainText
        color: Theme.foreground
        font.family: Theme.fontFamily
        font.pixelSize: Theme.fontSize
        font.bold: Theme.fontBold
    }
}
