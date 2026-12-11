.pragma library

// Power policies (FR-POL-01) and the power-profiles-daemon (ppd) profile names they map to.
// Pure functions: no I/O, no QML types.

const POLICY_TO_PROFILE = {
    "power-saver": "power-saver",
    "normal": "balanced",
    "performance": "performance"
};

// Policy for a ppd profile name, or null for a name this shell does not know.
function profileToPolicy(profile) {
    for (const policy of Object.keys(POLICY_TO_PROFILE)) {
        if (POLICY_TO_PROFILE[policy] === profile)
            return policy;
    }
    return null;
}

// ppd profile name for a policy, or null when the policy does not exist.
function policyToProfile(policy) {
    return Object.prototype.hasOwnProperty.call(POLICY_TO_PROFILE, policy) ? POLICY_TO_PROFILE[policy] : null;
}

// FR-POL-02: power-saver and normal always exist in ppd; performance only on some systems.
function list(hasPerformance) {
    return hasPerformance ? ["power-saver", "normal", "performance"] : ["power-saver", "normal"];
}

// Parses the stdout of
//   busctl --system --json=short get-property <dest> <path> <iface> ActiveProfile Profiles
// (one JSON document per property): { ok, active, profiles } with ppd profile names, or
// { ok: false, error }.
function parseQuery(stdout) {
    const lines = String(stdout).split("\n").filter(l => l.trim() !== "");
    if (lines.length !== 2)
        return { ok: false, error: "expected 2 properties, got " + lines.length };
    let active;
    let profiles;
    try {
        const a = JSON.parse(lines[0]);
        const p = JSON.parse(lines[1]);
        if (a.type !== "s" || typeof a.data !== "string")
            return { ok: false, error: "ActiveProfile is not a string" };
        if (p.type !== "aa{sv}" || !Array.isArray(p.data))
            return { ok: false, error: "Profiles is not an aa{sv}" };
        active = a.data;
        profiles = p.data.map(entry => entry.Profile.data);
    } catch (e) {
        return { ok: false, error: "unexpected busctl output: " + e.message };
    }
    return { ok: true, active: active, profiles: profiles };
}
