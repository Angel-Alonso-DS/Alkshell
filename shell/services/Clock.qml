pragma Singleton

import QtQuick
import Quickshell

// The current date for the popouts (the calendar), from the same source as the time and date
// modules: Quickshell's SystemClock, which waits for the next minute (FR-BAR-08: no polling).
// `now` changes with the minute, so a popout that is open when the day changes sees it.
Singleton {
    id: root

    readonly property date now: clock.date

    SystemClock {
        id: clock

        precision: SystemClock.Minutes
    }
}
