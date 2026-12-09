//@ pragma ShellId alkshell-icon-probe
import QtQuick
import Quickshell

// TEST ONLY (tests/n2/icon-theme-local.sh): prints what Qt resolves for a standard icon.
ShellRoot {
    Component.onCompleted: {
        console.log("ICON_THEME=" + Quickshell.env("QS_ICON_THEME"));
        console.log("ICON_PATH=" + Quickshell.iconPath("text-x-generic", true));
        Qt.callLater(() => Qt.quit());
    }
}
