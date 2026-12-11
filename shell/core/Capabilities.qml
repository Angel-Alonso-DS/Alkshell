pragma Singleton

import QtQuick
import Quickshell

// Capabilities published by `shell capabilities` (FR-CAP-01). core cannot depend on the
// services (ui -> services -> core), so each adapter registers a provider here at startup.
// Reading a capability never changes anything.
Singleton {
    id: root

    property var _providers: ({})

    // `provider()` returns a plain object describing the capability right now.
    function register(id: string, provider: var): void {
        root._providers[id] = provider;
    }

    function collect(): var {
        const out = {};
        for (const id of Object.keys(root._providers))
            out[id] = root._providers[id]();
        return out;
    }
}
