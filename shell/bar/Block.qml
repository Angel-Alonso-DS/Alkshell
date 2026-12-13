import QtQuick
import "../core"
import "../popouts"
import "../theme"

// One module block: its opening divider plus the coloured body that hosts the module.
// Module contract (N2): the root item may declare
//   readonly property string defaultTone   tone when `modules.<id>.tone` is unset ("a" if absent)
//   property bool available                false hides the block (default true)
//   property string monitorName            set by the bar to its connector
//   readonly property string defaultAction "popout" when a click on the module opens its popout
//   property color textColor               set by the bar: text colour that reads on the block's tone
//   property bool barVisible               set by the bar: false while it is hidden (stop polling)
//   readonly property string tooltipText   text of the tooltip (FR-BAR-11); empty or absent: no tooltip
Item {
    id: root

    required property string moduleId
    required property string screenName
    // Colour of the previous visible block in the zone; "" when this one is first.
    property string prevTone: ""
    // Whether the bar is shown (FR-BAR-06).
    property bool barVisible: true
    // The bar's tooltip (FR-BAR-11); null in tests that build a block alone.
    property var tooltip: null
    readonly property string tooltipText: loader.item && loader.item.tooltipText !== undefined ? loader.item.tooltipText : ""
    onTooltipTextChanged: {
        if (root.tooltip && hover.hovered)
            root.tooltip.update(body, root.tooltipText);
    }

    readonly property string tone: {
        const configured = Config.effective.modules[root.moduleId];
        if (configured && configured.tone)
            return configured.tone;
        const own = loader.item ? loader.item.defaultTone : undefined;
        return own ? own : "a";
    }
    // Colour that reads on this block's tone; the module takes it through `textColor` if it has one.
    readonly property color textColor: Theme.toneText(root.tone)
    // The module's capability: it only loads when "available" (FR-MENU-11).
    readonly property string capability: Modules.capabilityState(root.moduleId)
    readonly property bool missing: root.capability === "unavailable" || root.capability === "unknown"
    onMissingChanged: {
        if (root.missing)
            Modules.reportUnavailable(root.moduleId);
    }
    Component.onCompleted: {
        if (root.missing)
            Modules.reportUnavailable(root.moduleId);
    }

    // The coloured body (the module's button), for anchoring a popout under it and for the tests.
    readonly property Item button: body

    // What a click does (FR-MENU-01): the configured action, else the module's own default.
    readonly property var action: Modules.actionFor(root.moduleId, loader.item && loader.item.defaultAction ? loader.item.defaultAction : "")

    // A click: an `exec` action runs through Modules (and Exec); a `popout` action opens or
    // closes the module's popout under this block's body (FR-MENU-01, FR-MENU-04).
    function activate(): void {
        if (root.tooltip)
            root.tooltip.release(body);
        const action = root.action;
        if (action === null)
            return;
        if (action.type === "exec")
            Modules.runAction(root.moduleId, action);
        else
            PopoutController.toggle(root.moduleId, root.screenName, root.button);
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

    Binding {
        target: loader.item
        property: "textColor"
        value: root.textColor
        when: loader.item !== null && loader.item.textColor !== undefined
    }

    Binding {
        target: loader.item
        property: "barVisible"
        value: root.barVisible
        when: loader.item !== null && loader.item.barVisible !== undefined
    }

    Rectangle {
        id: body

        x: opening.width
        width: loader.item ? loader.item.implicitWidth : 0
        height: root.height
        color: Theme.tone(root.tone)

        HoverHandler {
            id: hover

            enabled: root.tooltip !== null && root.tooltipText !== ""
            onHoveredChanged: {
                if (hover.hovered)
                    root.tooltip.request(body, root.tooltipText);
                else
                    root.tooltip.release(body);
            }
        }

        TapHandler {
            enabled: root.action !== null
            onTapped: root.activate()
        }

        Loader {
            id: loader

            anchors.fill: parent
            active: root.capability === "available"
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
