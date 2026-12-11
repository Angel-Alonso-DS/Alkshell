.pragma library

// Fixed registry of popouts: id -> QML file under shell/popouts/ and default width in px
// (FR-MENU-12; `popouts.<id>.width` overrides it). A popout shares its id with the bar module
// that opens it. Nothing is discovered by scanning folders.
const POPOUTS = {
    power: { file: "PowerPopout.qml", width: 260 },
    date: { file: "CalendarPopout.qml", width: 280 }
};
