# Gregory Casamento <greg.casamento@gmail.com>
# SPDX-License-Identifier: GPL-3.0-only

import assets
import socket
import struct
import uuid
import threading

pack = struct.pack
agent = uuid.uuid4()
session = uuid.uuid4()
identity = agent.bytes + session.bytes
code = pack("<I", 1234567)


def low(number):
    return pack(">HH", 65535, number)


def terrain(x, y):
    # A constant 16 metre land patch, with a slight slope along X.
    patch = (x << 5) | y
    height = 23 - .48 * ((x - 8)**2 + (y - 8)**2)
    body = pack("<HBBBfHB", 264, 16, 76, 0x88, height - 8, 16, patch & 255)
    bits = f"{patch >> 8:02b}" + "0110" + "1000000000" + "10" + "01100001"
    body += int(bits.ljust(32, "0"), 2).to_bytes(4, "big")
    return pack("<BH", 76, len(body)) + body


def primitive(number, x, y, z, w, d, h, material, path=16, profile=1, kind=9):
    parent = {11: 10, 12: 5}.get(number)
    data = pack("<16sIB5xBB9fI16x", uuid.uuid4().bytes, number,
                kind, material, 0,
                w, d, h, x, y, z, 0, 0, 0, 32 if parent else 0)
    if parent:
        coords = (0, 0, 4) if parent == 10 else (0, -.18, .06)
        dims = (6, 7, 1) if parent == 10 else (.1, .1, .1)
        data = data[:28] + pack("<6f", *dims, *coords) + data[52:]
        data += pack("<I", parent)
    if number in (10, 13):
        uid = assets.mesh if number == 10 else assets.texture
        data += pack("<BHI16sB", 1, 0x30, 17, uid.bytes,
                     5 if number == 10 else 3)
    else:
        data += bytes(1)
    data += pack("<B15xB6x", path, profile)
    if number == 3:
        data += pack("<I16sB", 17, assets.texture.bytes, 0)
    return pack("<IH", 0, len(data)) + data


def avatar(number, x, y):
    uid = agent if number == 5 else uuid.uuid4()
    header = pack("<IB16s4xBBB3fB", number, 0, uid.bytes,
                  47, 4, 0, .7, .6, 2, 76)
    motion = pack("<16x3f32xf12x", x, y, 23.55, .97)
    return header + motion + bytes(31 + 8 + 4 + 3 + 66)


def position(x):
    delta = pack("<IBB16x3f12x4H6x", 5, 0, 1, x, 121, 23.55,
                 32768, 32768, 32768, 65535)
    return b"\x0f" + bytes(10) + b"\1" + bytes([len(delta)]) + delta + bytes(2)


class Simulator(threading.Thread):
    def __init__(self, second=False):
        self.second = second
        self.messages = set()
        super().__init__(daemon=True)
        self.sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        self.sock.bind(("127.0.0.1", 0))
        self.sock.settimeout(12)
        self.port = self.sock.getsockname()[1]
        self.updates = self.replies = self.pongs = self.acks = 0
        self.sequence = 0
        self.x = 132
        self.controls = []
        self.turned = False
        self.logout = self.ping = False
        self.start()

    def send(self, body, flags=0):
        self.sequence += 1
        packet = pack(">BIB", flags, self.sequence, 0) + body
        self.sock.sendto(packet, self.peer)
        return packet

    def region(self):
        handshake = low(148) + bytes(5) + b"\x07Harbor\0" + bytes(17)
        if self.second:
            handshake = handshake.replace(b"Harbor", self.second)
        handshake += pack("<f", 20) + bytes(236)
        packet = self.send(handshake.replace(b"\0", b"\0\1"), 0xc0)
        self.sock.sendto(packet, self.peer)
        self.send(low(250) + identity + pack("<3f", 128, 128, 24) + bytes(26),
                  0x40)
        self.send(b"\1\x2a" + bytes(4))
        for x in range(4, 12):
            for y in range(4, 12):
                self.send(b"\x0b" + terrain(x, y))
        objects = [primitive(1, 128, 128, 27, 10, 8, 10, 3),
                   primitive(2, 128, 128, 32, 12, 10, 1, 1),
                   primitive(3, 142, 135, 28, 8, 8, 15, 0),
                   primitive(4, 113, 121, 25, 7, 12, 8, 2)]
        self.send(b"\x0d" + bytes(10) + b"\x04" + b"".join(objects))
        self.send(b"\x10\x01" + pack("<I", 4))
        self.send(b"\x0c" + bytes(10) + b"\x02" + avatar(5, 130, 116)
                  + avatar(6, 135, 119))
        self.send(position(self.x))
        ornaments = [primitive(40, 149, 131, 24, 2, 2, 6, 1, 16, 0),
                     primitive(41, 149, 131, 27, 3, 3, 3, 2, 32, 5)]
        self.send(b"\x0d" + bytes(10) + b"\2" + b"".join(ornaments))
        trees = [primitive(50 + i, x, y, 22 + h*.5, 3, 3, h, 7, kind=255)
                 for i, (x, y, h) in enumerate([(140, 117, 5), (147, 122, 7),
                                                (152, 116, 6), (146, 115, 8),
                                                (141, 127, 4)])]
        self.send(b"\x0d" + bytes(10) + b"\5" + b"".join(trees))
        for i in range(8):
            group = [primitive(10 + i * 3, 106 + 6*i, 146, 24, 5, 6, 7, 3),
                     primitive(11 + i * 3, 106 + 6*i, 146, 28, 6, 7, 1, i),
                     primitive(12 + i * 3, 106 + 6*i, 143, 25, 3, .3, 2, 2)]
            self.send(b"\x0d" + bytes(10) + b"\3" + b"".join(group))
        # Truncated zero run must not break the circuit.
        self.send(b"\0", 0x80)
        self.send(b"\x14" + agent.bytes + b"\1" + assets.animation.bytes
                  + pack("<I", 1) + bytes(2))
        self.send(low(382) + identity + bytes(4) + b"\1" + assets.item.bytes
                  + assets.texture.bytes + b"\4")
        self.send(low(139) + b"\4Ada\0" + bytes(47) + b"\6\0Hello\0")
        self.send(low(158) + agent.bytes + pack("<BH16sBB", 0, 17,
                  assets.texture.bytes, 0, 0))
        self.send(low(236) + b"\1" + assets.friend.bytes + b"\4Ada\0\4Ray\0")
        self.send(low(409) + agent.bytes + bytes(4) + b"\1" +
                  pack("<HH", 1, 1) + b"\7Island\0" + bytes(23))

    def run(self):
        # Simulate the loss of the first UseCircuitCode packet.
        self.sock.settimeout(30)
        first, self.peer = self.sock.recvfrom(2048)
        assert first[6:] == low(3) + code + session.bytes + agent.bytes
        if not self.second:
            retry, _ = self.sock.recvfrom(2048)
            assert retry[1:] == first[1:] and retry[0] == 0x60
        self.send(low(65531) + b"\1" + pack("<I", 1))
        while True:
            try:
                packet, _ = self.sock.recvfrom(2048)
            except ConnectionError:
                return
            body = packet[6:]
            if packet[0] & 0x40:
                self.send(b"\2\0" + packet[1:5] + b"\1", 0x10)
            if body.startswith(low(80) + identity):
                assert body[38:44] == b"Howdy\0"
                self.messages.add("chat")
            elif body.startswith(low(254) + identity):
                assert body[37:53] in (assets.friend.bytes, assets.group.bytes)
                self.messages.add("im" if body[86] == 0 else "group")
            elif body.startswith(low(117) + identity):
                self.messages.add("touch")
            elif body.startswith(b"\xff\x01" + identity):
                assert len(body) == 146
                self.messages.add("create")
            elif body.startswith(b"\xff\x02" + identity):
                self.messages.add("edit")
            elif body.startswith(b"\x06" + identity):
                self.send(b"\x15" + body[33:49] + bytes(25))
            elif body == b"\x07" + identity:
                self.messages.add("sit")
            elif body.startswith(low(383) + identity):
                assert body[36:] == b"\1" + assets.item.bytes + b"\4"
                self.messages.add("wear")
            elif body.startswith(low(273) + identity):
                self.messages.add("folder")
            elif body.startswith(low(395) + identity):
                self.messages.add("attach")
            elif body.startswith(low(397) + agent.bytes):
                self.messages.add("detach")
            elif body.startswith(low(407)):
                self.messages.add("map")
            elif body.startswith(low(63) + identity):
                self.messages.add("teleport")
            elif body == low(249) + identity + code:
                self.region()
            elif body == low(149) + identity + bytes(4):
                self.replies += 1
            elif body.startswith(b"\4" + identity):
                assert len(body) == 115
                self.updates += 1
                flags, = struct.unpack_from("<I", body, 110)
                self.controls.append(flags)
                if flags & 65536:
                    self.messages.add("stand")
                if flags & 1:
                    self.x += .14
                    self.send(position(self.x))
                if flags & 256 and struct.unpack_from("<f", body, 41)[0] > 0:
                    self.turned = True
            elif body.startswith(b"\1") and len(body) == 6:
                self.ping = True
                self.send(b"\2" + body[1:2])
            elif body == b"\2\x2a":
                self.pongs += 1
            elif body.startswith(low(65531)):
                self.acks += 1
            elif body == low(252) + identity:
                self.logout = True
                self.sock.close()
                return

