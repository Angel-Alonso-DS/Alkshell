.pragma library

// Fixed registry of bar modules: id -> QML file under shell/modules/ (FR-CORE-05).
// Nothing is discovered by scanning folders.
const MODULES = {
    workspaces: "WorkspacesModule.qml",
    time: "TimeModule.qml",
    date: "DateModule.qml",
    battery: "BatteryModule.qml",
    power: "PowerModule.qml",
    cputemp: "CpuTempModule.qml",
    memory: "MemoryModule.qml",
    cpu: "CpuModule.qml",
    backlight: "BacklightModule.qml",
    window: "WindowModule.qml",
    menu: "MenuModule.qml",
    powermenu: "PowerMenuModule.qml",
    monitor: "MonitorModule.qml",
    usb: "UsbModule.qml",
    audio: "AudioModule.qml",
    mpris: "MprisModule.qml",
    notifications: "NotificationsModule.qml",
    network: "NetworkModule.qml",
    bluetooth: "BluetoothModule.qml"
};

// Capability a module needs (id in core/Capabilities). A module whose capability is missing is
// not loaded and leaves a warning (FR-MENU-11, FR-POL-03); the rest of the bar loads.
const REQUIRES = {
    power: "power",
    backlight: "backlight",
    audio: "audio",
    notifications: "notifications",
    network: "network",
    bluetooth: "bluetooth"
};

// The `exec` action of a module when config.json sets none (the ones the specification fixes).
const DEFAULT_ACTIONS = {
    audio: ["wpctl", "set-mute", "@DEFAULT_AUDIO_SINK@", "toggle"],
    notifications: ["swaync-client", "-t", "-sw"]
};
