.pragma library

// Fixed registry of popouts (FR-MENU-12). Nothing is discovered by scanning folders.
//   file    QML file, relative to shell/popouts/
//   module  the bar module that opens it: its button, and the capability the popout needs. The popout
//           itself does not need that module to be in any bar.
//   width   default width in px, or a function of the effective configuration; `popouts.<id>.width`
//           overrides it
//   minimum true when the content has that width: a smaller `popouts.<id>.width` is ignored
//   revealsBar  true when it opens over a hidden bar, which is shown meanwhile without reserving space,
//           above fullscreen windows (FR-BAR-06)
const POPOUTS = {
    power: { file: "PowerPopout.qml", module: "power", width: 260 },
    date: { file: "CalendarPopout.qml", module: "date", width: 280 },
    // The grid plus the popout's padding (FR-LAUN-09).
    launcher: { file: "../launcher/LauncherPopout.qml", module: "menu", width: config => config.launcher.grid.columns * config.launcher.grid.cellWidth + 24, minimum: true, revealsBar: true }
};

function revealsBar(id) {
    return POPOUTS[id] !== undefined && POPOUTS[id].revealsBar === true;
}

// The popout a module opens, or "".
function popoutOf(moduleId) {
    return Object.keys(POPOUTS).find(id => POPOUTS[id].module === moduleId) || "";
}
