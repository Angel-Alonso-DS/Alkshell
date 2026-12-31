.pragma library

// Supported Quickshell: 0.3.x (FR-DIST-06).
const RANGE = "0.3.x";

// `hasVersion(major, minor)`: whether the running Quickshell is at least that version
// (Quickshell.hasVersion, which releases before 0.3 may not have).
function outside(hasVersion) {
    return typeof hasVersion !== "function" || !hasVersion(0, 3) || hasVersion(0, 4);
}
