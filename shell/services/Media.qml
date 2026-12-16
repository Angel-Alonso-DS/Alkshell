pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Services.Mpris
import "../core"

// The media player shown in the bar (MPRIS): the first playing one, else the first paused one.
Singleton {
    id: root

    readonly property var player: {
        const players = Mpris.players.values;
        return players.find(p => p.playbackState === MprisPlaybackState.Playing) || players.find(p => p.playbackState === MprisPlaybackState.Paused) || null;
    }
    readonly property bool available: root.player !== null
    readonly property bool paused: root.available && root.player.playbackState === MprisPlaybackState.Paused
    readonly property string title: root.available ? root.player.trackTitle : ""
    readonly property string artist: root.available ? root.player.trackArtist : ""

    // Pauses or resumes the player shown (MPRIS Play or Pause).
    function togglePlaying(): void {
        if (root.player && root.player.canTogglePlaying) {
            Log.info("adapter:mpris", root.paused ? "play" : "pause");
            root.player.togglePlaying();
        }
    }
}
