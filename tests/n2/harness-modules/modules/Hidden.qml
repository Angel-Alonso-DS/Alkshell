import QtQuick

// TEST ONLY: fake module that is not available (its block drops out of the group).
Item {
    readonly property string defaultTone: "b"
    readonly property bool available: false

    implicitWidth: 20
}
