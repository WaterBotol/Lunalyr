"""Writes Sources/Resources/SwiftF0.weights from SwiftF0's model.onnx (stdlib only).

Usage: python3 -I ThirdParty/SwiftF0/convert.py path/to/model.onnx Sources/Resources/SwiftF0.weights

The file is what `KaraokeSwiftF0` reads, all little-endian:
  - 12-byte header: the ASCII magic "SwF0", UInt32 version 1, UInt32 count of floats (25,772);
  - then `count` float32 values: the tensors below, one after another, each in ONNX's row-major order.
    Convolutions are weight [out, in, kh, kw] then bias [out]; 1-D ones have kh = 1.
    Each filterbank is its indices (int32 in the graph, stored as exact floats: bin * 128 + band) then
    its weights, for the 1024-, 2048- and 512-sample spectra in that order.
Nothing else in the graph is stored: the Hann windows and the pitch bins are computed in Swift.
"""
import hashlib
import struct
import sys

SHA256 = "6385e8c2ebc3872e82c9ff5946228de44cd3be77a750ea53698b7dbfe94b0a22"

# (ONNX initialiser, shape) in file order.
TENSORS = [
    ("v353", [12, 3, 3, 3]), ("v354", [12]),      # stem conv
    ("v357", [12, 12, 7, 3]), ("v358", [12]),    # block 1 (dilation 1)
    ("v361", [12, 12, 7, 3]), ("v362", [12]),
    ("v366", [12, 12, 7, 1]), ("v367", [12]),    # block 2 (17)
    ("v370", [12, 12, 7, 1]), ("v371", [12]),
    ("v375", [12, 12, 5, 1]), ("v376", [12]),    # block 3 (27)
    ("v379", [12, 12, 5, 1]), ("v380", [12]),
    ("v384", [12, 12, 3, 1]), ("v385", [12]),    # block 4 (40)
    ("v388", [12, 12, 3, 1]), ("v389", [12]),
    ("v393", [12, 12, 3, 1]), ("v394", [12]),    # block 5 (48)
    ("v397", [12, 12, 3, 1]), ("v398", [12]),
    ("v402", [12, 12, 7, 3]), ("v403", [12]),    # block 6 (2)
    ("v406", [12, 12, 7, 3]), ("v407", [12]),
    ("v413", [4, 12, 3, 3]), ("v414", [4]),      # head
    ("v425", [1, 4, 1, 1]), ("v426", [1]),       # pitch logits
    ("v417", [4, 4, 5, 1]), ("v418", [4]),       # confidence, over frequency
    ("v430", [16, 5, 3]), ("v431", [16]),        # confidence, over time
    ("v434", [1, 16, 1]), ("v435", [1]),
    ("v123", [1032]), ("v124", [1032]),          # filterbank, 1024-sample spectrum
    ("v241", [2036]), ("v242", [2036]),          # 2048
    ("v342", [539]), ("v343", [539]),            # 512
]


def varint(b, i):
    r = s = 0
    while True:
        c = b[i]
        i += 1
        r |= (c & 0x7F) << s
        s += 7
        if c < 0x80:
            return r, i


def fields(b):
    i, out = 0, []
    while i < len(b):
        key, i = varint(b, i)
        f, w = key >> 3, key & 7
        if w == 0:
            v, i = varint(b, i)
        elif w == 1:
            v, i = b[i:i + 8], i + 8
        elif w == 2:
            n, i = varint(b, i)
            v, i = b[i:i + n], i + n
        elif w == 5:
            v, i = b[i:i + 4], i + 4
        else:
            raise ValueError("wire type %d" % w)
        out.append((f, w, v))
    return out


def tensor(b):
    """TensorProto: (name, dims, values) for raw float32 or int32 data."""
    name, dims, dtype, raw = "", [], None, None
    for f, w, v in fields(b):
        if f == 1:
            if w == 2:
                j = 0
                while j < len(v):
                    d, j = varint(v, j)
                    dims.append(d)
            else:
                dims.append(v)
        elif f == 2:
            dtype = v
        elif f == 8:
            name = v.decode()
        elif f == 9:
            raw = v
    if raw is None or dtype not in (1, 6):
        return name, dims, None
    code = "f" if dtype == 1 else "i"
    return name, dims, list(struct.unpack("<%d%s" % (len(raw) // 4, code), raw))


def main():
    source, target = sys.argv[1], sys.argv[2]
    data = open(source, "rb").read()
    digest = hashlib.sha256(data).hexdigest()
    if digest != SHA256:
        sys.exit("unexpected model.onnx (sha256 %s)" % digest)
    graph = next(v for f, w, v in fields(data) if f == 7)
    found = {}
    for f, w, v in fields(graph):
        if f == 5:
            name, dims, values = tensor(v)
            found[name] = (dims, values)
    values = []
    for name, shape in TENSORS:
        dims, vals = found[name]
        if dims != shape or vals is None:
            sys.exit("%s: %s, expected %s" % (name, dims, shape))
        values += [float(x) for x in vals]
    body = struct.pack("<%df" % len(values), *values)
    open(target, "wb").write(b"SwF0" + struct.pack("<II", 1, len(values)) + body)
    print("%d floats, %d bytes, sha256 %s" % (len(values), 12 + len(body),
                                              hashlib.sha256(b"SwF0" + struct.pack("<II", 1, len(values)) + body).hexdigest()))


main()
