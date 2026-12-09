.pragma library

// TEST ONLY: replaces shell/modules/registry.js in the throwaway copy of shell/. Fake modules
// with known tones. `fd` is the same file as `fa`: its tone comes from the configuration.
const MODULES = {
    fa: "ToneA.qml",
    fb: "ToneB.qml",
    fc: "ToneC.qml",
    fd: "ToneA.qml",
    hidden: "Hidden.qml"
};
