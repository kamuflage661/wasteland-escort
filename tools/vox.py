"""Minimal MagicaVoxel .vox reader: returns (size, voxels[N,4] as x,y,z,colour_index, palette or None)."""
import struct
import numpy as np


def read_vox(path):
    data = open(path, "rb").read()
    assert data[:4] == b"VOX ", path
    pos = 8
    size = None
    vox = None
    pal = None

    def chunks(start, end):
        p = start
        while p < end:
            cid = data[p:p + 4]
            n, m = struct.unpack_from("<ii", data, p + 4)
            yield cid, p + 12, n, m
            p += 12 + n + m

    # MAIN chunk holds everything as children
    cid, body, n, m = next(chunks(pos, len(data)))
    for cid, body, n, m in chunks(body + n, body + n + m):
        if cid == b"SIZE" and size is None:
            size = struct.unpack_from("<iii", data, body)
        elif cid == b"XYZI" and vox is None:
            cnt = struct.unpack_from("<i", data, body)[0]
            vox = np.frombuffer(data, dtype=np.uint8, count=cnt * 4, offset=body + 4).reshape(-1, 4).copy()
        elif cid == b"RGBA":
            pal = np.frombuffer(data, dtype=np.uint8, count=1024, offset=body).reshape(256, 4).copy()
    return size, vox, pal
