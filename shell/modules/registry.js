.pragma library

// Fixed registry of bar modules: id -> QML file under shell/modules/ (FR-CORE-05).
// Nothing is discovered by scanning folders.
const MODULES = {
    workspaces: "Workspaces.qml",
    time: "Time.qml",
    date: "Date.qml",
    battery: "Battery.qml"
};
