pragma Singleton

import QtQuick
import Quickshell

// The one place where polling is paused (FR-BAR-08): every polling Timer stops while `paused`.
// Nothing sets it yet; the bar's visibility does (N3 stage B).
Singleton {
    property bool paused: false
}
