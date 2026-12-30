"""Small independent readers for the exact, SHA-256-pinned Argo inputs.

These are deliberately not general NetCDF/HDF5 readers. Read only fixed arrays,
never evaluate metadata, and fail on an unexpected layout. See docs/bgc-replay.md.
"""

from functools import lru_cache
import math
import re
import struct
import zlib


def check(condition, message):
    if not condition:
        raise ValueError(message)


def block(data, start, length):
    check(0 <= start <= start + length <= len(data), "Truncated array or header")
    return data[start:start + length]


def variable(shape, fmt, data):
    size = math.prod(shape)
    check(0 < size <= 1_000_000 and size * struct.calcsize(fmt) == len(data),
          "Unexpected Argo array size")
    if fmt.endswith("c"):
        values = data.decode("ascii")
    else:
        values = struct.unpack(f"{fmt[0]}{size}{fmt[1]}", data)
    return shape, values


class Classic:
    """CDF-1/2 profile arrays. No sampled fields use the unlimited history axis."""

    def __init__(self, data):
        check(data[:4] in (b"CDF\1", b"CDF\2"), "Expected CDF-1 or CDF-2")
        self.data = data
        self.headers = {}
        self.pos = 8  # skip the signature and numrecs

        def uint(width=4):
            self.pos += width
            return int.from_bytes(block(data, self.pos - width, width), "big")

        def payload(size):
            value = block(data, self.pos, size)
            self.pos += (size + 3) // 4 * 4
            return value

        def name():
            return payload(uint()).decode("ascii")

        def entries(tag):
            kind, count = uint(), uint()
            check((kind == tag or kind == count == 0) and count <= 10000, "Bad CDF list")
            return range(count)

        def dtype():
            kind = uint()
            check(1 <= kind <= 6, "Unsupported CDF type")
            return ">" + "bchifd"[kind - 1]

        def attributes():
            names = set()
            for _ in entries(12):
                names.add(name())
                payload(struct.calcsize(dtype()) * uint())
            return names

        dims = [(name(), uint()) for _ in entries(10)]
        attributes()
        for _ in entries(11):
            key = name()
            rank = uint()
            check(rank <= 8 and key not in self.headers, "Unexpected CDF header")
            shape = tuple(dims[uint()][1] for _ in range(rank))
            attrs = attributes()
            fmt, size = dtype(), uint()
            offset = uint(4 if data[3] == 1 else 8)
            self.headers[key] = shape, fmt, offset, size, attrs

    def read(self, name):
        shape, fmt, start, size, attrs = self.headers[name]
        length = math.prod(shape) * struct.calcsize(fmt)
        check(all(shape) and size >= length and not {"scale_factor", "add_offset"} & attrs,
              f"Expected unpacked, fixed-size variable {name}")
        return variable(shape, fmt, block(self.data, start, length))


def u64(data, start):
    return struct.unpack_from("<Q", data, start)[0]


def messages(data, start):
    """Pinned files use object header v2 and optionally OCHK continuations."""
    check(data[start:start + 5] == b"OHDR\2", "Expected HDF5 object header v2")
    flags = data[start + 5]
    check(flags in (1, 13), "Unexpected object header flags")
    pending = [(start + 8, struct.unpack_from("<H", data, start + 6)[0])]
    seen = set()
    out = {}
    while pending:
        pos, size = pending.pop()
        check(pos not in seen and len(seen) < 16, "Invalid continuation chain")
        seen.add(pos)
        end = pos + size
        while pos + (6 if flags & 4 else 4) <= end:
            kind, length = struct.unpack_from("<BH", data, pos)
            pos += 6 if flags & 4 else 4
            value = block(data, pos, length)
            pos += length
            check(pos <= end, "Invalid HDF5 header message")
            if kind == 16:
                ptr, n = struct.unpack("<QQ", value)
                check(data[ptr:ptr + 4] == b"OCHK" and n >= 8, "Invalid continuation")
                pending.append((ptr + 4, n - 8))
            elif kind in (1, 2, 3, 8, 11):
                check(kind not in out, "Duplicate HDF5 message")
                out[kind] = value
    return out


class Hdf:
    """Pinned layout only: root hard links, contiguous or one complete chunk."""

    TYPES = {
        bytes.fromhex("1300000001000000"): "<c",
        bytes.fromhex("100800000400000000002000"): "<i",
        bytes.fromhex("11201f000400000000002000170800177f000000"): "<f",
        bytes.fromhex("11203f000800000000004000340b0034ff030000"): "<d",
    }

    def __init__(self, data):
        check(data[:12] == b"\x89HDF\r\n\x1a\n\2\10\10\0" and u64(data, 28) == len(data),
              "Expected pinned HDF5 superblock")
        self.data = data
        links = messages(data, u64(data, 36))[2]
        check(links[:2] == b"\0\3", "Expected indexed root links")
        self.heap = u64(links, 10)
        check(data[self.heap:self.heap + 4] == b"FRHP", "Missing root heap")

    def read(self, name):
        data = self.data
        # Unique, creation-ordered hard link in the root group's direct heap blocks.
        # No B-tree lookup by name or support for general HDF5 link traversal.
        key = bytes([len(name)]) + name.encode("ascii")
        matches = []
        for entry in re.finditer(rb"\x01\x04.{8}" + re.escape(key), data, re.S):
            heap_block = data.rfind(b"FHDB\0", 0, entry.start())
            if heap_block >= 0 and u64(data, heap_block + 5) == self.heap:
                matches.append(u64(data, entry.end()))
        check(len(matches) == 1, f"Expected one HDF5 root link for {name}")
        meta = messages(data, matches[0])
        space, fmt, layout = meta[1], self.TYPES[meta[3]], meta[8]
        check(space[0] == 2 and 1 <= space[1] <= 3 and space[3] == 1,
              "Expected simple dataspace")
        shape = struct.unpack_from(f"<{space[1]}Q", space, 4)
        unit = struct.calcsize(fmt)
        size = math.prod(shape) * unit
        check(0 < size <= 1024 * 1024, "Unexpected HDF5 field size")
        if layout[:2] == b"\3\1":
            check(11 not in meta and u64(layout, 10) == size, "Bad contiguous field")
            payload = block(data, u64(layout, 2), size)
        else:
            check(layout[:2] == b"\3\2" and layout[2] == len(shape) + 1 and
                  struct.unpack(f"<{layout[2]}I", layout[11:]) == (*shape, unit),
                  "Expected a single full-field chunk")
            tree = u64(layout, 3)
            check(data[tree:tree + 8] == b"TREE\1\0\1\0", "Unexpected chunk index")
            length, mask = struct.unpack_from("<II", data, tree + 24)
            origin = tree + 32
            check(mask == 0 and not any(block(data, origin, 8 * layout[2])),
                  "Filtered-out or displaced chunk")
            payload = block(data, u64(data, origin + 8 * layout[2]), length)
            if 11 in meta:
                # Pipeline v2: shuffle by element size, then DEFLATE level 1.
                pipeline = struct.pack("<BBHHHIHHHI", 2, 2, 2, 1, 1, unit, 1, 1, 1, 1)
                check(meta[11] == pipeline, "Unsupported filter pipeline")
                stream = zlib.decompressobj()
                shuffled = stream.decompress(payload, size + 1)
                check(stream.eof and not stream.unused_data and len(shuffled) == size,
                      "Unexpected decompression length")
                unpacked = bytearray(size)
                stride = size // unit
                for byte in range(unit):
                    unpacked[byte::unit] = shuffled[byte * stride:(byte + 1) * stride]
                payload = unpacked
        return variable(shape, fmt, payload)


class Cast:
    """Profile-indexed numeric rows, text flags and named parameter modes."""

    def __init__(self, path):
        data = path.read_bytes()
        reader = Classic(data) if data.startswith(b"CDF") else Hdf(data)
        self.field = lru_cache(maxsize=96)(reader.read)
        prefix = path.name.split("_")[0][:-7]
        kind, version = {"SD": ("Argo synthetic profile", "1.0"), "BD": ("B-Argo profile", "3.1"),
                         "D": ("Argo profile", "3.1")}[prefix]
        for key, expected in (("DATA_TYPE", kind), ("FORMAT_VERSION", version),
                              ("REFERENCE_DATE_TIME", "19500101000000")):
            check(self.field(key)[1].strip(" \0") == expected, f"Unexpected {key}")
        self.nprof, self.nlevels = self.field("PRES")[0]
        check(1 <= self.nprof <= 64 and 1 <= self.nlevels <= 10000, "Unexpected profile size")
        self.wmo = self.text("PLATFORM_NUMBER")
        self.cycle = self.row("CYCLE_NUMBER")[0]
        self.direction = self.text("DIRECTION")
        check(path.name.endswith(f"{self.wmo}_{self.cycle:03d}.nc") and self.direction == "A",
              "Argo identity mismatch")
        self.modes = []
        for index in range(self.nprof):
            check((self.text("PLATFORM_NUMBER", index), self.row("CYCLE_NUMBER", index)[0],
                   self.text("DIRECTION", index)) == (self.wmo, self.cycle, self.direction),
                  "Mixed profile identity")
            names = self.row("STATION_PARAMETERS", index)
            width = self.field("STATION_PARAMETERS")[0][-1]
            labels = [names[j:j + width].strip(" \0") for j in range(0, len(names), width)]
            if path.name.startswith("D"):
                flags = self.text("DATA_MODE", index) * len(labels)
            else:
                flags = self.row("PARAMETER_DATA_MODE", index)
            mapping = {k: v for k, v in zip(labels, flags, strict=True) if k}
            check(len(mapping) == len([k for k in labels if k]), "Duplicate parameter")
            self.modes.append(mapping)

    def row(self, name, index=0):
        shape, values = self.field(name)
        check(shape[0] == self.nprof and 0 <= index < self.nprof, f"Wrong profile axis {name}")
        width = math.prod(shape[1:])
        return values[index * width:(index + 1) * width]

    def text(self, name, index=0):
        return self.row(name, index).strip(" \0")

    def series(self, name, index=0):
        check(self.field(name)[0] == (self.nprof, self.nlevels), f"Wrong level axes {name}")
        return self.row(name, index)
