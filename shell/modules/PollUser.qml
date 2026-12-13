import QtQuick

// Holds a polled adapter (`acquire`/`release`) while `active`, so it only polls for a shown bar.
QtObject {
    id: root

    required property var service
    property bool active: true
    property bool _held: false

    function _sync(): void {
        if (root.active === root._held)
            return;
        root._held = root.active;
        if (root.active)
            root.service.acquire();
        else
            root.service.release();
    }

    onActiveChanged: root._sync()
    Component.onCompleted: root._sync()
    Component.onDestruction: {
        if (root._held)
            root.service.release();
    }
}
