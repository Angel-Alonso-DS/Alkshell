pragma Singleton

import QtQuick
import Quickshell

// Roots of the kernel interfaces the adapters read. The tests point them at fixture trees.
Singleton {
    property string proc: "/proc"
    property string sys: "/sys"
}
