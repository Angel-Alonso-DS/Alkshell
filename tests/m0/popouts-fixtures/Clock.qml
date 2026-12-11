pragma Singleton

import QtQuick
import Quickshell

// TEST ONLY: replaces services/Clock.qml in a throwaway copy of shell/. `now` is set by the
// harness target (setNow), so a test fixes the date and moves it across midnight.
Singleton {
    property date now: new Date(2026, 11, 10, 12, 0, 0)
}
