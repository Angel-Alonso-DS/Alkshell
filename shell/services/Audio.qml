pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Services.Pipewire
import "../core"

// The default audio sink (FR-BAR-10). Volume and mute come from Pipewire's events; changes go
// through wpctl, as the reference bar does.
Singleton {
    id: root

    readonly property var sink: Pipewire.defaultAudioSink
    readonly property bool available: root.sink !== null && root.sink.ready && root.sink.audio !== null
    readonly property int percent: root.available ? Math.round(root.sink.audio.volume * 100) : 0
    readonly property bool muted: root.available && root.sink.audio.muted
    // What the sink calls itself: description, else nickname, else node name ("" while unavailable).
    readonly property string sinkName: root.available ? (root.sink.description || root.sink.nickname || root.sink.name) : ""
    // For the latency measurement of tests/n3/local/media.sh.
    onMutedChanged: Log.debug("adapter:audio", "muted " + root.muted)

    property bool _timedOut: false
    property bool _started: false

    // Called once, by shell.qml.
    function init(): void {
        Capabilities.register("audio", () => ({
                    available: Pipewire.ready,
                    sink: root.available ? root.sink.name : ""
                }), () => Pipewire.ready || root._timedOut);
        root._started = true;
    }

    // direction > 0 raises the volume 5 % (never past 100 %), < 0 lowers it.
    function step(direction: int): void {
        if (!root.available || direction === 0)
            return;
        const change = direction > 0 ? ["-l", "1", "@DEFAULT_AUDIO_SINK@", "5%+"] : ["@DEFAULT_AUDIO_SINK@", "5%-"];
        Exec.run(["wpctl", "set-volume"].concat(change), null, "adapter:audio");
    }

    Timer {
        interval: 3000
        running: root._started && !Pipewire.ready
        onTriggered: root._timedOut = true
    }

    // Pipewire only fills in a node's properties while something tracks it.
    PwObjectTracker {
        objects: root.sink ? [root.sink] : []
    }
}
