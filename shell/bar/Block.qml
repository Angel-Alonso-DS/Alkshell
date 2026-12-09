import QtQuick
import "../core"
import "../theme"

// One module block: its opening divider plus the coloured body that hosts the module.
// Module contract (N2): the root item may declare
//   readonly property string defaultTone   tone when `modules.<id>.tone` is unset ("a" if absent)
//   property bool available                false hides the block (default true)
//   property string monitorName            set by the bar to its connector
Item {
    id: root

    required property string moduleId
    required property string screenName
    // Colour of the previous visible block in the zone; "" when this one is first.
    property string prevTone: ""

    readonly property string tone: {
        const configured = Config.effective.modules[root.moduleId];
        if (configured && configured.tone)
            return configured.tone;
        const own = loader.item ? loader.item.defaultTone : undefined;
        return own ? own : "a";
    }
    readonly property bool shown: loader.status === Loader.Ready && loader.item.available !== false
    readonly property bool first: root.prevTone === ""

    // Opening divider (read by the tests): glyph, glyph colour and the colour behind it.
    readonly property string openingGlyph: root.first ? "\uE0B6" : "\uE0B4"
    readonly property color openingColor: Theme.tone(root.first ? root.tone : root.prevTone)
    readonly property color openingBackground: root.first ? "transparent" : Theme.tone(root.tone)

    visible: root.shown
    implicitWidth: opening.width + body.width
    implicitHeight: parent ? parent.height : 0

    // First block: U+E0B6 in its own tone over nothing. Otherwise: U+E0B4 in the previous
    // tone over this block's own colour.
    Rectangle {
        id: opening

        width: glyph.implicitWidth
        height: root.height
        color: root.openingBackground

        Text {
            id: glyph

            anchors.verticalCenter: parent.verticalCenter
            text: root.openingGlyph
            textFormat: Text.PlainText
            color: root.openingColor
            font.family: Theme.fontFamily
            font.pixelSize: Theme.dividerSize
            font.bold: Theme.fontBold
        }
    }

    Rectangle {
        id: body

        x: opening.width
        width: loader.item ? loader.item.implicitWidth : 0
        height: root.height
        color: Theme.tone(root.tone)

        Loader {
            id: loader

            anchors.fill: parent
            source: Modules.sourceFor(root.moduleId)
            onLoaded: {
                if (item.monitorName !== undefined)
                    item.monitorName = root.screenName;
                Modules.reportLoaded(root.moduleId);
            }
            onStatusChanged: {
                // Loader does not expose the reason; a Component created from the same source does.
                if (status === Loader.Error)
                    Modules.reportFailed(root.moduleId, Qt.createComponent(source).errorString());
            }
        }
    }
}
