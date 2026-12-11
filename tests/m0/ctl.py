"""Drives the dbusmock power-profiles-daemon on DBUS_SYSTEM_BUS_ADDRESS (the private test bus).

Commands: wait-name <seconds> | get | set-active <profile> | drop <profile> | add <profile>.
"""
import json, os, sys, time
import dbus

NAME = "org.freedesktop.UPower.PowerProfiles"
PATH = "/org/freedesktop/UPower/PowerProfiles"
IFACE = NAME
addr = os.environ["DBUS_SYSTEM_BUS_ADDRESS"]
bus = dbus.bus.BusConnection(addr)

def mock():
    return dbus.Interface(bus.get_object(NAME, PATH), "org.freedesktop.DBus.Mock")

def props():
    return dbus.Interface(bus.get_object(NAME, PATH), "org.freedesktop.DBus.Properties")

cmd = sys.argv[1]
if cmd == "wait-name":
    end = time.time() + float(sys.argv[2])
    while time.time() < end:
        if bus.name_has_owner(NAME):
            print("name owned"); sys.exit(0)
        time.sleep(0.05)
    print("name not owned"); sys.exit(1)
elif cmd == "get":
    p = props().GetAll(IFACE)
    print(json.dumps({"ActiveProfile": str(p["ActiveProfile"]),
                      "Profiles": [str(x["Profile"]) for x in p["Profiles"]]}))
elif cmd == "set-active":
    mock().UpdateProperties(IFACE, {"ActiveProfile": sys.argv[2]})
elif cmd == "drop":
    cur = [str(x["Profile"]) for x in props().Get(IFACE, "Profiles")]
    keep = [dbus.Dictionary({"Profile": n, "Driver": "dbusmock"}, signature="sv") for n in cur if n != sys.argv[2]]
    mock().UpdateProperties(IFACE, {"Profiles": dbus.Array(keep, signature="a{sv}")})
elif cmd == "add":
    cur = [str(x["Profile"]) for x in props().Get(IFACE, "Profiles")]
    if sys.argv[2] not in cur:
        cur.append(sys.argv[2])
    keep = [dbus.Dictionary({"Profile": n, "Driver": "dbusmock"}, signature="sv") for n in cur]
    mock().UpdateProperties(IFACE, {"Profiles": dbus.Array(keep, signature="a{sv}")})
