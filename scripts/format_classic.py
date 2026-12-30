"""Small CDF test encoder and fixed-field projection for the pinned CDF-1 casts only."""
from dataclasses import dataclass, field
from io import BytesIO
from math import prod
import struct

# NC_BYTE, NC_CHAR, NC_SHORT, NC_INT, NC_FLOAT, NC_DOUBLE.
FORMAT = {1: "b", 2: "s", 3: "h", 4: "i", 5: "f", 6: "d"}
SIZE = {k: struct.calcsize(">"+v) for k, v in FORMAT.items()}


def packed(kind, *items):
    return struct.pack(">"+str(len(items))+FORMAT[kind], *items)


def word(*items):
    return struct.pack(">"+str(len(items))+"I", *items)


def align(data):
    return data + bytes(-len(data) % 4)


def label(s):
    b = s.encode("ascii")
    return word(len(b)) + align(b)


@dataclass
class Column:
    axes: tuple
    kind: int
    raw: bytes
    attrs: dict = field(default_factory=dict)


def attributes(items):
    out = bytearray(word(12 if items else 0, len(items)))
    for name, (kind, value) in items.items():
        out += label(name) + word(kind, len(value)//SIZE[kind]) + align(value)
    return out


def encode(dims, columns, version, record=None):
    """Use each column's row-major bytes. Vary declaration, record and offset widths."""
    n = dims[record] if record else 0
    header = bytearray(b"CDF"+bytes([version])+word(n, 10, len(dims)))
    for name, length in dims.items():
        header += label(name) + word(0 if name == record else length)
    header += attributes({}) + word(11, len(columns))
    fixed, slabs, patches = [], [], {}
    for name, col in columns.items():
        axes = [list(dims).index(key) for key in col.axes]
        if len(col.raw) != SIZE[col.kind] * prod(dims[d] for d in col.axes) or record in col.axes[1:]:
            raise ValueError("inconsistent test column " + name)
        sequence = record is not None and col.axes[:1] == (record,)
        width = len(col.raw)//n if sequence else len(col.raw)
        header += label(name) + word(len(axes), *axes) + attributes(col.attrs)
        header += word(col.kind, (width+3)//4*4)
        patches[name] = len(header)
        header += bytes(4*version)
        (slabs if sequence else fixed).append((name, width))
    offsets = {}
    buf = bytearray(header)
    for name, _ in fixed:
        offsets[name] = len(buf)
        buf += align(columns[name].raw)
    for row in range(n):
        for name, stride in slabs:
            offsets.setdefault(name, len(buf))
            b = columns[name].raw[row*stride:(row+1)*stride]
            buf += b if len(slabs) == 1 else align(b)
    for name, pos in patches.items():
        struct.pack_into(">I" if version == 1 else ">Q", buf, pos, offsets[name])
    return bytes(buf)


def profile_columns(blob):
    """Read fixed fields from the eleven verified GDAC sources, omitting history records."""
    stream = BytesIO(blob)
    if stream.read(4) != b"CDF\x01":
        raise ValueError("expected a pinned CDF-1 source")

    def u32():
        return int.from_bytes(stream.read(4), "big")

    def block(n):
        return stream.read((n+3)//4*4)[:n]

    def string():
        return block(u32()).decode("ascii")

    def section(tag):
        actual, count = u32(), u32()
        if actual != tag and (actual, count) != (0, 0):
            raise ValueError("unexpected CDF directory")
        return range(count)

    def props():
        result = {}
        for _ in section(12):
            key, kind, n = string(), u32(), u32()
            result[key] = (kind, block(n*SIZE[kind]))
        return result

    u32()  # Record count for N_HISTORY.
    dims = {string(): u32() for _ in section(10)}
    props()
    columns = {}
    for _ in section(11):
        name = string()
        axes = tuple(list(dims)[u32()] for _ in range(u32()))
        attrs, kind, _, offset = props(), u32(), u32(), u32()
        if "N_HISTORY" in axes:
            continue
        size = SIZE[kind] * prod(dims[d] for d in axes)
        columns[name] = Column(axes, kind, blob[offset:offset+size], attrs)
    return {key: n for key, n in dims.items() if key != "N_HISTORY"}, columns


def synthetic():
    """Construction and expected physical values are separate, in file order."""
    dims = {"sensor": 5, "hour": 3, "band": 2}
    cols = {
        "temp": Column(("hour", "sensor"), 3, packed(3, -9, *range(-4, 9), 99), {
            "units": (2, b"degree_Celsius"), "_FillValue": (3, packed(3, 99)),
            "missing_value": (3, packed(3, -2, 4)), "valid_min": (3, packed(3, -4)),
            "valid_max": (3, packed(3, 7)), "scale_factor": (5, packed(5, -.5)),
            "add_offset": (5, packed(5, 6))}),
        "length": Column(("sensor",), 6, packed(6, -1.5, 0, 1.25, float("nan"), 2.5),
                         {"units": (2, b"km")}),
        "quality": Column(("hour",), 1, packed(1, 0, 1, -1), {"_FillValue": (1, packed(1, -1))}),
        "matrix": Column(("sensor", "band"), 5, packed(5, 0, 500, 4000, 4500, 1, -2, 45, 78, 6, 88),
                         {"units": (2, b"m"), "valid_range": (5, packed(5, 0, 4000))}),
        "pressure": Column(("hour",), 4, packed(4, -200, 0, 1234567), {"units": (2, b"Pa")}),
        "label": Column(("hour",), 2, b"ABC"),
    }
    checks = [
        ("temp", "K", [None, 281.15, 280.65, None, 279.65, 279.15, 278.65, 278.15, 277.65,
                       None, 276.65, 276.15, 275.65, None, None]),
        ("length", "m", [-1500, 0, 1250, None, 2500]),
        ("quality", "", [0, 1, None]),
        ("matrix", "km", [0, .5, 4, None, .001, None, .045, .078, .006, .088]),
        ("pressure", "dbar", [-.02, 0, 123.4567]),
    ]
    return dims, cols, checks
