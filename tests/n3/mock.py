"""Drives the dbusmock services of the media tests (media.sh).

mock.py player add|set <title> <artist> <Playing|Paused|Stopped>   (MOCK_PLAYER=<name>: another service)
mock.py nm ethernet|wifi <strength>|wifi-off|none
mock.py bt add|remove|power <true|false>|connect
"""

import os
import sys

import dbus

MOCK = "org.freedesktop.DBus.Mock"
PLAYER = "org.mpris.MediaPlayer2.Player"


def player(args):
    bus = dbus.SessionBus()
    # MOCK_PLAYER names another service (for instance playerctld, the proxy).
    obj = bus.get_object("org.mpris.MediaPlayer2." + os.environ.get("MOCK_PLAYER", "test"), "/org/mpris/MediaPlayer2")
    mock = dbus.Interface(obj, MOCK)
    action, title, artist, status = args
    metadata = dbus.Dictionary(
        {
            "mpris:trackid": dbus.ObjectPath("/track/1"),
            "xesam:title": title,
            "xesam:artist": dbus.Array([artist] if artist else [], signature="s"),
        },
        signature="sv",
    )
    if action == "add":
        mock.AddProperties(
            "org.mpris.MediaPlayer2",
            {"Identity": "Test", "CanQuit": False, "CanRaise": False, "HasTrackList": False},
        )
        mock.AddProperties(
            PLAYER,
            {"PlaybackStatus": status, "Metadata": metadata, "CanControl": True, "CanPlay": True,
             "CanPause": True, "Position": dbus.Int64(0), "Rate": 1.0},
        )
        # Quickshell's togglePlaying() calls Play or Pause (not PlayPause).
        for method, result in (("Play", "Playing"), ("Pause", "Paused")):
            mock.AddMethod(PLAYER, method, "", "",
                           f"self.UpdateProperties('{PLAYER}', {{'PlaybackStatus': '{result}'}})")
    else:
        mock.UpdateProperties(PLAYER, {"PlaybackStatus": status, "Metadata": metadata})


def bt(args):
    bus = dbus.SystemBus()
    root = dbus.Interface(bus.get_object("org.bluez", "/"), "org.bluez.Mock")
    if args[0] == "add":
        root.AddAdapter("hci0", "test")
    elif args[0] == "remove":
        root.RemoveAdapter("hci0")
    elif args[0] == "power":
        adapter = dbus.Interface(bus.get_object("org.bluez", "/org/bluez/hci0"), MOCK)
        adapter.UpdateProperties("org.bluez.Adapter1", {"Powered": args[1] == "true"})
    else:
        root.AddDevice("hci0", "11:22:33:44:55:66", "Headset")
        root.PairDevice("hci0", "11:22:33:44:55:66")
        root.ConnectDevice("hci0", "11:22:33:44:55:66")


if __name__ == "__main__":
    {"player": player, "bt": bt}[sys.argv[1]](sys.argv[2:])
