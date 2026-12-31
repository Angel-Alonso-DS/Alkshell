pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Services.UPower as UP
import "../core"
import "PowerList.js" as List

// Power policy (FR-POL), normalized (NFR-MNT-02: nothing above services touches ppd). Quickshell's
// PowerProfiles gives provisional values (Balanced, no performance) and has no `ready`, so
// a single query at startup tells whether ppd exists and what it reports. Events then come from
// Quickshell (no polling, FR-POL-04); writes go through Exec (FR-MENU-10).
Singleton {
    id: root

    readonly property string _dest: "org.freedesktop.UPower.PowerProfiles"
    readonly property string _path: "/org/freedesktop/UPower/PowerProfiles"

    // ppd answered the initial query. False until then and for good (until the shell restarts)
    // when it did not.
    property bool available: false
    // The initial query finished (whether or not ppd answered): `available` is final.
    property bool settled: false
    // The values below are final: Quickshell's values agree with the query or with the first
    // change after it.
    property bool ready: false

    // Active policy ("" until `ready`) and the policies that can be chosen (empty until `ready`).
    // The active policy is whatever the system reports, even if it is not in the list.
    readonly property string policy: root.ready ? root._policyOf(UP.PowerProfiles.profile) : ""
    readonly property var policies: root.ready ? List.list(UP.PowerProfiles.hasPerformanceProfile) : []

    // What the initial query reported.
    property string _queriedProfile: ""
    property bool _queriedPerformance: false
    // Quickshell emitted profileChanged after the query.
    property bool _changedSinceQuery: false
    property bool _initialApplied: false

    // Starts the initial query. Called once, by shell.qml, after Config.load().
    function init(): void {
        Capabilities.register("power", () => ({
                    available: root.available,
                    ready: root.ready,
                    policies: root.policies
                }), () => root.settled);
        Exec.run(["busctl", "--system", "--json=short", "get-property", root._dest, root._path, root._dest, "ActiveProfile", "Profiles"], root._onQuery);
    }

    // Requests `policy`. Returns { ok } or { ok: false, error }; runs nothing when it is rejected.
    // The change itself shows up later through the service's own event.
    function set(policy: string): var {
        if (!root.available)
            return { ok: false, error: "power-profiles-daemon is not available" };
        if (!root.ready)
            return { ok: false, error: "the power state is not confirmed yet" };
        if (root.policies.indexOf(policy) < 0)
            return { ok: false, error: "policy \"" + policy + "\" is not available (available: " + root.policies.join(", ") + ")" };
        Exec.run(["busctl", "--system", "set-property", root._dest, root._path, root._dest, "ActiveProfile", "s", List.policyToProfile(policy)], null, "adapter:power");
        return { ok: true };
    }

    function _policyOf(profile: int): var {
        switch (profile) {
        case UP.PowerProfile.PowerSaver:
            return "power-saver";
        case UP.PowerProfile.Balanced:
            return "normal";
        case UP.PowerProfile.Performance:
            return "performance";
        }
        return "";
    }

    function _onQuery(result: var): void {
        // `settled` goes last, once `available` has its final value, so that nobody sees the
        // intermediate state (settled but not yet available).
        const parsed = result.started && result.exitCode === 0 ? List.parseQuery(result.stdout) : null;
        if (parsed === null || !parsed.ok) {
            const reason = !result.started ? "busctl could not be started" : result.exitCode !== 0 ? "busctl exited with code " + result.exitCode + (result.stderr.trim() ? ": " + result.stderr.trim() : "") : parsed.error;
            Log.warn("adapter:power", "power-profiles-daemon is not available (" + reason + "); the power policy stays off until the shell restarts: systemctl --user restart alkshell");
            root.settled = true;
            return;
        }
        const policy = List.profileToPolicy(parsed.active);
        if (policy === null) {
            Log.warn("adapter:power", "power-profiles-daemon reports the unknown profile \"" + parsed.active + "\"; the power policy stays off");
            root.settled = true;
            return;
        }
        root._queriedProfile = policy;
        root._queriedPerformance = parsed.profiles.indexOf("performance") >= 0;
        // Quickshell's PowerProfiles is first touched here, once ppd is known to run, so its own
        // connection attempt finds the service.
        root.available = true;
        root.settled = true;
        Log.info("adapter:power", "power-profiles-daemon answered: " + policy + ", performance " + (root._queriedPerformance ? "available" : "absent"));
        root._evaluate();
        if (!root.ready)
            Log.info("adapter:power", "waiting for Quickshell to report the same state as the query");
    }

    // Decides `ready` after the query and after every Quickshell event. Deferred one turn of the
    // event loop so that profileChanged and hasPerformanceProfileChanged, which come from one
    // reply, are both in before the values are read.
    function _evaluate(): void {
        Qt.callLater(root._check);
    }

    function _check(): void {
        if (root.ready || !root.available)
            return;
        const same = root._policyOf(UP.PowerProfiles.profile) === root._queriedProfile && UP.PowerProfiles.hasPerformanceProfile === root._queriedPerformance;
        if (!same && !root._changedSinceQuery)
            return;
        root.ready = true;
        Log.info("adapter:power", "ready: " + root.policy + ", available " + root.policies.join(", "));
        root._applyInitial();
    }

    // FR-POL-06: with `power.initial` null nothing is written; with a value, it is applied once
    // after `ready` (and not written when the system already reports it).
    function _applyInitial(): void {
        if (root._initialApplied)
            return;
        root._initialApplied = true;
        const wanted = Config.effective.power.initial;
        if (wanted === null || wanted === undefined)
            return;
        if (root.policies.indexOf(wanted) < 0) {
            Log.warn("adapter:power", "power.initial \"" + wanted + "\" is not available (available: " + root.policies.join(", ") + "); nothing is written");
            return;
        }
        if (root.policy === wanted) {
            Log.info("adapter:power", "power.initial \"" + wanted + "\" is already active; nothing is written");
            return;
        }
        Log.info("adapter:power", "applying power.initial \"" + wanted + "\"");
        root.set(wanted);
    }

    Connections {
        target: root.available ? UP.PowerProfiles : null

        function onProfileChanged(): void {
            root._changedSinceQuery = true;
            root._evaluate();
        }

        function onHasPerformanceProfileChanged(): void {
            root._evaluate();
        }
    }
}
