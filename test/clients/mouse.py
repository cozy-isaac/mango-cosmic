#!/usr/bin/env python3
"""A virtual mouse for the headless tests (wlr-virtual-pointer, raw protocol).

Reads commands from stdin and answers "ok" after each one:
  move X Y      glide to X,Y (in a W x H space, see the arguments)
  down | up     left button
usage: mouse.py SOCKET W H [smooth]   (smooth: at a hand's pace, for recordings)
"""
import socket, struct, sys, time

W, H = int(sys.argv[2]), int(sys.argv[3])
SMOOTH = len(sys.argv) > 4
s = socket.socket(socket.AF_UNIX)
s.connect(sys.argv[1])


def msg(obj, op, body=b""):
    s.sendall(struct.pack("<IHH", obj, op, 8 + len(body)) + body)


def string(t):
    b = t.encode() + b"\0"
    return struct.pack("<I", len(b)) + b + b"\0" * (-len(b) % 4)


def read(done):
    buf = b""
    while True:
        buf += s.recv(65536)
        while len(buf) >= 8:
            obj, op, size = struct.unpack("<IHH", buf[:8])
            if len(buf) < size:
                break
            if done(obj, op, buf[8:size]):
                return
            buf = buf[size:]


names = {}


def on(obj, op, b):
    if obj == 1 and op == 0:
        sys.exit("protocol error: %r" % b)
    if obj == 2 and op == 0:
        n, l = struct.unpack("<II", b[:8])
        names[b[8 : 7 + l].decode()] = n
    return obj == 3


msg(1, 1, struct.pack("<I", 2))  # get_registry
msg(1, 0, struct.pack("<I", 3))  # sync
read(on)
name = "zwlr_virtual_pointer_manager_v1"
msg(2, 0, struct.pack("<I", names[name]) + string(name) + struct.pack("<II", 1, 4))
msg(4, 0, struct.pack("<II", 0, 5))  # create_virtual_pointer
now = lambda: int(time.monotonic() * 1000) & 0xFFFFFFFF
pos = [W // 2, H // 2]


def move(x, y):
    msg(5, 1, struct.pack("<IIIII", now(), x, y, W, H))
    msg(5, 4)


for line in sys.stdin:
    a = line.split()
    if a[0] == "move":
        x, y = int(a[1]), int(a[2])
        if SMOOTH:
            far = ((x - pos[0]) ** 2 + (y - pos[1]) ** 2) ** 0.5
            n = max(20, int(far / 18))
            for i in range(1, n + 1):
                t = i / n
                t = t * t * (3 - 2 * t)
                move(round(pos[0] + (x - pos[0]) * t), round(pos[1] + (y - pos[1]) * t))
                time.sleep(0.016)
        for i in range(1, 0 if SMOOTH else 13):
            move(pos[0] + (x - pos[0]) * i // 12, pos[1] + (y - pos[1]) * i // 12)
            time.sleep(0.012)
        pos = [x, y]
    else:
        msg(5, 2, struct.pack("<III", now(), 0x110, a[0] == "down"))
        msg(5, 4)
    print("ok", flush=True)
