pragma ComponentBehavior: Bound

import QtQuick
import "../services"
import "../theme"
import "Calendar.js" as Cal

// Calendar popout (FR-BAR-04: the date module's calendar): a month grid starting on Monday, in
// English whatever the locale. It opens on the current month (the popout is created for each
// opening). Left and right change the month, Enter returns to the current one. "Today" follows
// the clock (Clock), so it moves if the day changes while the popout is open. The style follows
// Waybar's clock#date: month in bold, weekdays in italic at alpha 0.8, days at alpha 0.9,
// today in bold and underlined at alpha 1.
Item {
    id: root

    readonly property int cell: 36
    readonly property int rows: 6

    // The month shown: taken from the clock once, when the popout is created, and then only
    // moved by the keys (so the clock changing the day does not turn the page).
    property int year: 0
    property int month: 0

    Component.onCompleted: root._showCurrent()

    readonly property string title: Cal.title(root.year, root.month)
    readonly property var today: ({
            year: Clock.now.getFullYear(),
            month: Clock.now.getMonth(),
            day: Clock.now.getDate()
        })
    readonly property var weeks: Cal.weeks(root.year, root.month)

    implicitHeight: (root.rows + 1) * root.cell + 8

    function _showCurrent(): void {
        root.year = Clock.now.getFullYear();
        root.month = Clock.now.getMonth();
    }

    function _shift(delta: int): void {
        const next = Cal.shift(root.year, root.month, delta);
        root.year = next.year;
        root.month = next.month;
    }

    // Keys (FR-MENU-03, FR-MENU-04): Escape is the controller's.
    function handleKey(name: string): void {
        if (name === "Left")
            root._shift(-1);
        else if (name === "Right")
            root._shift(1);
        else if (name === "Return" || name === "Enter")
            root._showCurrent();
    }

    // What is shown, for the tests.
    function describe(): var {
        return {
            year: root.year,
            month: root.month,
            weekdays: Cal.WEEKDAYS,
            weeks: root.weeks,
            today: root.today,
            todayShown: root.today.year === root.year && root.today.month === root.month
        };
    }

    Column {
        x: Math.round((root.width - 7 * root.cell) / 2)
        y: 4

        Row {
            Repeater {
                model: Cal.WEEKDAYS

                delegate: Text {
                    required property string modelData

                    width: root.cell
                    height: root.cell
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                    text: modelData
                    textFormat: Text.PlainText
                    color: Qt.rgba(Theme.foreground.r, Theme.foreground.g, Theme.foreground.b, 0.8)
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.fontSize
                    font.italic: true
                }
            }
        }

        // Always six rows, so the popout does not change height from month to month.
        Repeater {
            model: root.rows

            delegate: Row {
                id: week

                required property int index
                readonly property var days: week.index < root.weeks.length ? root.weeks[week.index] : [0, 0, 0, 0, 0, 0, 0]

                Repeater {
                    model: week.days

                    delegate: Text {
                        id: dayText

                        required property int modelData
                        readonly property bool isToday: modelData !== 0 && modelData === root.today.day && root.month === root.today.month && root.year === root.today.year

                        width: root.cell
                        height: root.cell
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                        text: modelData === 0 ? "" : String(modelData)
                        textFormat: Text.PlainText
                        color: Qt.rgba(Theme.foreground.r, Theme.foreground.g, Theme.foreground.b, dayText.isToday ? 1 : 0.9)
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontSize
                        font.bold: dayText.isToday
                        font.underline: dayText.isToday
                    }
                }
            }
        }
    }
}
