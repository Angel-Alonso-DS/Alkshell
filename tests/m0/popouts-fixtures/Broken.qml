import QtQuick

// TEST ONLY: a popout whose file does not compile (FR-MENU-09: a failure to create it must not
// take the shell down).
Item {
    readonly property string title: "Broken"
    this is not valid qml
}
