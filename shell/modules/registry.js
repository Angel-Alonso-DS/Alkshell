.pragma library

// Fixed registry of bar modules: id -> QML file under shell/modules/ (FR-CORE-05).
// Nothing is discovered by scanning folders.
const MODULES = {
    workspaces: "WorkspacesModule.qml",
    time: "TimeModule.qml",
    date: "DateModule.qml",
    battery: "BatteryModule.qml"
};
