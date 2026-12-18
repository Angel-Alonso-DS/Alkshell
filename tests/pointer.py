"""TEST ONLY: a virtual pointer that stays alive (sway headless has none of its own, and wlrctl's
goes away with each call). Speaks the Wayland wire protocol with the standard library alone.

pointer.py <wayland socket> <width> <height>
Reads lines from stdin, prints "ok" after each:
  "x y"       moves there (layout coordinates)
  "scroll v"  one continuous event of v pixels (a touchpad's finger scroll: no notch); v > 0 down
  "wheel n"   n notches of the wheel at the pointer: n > 0 down, n < 0 up (as a mouse reports it)
"""

import socket
import struct
import sys
import time

DISPLAY, REGISTRY = 1, 2


def string(text):
    data = text.encode() + b"\0"
    return struct.pack("=I", len(data)) + data + b"\0" * (-len(data) % 4)


class Wayland:
    def __init__(self, path):
        self.sock = socket.socket(socket.AF_UNIX)
        self.sock.connect(path)
        self.buffer = b""
        self.next = REGISTRY  # ids must be contiguous

    def new_id(self):
        self.next += 1
        return self.next

    def send(self, obj, opcode, args=b""):
        self.sock.sendall(struct.pack("=II", obj, (8 + len(args)) << 16 | opcode) + args)

    def events(self):
        """Waits for a round trip and returns the events received meanwhile."""
        done = self.new_id()
        self.send(DISPLAY, 0, struct.pack("=I", done))
        out = []
        while True:
            while len(self.buffer) >= 8:
                obj, word = struct.unpack_from("=II", self.buffer)
                size, opcode = word >> 16, word & 0xFFFF
                if len(self.buffer) < size:
                    break
                body, self.buffer = self.buffer[8:size], self.buffer[size:]
                if obj == DISPLAY and opcode == 0:
                    raise SystemExit("wayland error: " + repr(body))
                if obj == done:
                    return out
                out.append((obj, opcode, body))
            data = self.sock.recv(4096)
            if not data:
                raise SystemExit("the compositor closed the connection")
            self.buffer += data


def main(path, width, height):
    wl = Wayland(path)
    wl.send(DISPLAY, 1, struct.pack("=I", REGISTRY))
    found = {}
    for obj, opcode, body in wl.events():
        if obj == REGISTRY and opcode == 0:
            name, length = struct.unpack_from("=II", body)
            found[body[8 : 8 + length - 1].decode()] = name
    bound = {}
    for interface in ("wl_seat", "zwlr_virtual_pointer_manager_v1"):
        bound[interface] = wl.new_id()
        wl.send(REGISTRY, 0, struct.pack("=I", found[interface]) + string(interface) + struct.pack("=II", 1, bound[interface]))
    pointer = wl.new_id()
    wl.send(bound["zwlr_virtual_pointer_manager_v1"], 0, struct.pack("=II", bound["wl_seat"], pointer))
    wl.events()
    print("ready", flush=True)
    for line in sys.stdin:
        words = line.split()
        now = int(time.monotonic() * 1000) & 0xFFFFFFFF
        if words[0] == "scroll":
            wl.send(pointer, 5, struct.pack("=I", 1))  # axis_source: finger
            wl.send(pointer, 3, struct.pack("=IIi", now, 0, int(float(words[1]) * 256)))  # axis, vertical
        elif words[0] == "wheel":
            notches = int(words[1])
            value = notches * 15 * 256  # wl_fixed: 15 px per notch
            wl.send(pointer, 5, struct.pack("=I", 0))  # axis_source: wheel
            wl.send(pointer, 3, struct.pack("=IIi", now, 0, value))  # axis, vertical
            wl.send(pointer, 7, struct.pack("=IIii", now, 0, value, notches))  # axis_discrete
        else:
            x, y = (int(v) for v in words)
            wl.send(pointer, 1, struct.pack("=IIIII", now, x, y, width, height))  # motion_absolute
        wl.send(pointer, 4)  # frame
        wl.events()
        print("ok", flush=True)


if __name__ == "__main__":
    main(sys.argv[1], int(sys.argv[2]), int(sys.argv[3]))
