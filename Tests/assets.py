# Gregory Casamento <greg.casamento@gmail.com>
# SPDX-License-Identifier: GPL-3.0-only

from io import BytesIO
from struct import pack
from uuid import uuid4
import zlib
from PIL import Image

texture = uuid4()
mesh = uuid4()
root = uuid4()
friend = uuid4()
group = uuid4()
item = uuid4()


def jpeg2000():
    image = Image.new("RGB", (32, 32), "#85ccd3")
    stream = BytesIO()
    image.save(stream, format="JPEG2000", no_jp2=True)
    return stream.getvalue()


def size(n):
    return pack(">I", n)


def binary(value):
    if isinstance(value, dict):
        fields = [b"k" + size(len(k)) + k.encode() + binary(v)
                  for k, v in value.items()]
        return b"{" + size(len(value)) + b"".join(fields) + b"}"
    if isinstance(value, list):
        return b"[" + size(len(value)) + b"".join(map(binary, value)) + b"]"
    if isinstance(value, int):
        return b"i" + size(value)
    return b"b" + size(len(value)) + value


def triangle():
    lod = zlib.compress(binary([{
        "Position": pack("<9H", 0, 0, 0, 65535, 0, 0, 0, 65535, 65535),
        "TriangleList": pack("<3H", 0, 1, 2)}]))
    return binary({"high_lod": {"offset": 0, "size": len(lod)}}) + lod

animation = uuid4()


def nod():
    header = pack("<HHifBffiffII", 1, 0, 3, 2., 0, 0., 2., 1, 0., 0., 0, 1)
    keys = b"mHead\0" + pack("<ii", 3, 2)
    keys += pack("<4H4H", 0, 32768, 30000, 32768, 65535, 32768, 35536, 32768)
    return header + keys + bytes(8)
