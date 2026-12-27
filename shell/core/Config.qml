pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import "ConfigSchema.js" as Schema

// Effective configuration: defaults < config.json < state.json (FR-CONF-01).
// Config only reads files; ShellState owns state.json writes. Hot reload is not implemented
// (FR-CONF-05 is V1-desirable).
Singleton {
    id: root

    // $XDG_CONFIG_HOME/alkshell/config.json, or ~/.config when the variable is unset or empty.
    readonly property string configPath: {
        const xdg = Quickshell.env("XDG_CONFIG_HOME");
        return (xdg ? xdg : Quickshell.env("HOME") + "/.config") + "/alkshell/config.json";
    }
    // `//@ pragma StateDir $BASE/alkshell` makes this $XDG_STATE_HOME/alkshell (FR-CONF-03).
    readonly property string statePath: Quickshell.stateDir + "/state.json"

    property bool loaded: false
    // Defaults merged with both files; always complete (FR-CONF-08).
    property var effective: Schema.defaults()
    // Validated state.json content found at startup, used by ShellState.
    property var stateLayer: ({})
    // True when state.json existed but was not usable JSON; ShellState rewrites it (FR-CONF-13).
    property bool stateCorrupt: false
    // Errors and warnings found while loading: { level, code, layer, file, path, rejected, applied, appliedFrom, message }.
    property var issues: []

    readonly property string profile: root.effective.profile

    // Defaults + config.json, the base ShellState changes are merged onto.
    property var _base: Schema.defaults()
    property int _readError: -1

    FileView {
        id: configFile

        path: root.configPath
        blockLoading: true
        printErrors: false
        onLoadFailed: error => root._readError = error
    }

    FileView {
        id: stateFile

        path: root.statePath
        blockLoading: true
        printErrors: false
        onLoadFailed: error => root._readError = error
    }

    // Reads one JSON document. Returns { present, doc, issue }: `present` is false for a
    // missing file (not an error, FR-CORE-01); `doc` is undefined when the file is unusable.
    function readDocument(view: var, layer: string): var {
        const file = layer === "config" ? "config.json" : "state.json";
        root._readError = -1;
        const text = view.text();
        if (root._readError === FileViewError.FileNotFound)
            return { present: false };
        if (root._readError !== -1) {
            return {
                present: true,
                issue: {
                    level: "error", code: "unreadable", layer: layer, file: file, path: "",
                    rejected: null, applied: null, appliedFrom: "",
                    message: file + ": cannot be read (error " + root._readError + ")"
                }
            };
        }
        let doc;
        let reason = "";
        try {
            doc = JSON.parse(text);
        } catch (e) {
            doc = undefined;
            reason = String(e.message);
        }
        if (doc === undefined || doc === null || typeof doc !== "object" || Array.isArray(doc)) {
            return {
                present: true,
                issue: {
                    level: "error", code: "corrupt", layer: layer, file: file, path: "",
                    rejected: null, applied: null, appliedFrom: "",
                    message: file + ": " + (reason ? "invalid JSON (" + reason + ")" : "not a JSON object")
                        + "; ignored, the file is left untouched"
                }
            };
        }
        return { present: true, doc: doc };
    }

    // The single load-and-validate entry point (R13).
    function load(): void {
        if (root.loaded)
            return;
        const config = root.readDocument(configFile, "config");
        const state = root.readDocument(stateFile, "state");
        const fileIssues = [config.issue, state.issue].filter(i => i !== undefined);

        const result = Schema.build(config.doc, state.doc, fileIssues);
        root._base = Schema.merge(Schema.defaults(), result.configLayer);
        root.stateLayer = result.stateLayer;
        root.stateCorrupt = state.issue !== undefined && state.issue.code === "corrupt";
        root.effective = result.effective;
        root.issues = result.issues;
        root.loaded = true;

        for (const issue of result.issues)
            Log.write(issue.level, "config", issue.message);
        Log.info("config", "loaded: config.json " + (config.present ? "present" : "absent")
            + ", state.json " + (state.present ? "present" : "absent")
            + ", profile " + root.effective.profile);
    }

    // Called by ShellState when a runtime change is accepted.
    function applyState(state: var): void {
        root.effective = Schema.merge(root._base, state);
    }
}
