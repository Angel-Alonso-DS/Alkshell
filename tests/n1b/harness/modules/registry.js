.pragma library

// TEST ONLY: replaces shell/modules/registry.js in the throwaway copy of shell/.
// `off` is registered but never listed in a monitor, so it must never be created.
const MODULES = {
    good: "Good.qml",
    good2: "Good2.qml",
    off: "Off.qml",
    syntax: "Syntax.qml",
    badimport: "BadImport.qml"
};
