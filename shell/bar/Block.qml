import QtQuick
import "../core"
import "../popouts"
import "../theme"

// One module block: the coloured body that hosts the module, with the dividers its zone asks for.
// Module contract (N2): the root item may declare
//   readonly property string defaultTone   tone when `modules.<id>.tone` is unset ("a" if absent); "none":
//                                          no background and no dividers
//   property bool available                false hides the block (default true)
//   property string monitorName            set by the bar to its connector
//   readonly property string defaultAction "popout" when a click on the module opens its popout
//   property color textColor               set by the bar: text colour that reads on the block's tone
//   readonly property real fullWidth       elastic module: its width with no limit; it must not
//   property real widthLimit               be wider than `widthLimit` (set by the bar), eliding
//   function primary()                     left click when there is no action (FR-MENU-01)
//   function secondary()                   what a right click does
//   readonly property string hoverStyle    what a hover changes, as in style.css: "text" or "background"
//                                          (absent: nothing)
//   property bool barVisible               set by the bar: false while it is hidden (stop polling)
//   readonly property string tooltipText   text of the tooltip (FR-BAR-11); empty or absent: no tooltip
//   function tooltipRequested()            the pointer entered the block and its tooltip is about to be asked
//                                          (400 ms before it shows): the module may refresh what the text reads
Item {
    id: root

    required property string moduleId
    required property string screenName
    // "fade-in" / "fade-out" beside this module in the zone list.
    property bool fadeIn: false
    property bool fadeOut: false
    // Set by the zone. Opening divider: "" (none), "cap" (U+E0B6) or "fade" (▒▓) for the first of a
    // group; "before" (U+E0B6) or "after" (U+E0B4) between two blocks, with `prevTone` the other one.
    property string opening: ""
    property string prevTone: ""
    // Closing divider: "" (none), "cap" (U+E0B4) or "fade" (▓▒).
    property string closing: ""
    // Whether the bar is shown (FR-BAR-06).
    property bool barVisible: true
    // What an elastic block may take; see Zone.
    property real widthLimit: Infinity
    readonly property bool elastic: loader.item !== null && loader.item.fullWidth !== undefined
    // Its body with no limit (the zone decides what fits from this).
    // It reads the module itself, never `body.width`: for an elastic module that one follows the
    // limit, and depending on it even while the module loads closes a binding loop.
    readonly property real bodyWidth: loader.item === null ? 0 : loader.item.fullWidth !== undefined ? loader.item.fullWidth : loader.item.implicitWidth
    // Hidden by the zone for lack of room.
    property bool squeezed: false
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
        if (action === null) {
            if (loader.item && loader.item.primary !== undefined)
                loader.item.primary();
            return;
        }
        if (action.type === "exec")
            Modules.runAction(root.moduleId, action);
        else
            PopoutController.toggle(Modules.popoutOf(root.moduleId), root.screenName, root.button);
    }

    // The pointer entered (`over`) or left the body: the tooltip is asked for or released (FR-BAR-11). Called by
    // the HoverHandler, and by the tests, because sway headless has no pointer.
    function pointerOver(over: bool): void {
        if (root.tooltip === null || root.tooltipText === "")
            return;
        if (over) {
            if (loader.item.tooltipRequested !== undefined)
                loader.item.tooltipRequested();
            root.tooltip.request(body, root.tooltipText);
        } else {
            root.tooltip.release(body);
        }
    }

    // A right click, for the modules that declare `secondary()`.
    function secondaryActivate(): void {
        if (loader.item && loader.item.secondary !== undefined)
            loader.item.secondary();
    }

    // Whether the module has something to show, and whether it is shown.
    readonly property bool present: loader.status === Loader.Ready && loader.item.available !== false
    readonly property bool shown: root.present && !root.squeezed

    // The dividers as drawn (read by the tests): glyph, glyph colour and the colour behind it.
    // U+E0B6 is the next tone over the previous one, U+E0B4 the previous one over the next.
    readonly property string openingGlyph: ({ "cap": "\uE0B6", "fade": "\u2592\u2593", "before": "\uE0B6", "after": "\uE0B4" })[root.opening] || ""
    readonly property color openingColor: Theme.tone(root.opening === "after" ? root.prevTone : root.tone)
    readonly property color openingBackground: root.opening === "before" ? Theme.tone(root.prevTone) : root.opening === "after" ? Theme.tone(root.tone) : "transparent"
    readonly property string closingGlyph: ({ "cap": "\uE0B4", "fade": "\u2593\u2592" })[root.closing] || ""
    readonly property color closingColor: Theme.tone(root.tone)

    // A block that a click does something on shows the hover its module declares (style.css changes
    // the text of some and the background of others). `hovered` is writable for the tests: sway
    // headless has no pointer.
    property bool hovered: hover.hovered
    readonly property string hoverStyle: loader.item && loader.item.hoverStyle ? loader.item.hoverStyle : ""
    // Whether a left click does something: an action, or the module's own `primary()`.
    readonly property bool clickable: root.action !== null || (loader.item !== null && loader.item.primary !== undefined)
    readonly property bool highlighted: root.hovered && root.clickable && root.hoverStyle !== ""

    visible: root.shown
    implicitWidth: openingDivider.width + body.width + closingDivider.width
    implicitHeight: parent ? parent.height : 0

    Divider {
        id: openingDivider

        height: root.height
        glyph: root.openingGlyph
        foreground: root.openingColor
        color: root.openingBackground
    }

    Binding {
        target: loader.item
        property: "textColor"
        value: root.highlighted && root.hoverStyle === "text" ? Theme.hoverText : root.textColor
        when: loader.item !== null && loader.item.textColor !== undefined
    }

    Binding {
        target: loader.item
        property: "barVisible"
        value: root.barVisible
        when: loader.item !== null && loader.item.barVisible !== undefined
    }

    Binding {
        target: loader.item
        property: "widthLimit"
        value: root.widthLimit
        when: root.elastic
    }

    Rectangle {
        id: body

        x: openingDivider.width
        width: loader.item ? loader.item.implicitWidth : 0
        height: root.height
        readonly property bool tinted: root.highlighted && root.hoverStyle === "background"
        color: body.tinted ? Theme.hoverBackground : Theme.tone(root.tone)
        radius: body.tinted ? Theme.hoverRadius : 0

        HoverHandler {
            id: hover

            onHoveredChanged: root.pointerOver(hover.hovered)
        }

        TapHandler {
            enabled: root.clickable
            onTapped: root.activate()
        }

        TapHandler {
            acceptedButtons: Qt.RightButton
            onTapped: root.secondaryActivate()
        }

        Loader {
            id: loader

            anchors.fill: parent
            active: root.capability === "available"
            source: Modules.sourceFor(root.moduleId)
            onLoaded: {
                if (item.monitorName !== undefined)
                    loader.assignMonitor(item);
                Modules.reportLoaded(root.moduleId);
            }
            onStatusChanged: {
                // Loader does not expose the reason; a Component created from the same source does.
                if (status === Loader.Error)
                    Modules.reportFailed(root.moduleId, Qt.createComponent(source).errorString());
            }
            // A module is loaded by path, so its type is unknown here; the contract makes `monitorName`
            // optional and the caller has checked that this one has it.
            function assignMonitor(module: var): void {
                module.monitorName = root.screenName;
            }
        }
    }

    Divider {
        id: closingDivider

        x: openingDivider.width + body.width
        height: root.height
        glyph: root.closingGlyph
        foreground: root.closingColor
        color: "transparent"
    }
}
