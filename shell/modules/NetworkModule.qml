import QtQuick
import "../core"
import "../services"
import "Format.js" as Format

// Network state: an icon (FR-BAR-04), followed by the ESSID on Wi-Fi with `modules.network.essid`.
// Its action has no default.
ButtonGlyph {
    readonly property string defaultTone: "a"
    readonly property string hoverStyle: "text"

    // FR-BAR-11: network, IP and signal, or the state.
    readonly property string tooltipText: NetworkStatus.available ? Format.networkTooltip(NetworkStatus.state, NetworkStatus.essid, NetworkStatus.address, NetworkStatus.signalStrength) : ""

    // The address is read again when the pointer arrives, so the tooltip shows the current one.
    function tooltipRequested(): void {
        NetworkStatus.refresh();
    }

    readonly property bool _essid: Config.effective.modules.network !== undefined && Config.effective.modules.network.essid === true

    // 4 px at the left, 6 px at the right (style.css).
    padding: 10
    offset: -1
    glyph: Format.network(NetworkStatus.state, NetworkStatus.signalStrength, _essid ? NetworkStatus.essid : "")
}
