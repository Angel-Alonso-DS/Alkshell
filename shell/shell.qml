//@ pragma ShellId alkshell
//@ pragma AppId alkshell
import QtQuick
import Quickshell

// N0 skeleton: proves that the package, the Home Manager module and the
// unit start the shell. The renderer is logged from the first window (N2).
ShellRoot {
    Component.onCompleted: console.info("alkshell: started (N0 skeleton)")
}
