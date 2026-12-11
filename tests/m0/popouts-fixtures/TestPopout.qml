import QtQuick

// TEST ONLY: a second popout (FR-MENU-17 needs two ids). Copied into a throwaway copy of shell/.
Item {
    readonly property string title: "Test"

    implicitHeight: 40

    function handleKey(name: string): void {}
    function describe(): var {
        return [];
    }
}
