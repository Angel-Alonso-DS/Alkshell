pragma Singleton

import QtQuick
import Quickshell

// Capabilities published by `shell capabilities` (FR-CAP-01). core cannot depend on the
// services (ui -> services -> core), so each adapter registers a provider here at startup.
// Reading a capability never changes anything.
Singleton {
    id: root

    property var _providers: ({})
    property var _settled: ({})

    // `provider()` returns a plain object describing the capability right now; its `available`
    // says whether it can be used. The optional `settled()` returns false while the adapter has
    // not finished finding out (so a missing capability is not reported too early).
    function register(id: string, provider: var, settled: var): void {
        root._providers[id] = provider;
        if (settled)
            root._settled[id] = settled;
    }

    // "available", "unavailable", "pending" (the adapter is still finding out) or "unknown" (no
    // provider). Read it from a binding: it re-evaluates with the adapter's own properties.
    function state(id: string): string {
        const provider = root._providers[id];
        if (!provider)
            return "unknown";
        const settled = root._settled[id];
        if (settled && !settled())
            return "pending";
        return provider().available ? "available" : "unavailable";
    }

    function collect(): var {
        const out = {};
        for (const id of Object.keys(root._providers))
            out[id] = root._providers[id]();
        return out;
    }
}
