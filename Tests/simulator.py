# Gregory Casamento <greg.casamento@gmail.com>
# SPDX-License-Identifier: GPL-3.0-only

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


def primitive(number, x, y, z, w, d, h, material):
    data = pack("<16sIB5xBB9fI16x", b"", number, 9, material, 0,
                w, d, h, x, y, z, 0, 0, 0, 0)
    return pack("<IH", 0, len(data)) + data


def avatar(number, x, y):
    header = pack("<I21xBBB3fB", number, 47, 4, 0, .7, .6, 2, 76)
    motion = pack("<16x3f48x", x, y, 24)
    return header + motion + bytes(31 + 8 + 4 + 3 + 66)


class Simulator(threading.Thread):
    def __init__(self):
        super().__init__(daemon=True)
        self.sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        self.sock.bind(("127.0.0.1", 0))
        self.sock.settimeout(12)
        self.port = self.sock.getsockname()[1]
        self.updates = self.replies = self.pongs = self.acks = 0
        self.sequence = 0
        self.logout = self.ping = False
        self.start()

    def send(self, body, flags=0):
        self.sequence += 1
        packet = pack(">BIB", flags, self.sequence, 0) + body
        self.sock.sendto(packet, self.peer)
        return packet

    def region(self):
        handshake = low(148) + bytes(5) + b"\x07Harbor\0" + bytes(17)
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
                  + avatar(6, 138, 121))
        delta = pack("<IBB16x3f12x4H6x", 5, 0, 1, 132, 121, 24,
                     32768, 32768, 32768, 65535)
        self.send(b"\x0f" + bytes(10) + b"\1" + bytes([len(delta)])
                  + delta + bytes(2))
        for i in range(8):
            group = [primitive(10 + i * 3, 106 + 6*i, 146, 24, 5, 6, 7, 3),
                     primitive(11 + i * 3, 106 + 6*i, 146, 28, 6, 7, 1, i),
                     primitive(12 + i * 3, 106 + 6*i, 143, 25, 3, .3, 2, 2)]
            self.send(b"\x0d" + bytes(10) + b"\3" + b"".join(group))
        # Truncated zero run must not break the circuit.
        self.send(b"\0", 0x80)

    def run(self):
        # Simulate the loss of the first UseCircuitCode packet.
        first, self.peer = self.sock.recvfrom(2048)
        assert first[6:] == low(3) + code + session.bytes + agent.bytes
        retry, _ = self.sock.recvfrom(2048)
        assert retry[1:] == first[1:] and retry[0] == 0x60
        self.send(low(65531) + b"\1" + pack("<I", 1))
        while True:
            packet, _ = self.sock.recvfrom(2048)
            body = packet[6:]
            if packet[0] & 0x40:
                self.send(b"\2\0" + packet[1:5] + b"\1", 0x10)
            if body == low(249) + identity + code:
                self.region()
            elif body == low(149) + identity + bytes(4):
                self.replies += 1
            elif body.startswith(b"\4" + identity):
                assert len(body) == 115
                self.updates += 1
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

