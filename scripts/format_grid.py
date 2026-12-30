"""Tiny synthetic HDF5 cases for the workbench. No instrument observations."""
import struct


def le(fmt, *values):
    return struct.pack("<"+fmt, *values)


def space(shape):
    # Version 2 dataspace, scalar or simple. All dimensions are fixed.
    return bytes([2, len(shape), 0, int(bool(shape))]) + le("Q"*len(shape), *shape)


def integer(n):
    return le("III", 0x810, n, 8*n << 16)


def message(tag, body):
    data = body + bytes(-len(body) % 8)
    return le("HHI", tag, len(data), 0) + data


def attribute(key, value):
    name = key.encode("ascii") + b"\0"
    dims = space(())
    if isinstance(value, str):
        data = value.encode("ascii") + b"\0"
        dtype = le("II", 0x13, len(data))
    elif isinstance(value, float):
        dtype = le("IIBBHBBBBI", 0x3f2011, 8, 0, 0, 64, 52, 11, 0, 52, 1023)
        data = le("d", value)
    else:
        seq = value if isinstance(value, tuple) else (value,)
        if len(seq) > 1:
            dims = space((len(seq),))
        small = key in ("_FillValue", "valid_range", "missing_value")
        dtype = integer(2 if small else 4)
        data = le(("h" if small else "i")*len(seq), *seq)
    header = le("BBHHHB", 3, 0, len(name), len(dtype), len(dims), 0)
    return message(12, header + name + dtype + dims + data)


def obj(messages):
    payload = b"".join(messages)
    return le("BBHIII", 1, 0, len(messages), 1, len(payload), 0) + payload


def dataset(shape, values, attrs):
    raw = le("h"*len(values), *values)
    return obj([message(1, space(shape)), message(3, integer(2)),
                message(8, le("BBH", 3, 0, len(raw))+raw),
                *(attribute(k, v) for k, v in attrs.items())])


def compact_group(entries):
    # Root entry with a compact group, direct hard links and a v0 superblock.
    none = (1 << 64) - 1
    start = 96
    body = bytearray()
    links = [message(2, le("BBQQ", 0, 0, none, none)), message(10, bytes(2))]
    for key, data in entries.items():
        name = key.encode("ascii")
        links.append(message(6, bytes([1, 0, len(name)]) + name + le("Q", start + len(body))))
        body += data
    root = start + len(body)
    body += obj(links)
    head = b"\x89HDF\r\n\x1a\n" + bytes([0, 0, 0, 0, 0, 8, 8, 0]) + le("HHI", 4, 16, 0)
    head += le("QQQQQQ", 0, none, start+len(body), none, 0, root) + bytes(24)
    return head + body


def grid(case, units="degree_Celsius"):
    ys, xs = [60, 0, -60], [0, 60, 120, 180, 240, 300]
    if case == "reverse":
        xs.reverse()
        ys.reverse()
    if case == "irregular":
        ys[1] = 3
    if case == "duplicate":
        xs = [0, 72, 144, 216, 288, 360]
    if case == "gap":
        ys[1] = -999
    data = {}
    for index, (name, coords, unit) in enumerate([
            ("time", [1, 2], "day"), ("depth", [0, 50], "m"),
            ("latitude", ys, "degrees_north"), ("longitude", xs, "degrees_east")]):
        data[name] = dataset([len(coords)], coords, {"CLASS": "DIMENSION_SCALE", "_Netcdf4Dimid": index,
                                                     "units": unit, "_FillValue": -999})
    raw = list(range(72))
    raw[4], raw[29] = -999, -7
    if case == "empty":
        raw = [-999]*72
    data["temp"] = dataset((2, 2, 3, 6), raw, {"_Netcdf4Coordinates": (0, 1, 2, 3),
        "units": units, "_FillValue": -999, "missing_value": -7,
        "valid_range": (0, 69), "scale_factor": .25, "add_offset": 277.0 if units == "K" else -2.0})
    return compact_group(data)
