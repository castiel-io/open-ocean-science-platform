"""Read only pinned ETOPO 2022 v1, 15 arc-second surface GeoTIFF byte ranges."""

from array import array
import csv
from functools import lru_cache
import hashlib
from itertools import accumulate
import json
import math
from pathlib import Path
import re
import struct
import sys
from urllib.request import Request, urlopen
import zlib

ROOT = Path.cwd()
RELIEF = ROOT / "browser/platform/modules/relief"
DATA = ROOT / "browser/platform/data"
EXTRA = Path(__file__).resolve().parents[1] / "docs/track-bed-extra.csv"
NOAA = ("https://www.ngdc.noaa.gov/mgg/global/relief/ETOPO2022/data/15s/"
        "15s_surface_elev_gtif/ETOPO_2022_v1_15s_{}_surface.tif")
PART = re.compile(r"([NS]\d\d[EW]\d{3})-(\d+)-(\d+)\.dat", re.ASCII)
PIXELS = 240  # pixels/degree
SIDE = 3600   # pixels/source file
NODATA = -99999
BLOCK = 256
ACROSS = (SIDE + BLOCK - 1) // BLOCK


def check(condition, message):
    if not condition:
        raise ValueError(message)


def digest(blob):
    return hashlib.sha256(blob).hexdigest()


def json_data(path):
    return json.loads(path.read_bytes())


def range_pins():
    pins, urls = {}, set()
    for name in ("files.json", "nearby-files.json", "region-files.json"):
        manifest = json_data(RELIEF / name)
        urls.update(manifest["sources"])
        for key, value in manifest["sha256"].items():
            check(pins.setdefault(key, value) == value, f"Conflicting pin for {key}")
    check(len(pins) == 495, "Expected 495 distinct local and regional byte ranges")
    with EXTRA.open(encoding="ascii", newline="") as rows:
        for item in csv.DictReader(rows):
            key = item["range"]
            check(key not in pins, "Duplicate track range")
            pins[key] = item["sha256"]
    check(len(pins) == 497, "Expected two additional ranges")
    for key, value in pins.items():
        check(PART.fullmatch(key) and re.fullmatch("[a-f0-9]{64}", value), "Malformed range pin")
    expected = {NOAA.format(PART.fullmatch(key)[1]) for key in pins}
    check(urls == expected and len(urls) == 60, "Missing or unknown NOAA source URL")
    return pins


def fetch_range(tag, offset, size):
    """Reject full files, content transformations and mismatched range metadata."""
    check(0 <= offset < 64 * 1024**2 and 0 < size <= 256 * 1024, "Unexpected byte range")
    end = offset + size - 1
    query = Request(NOAA.format(tag), headers={"Range": f"bytes={offset}-{end}",
                                              "Accept-Encoding": "identity"})
    with urlopen(query, timeout=45) as remote:
        check(remote.status == 206 and remote.url.startswith("https://"),
              "NOAA endpoint did not return a partial HTTPS response")
        content_range = remote.headers.get("Content-Range", "")
        match = re.fullmatch(rf"bytes {offset}-{end}/([0-9]+)", content_range)
        check(match and int(match[1]) > end, "Wrong Content-Range")
        check(remote.headers.get("Content-Encoding", "identity") == "identity", "Encoded response")
        data = remote.read(size + 1)
        check(len(data) == size, "Wrong response length")
        return data


def decode_header(raw, west, north):
    """Read IFD 0 and check registration, CRS, sample type and tile table."""
    check(len(raw) == 4096 and raw[:4] == b"II*\0", "Expected little-endian classic TIFF")
    pos = struct.unpack_from("<I", raw, 4)[0]
    count = struct.unpack_from("<H", raw, pos)[0]
    check(pos + 2 + count * 12 <= len(raw), "Incomplete TIFF directory")
    fields = {256, 257, 258, 259, 277, 284, 317, 322, 323, 324, 325, 339, 33550, 33922, 34735, 42113}
    tags = {}
    for j in range(count):
        item = pos + 2 + j * 12
        tag, kind, n, ptr = struct.unpack_from("<HHII", raw, item)
        if tag not in fields:
            continue
        code = {2: "c", 3: "H", 4: "I", 12: "d"}[kind]
        size = n * struct.calcsize(code)
        start = item + 8 if size <= 4 else ptr
        check(tag not in tags and start + size <= len(raw), "Invalid TIFF tag")
        tags[tag] = struct.unpack_from(f"<{n}{code}", raw, start)
    expected = {256: SIDE, 257: SIDE, 258: 32, 259: 8, 277: 1, 284: 1, 317: 3,
                322: BLOCK, 323: BLOCK, 339: 3}
    check(all(tags[key] == (value,) for key, value in expected.items()), "Unexpected raster format")
    check(tags[33550][:2] == (1 / PIXELS, 1 / PIXELS) and
          tags[33922] == (0, 0, 0, west, north, 0), "Grid spacing or tiepoint mismatch")
    keys = tags[34735]
    check(len(keys) == 4 + 4 * keys[3], "Malformed GeoKey directory")
    codes = {key: value for key, loc, n, value in zip(*[iter(keys[4:])] * 4, strict=True)
             if loc == 0 and n == 1}
    check(codes[1025] == 1 and codes[2048] == 4326 and codes[4096] == 3855,
          "Expected pixel areas, WGS84 and EGM2008")
    check(int(b"".join(tags[42113]).rstrip(b"\0")) == NODATA, "Unexpected nodata marker")
    check(len(tags[324]) == len(tags[325]) == ACROSS**2, "Incomplete block index")
    return list(zip(tags[324], tags[325], strict=True))


def decode_tile(data):
    """DEFLATE, then inverse TIFF floating-point predictor per scanline."""
    n = BLOCK * BLOCK * 4
    stream = zlib.decompressobj()
    shuffled = stream.decompress(data, n + 1)
    check(len(shuffled) == n and stream.eof and not stream.unused_data, "Bad compressed block")
    pixels = bytearray(n)
    width = 4 * BLOCK
    for j in range(0, n, width):
        channels = bytes(s & 255 for s in accumulate(shuffled[j:j + width]))
        for k in range(4):
            pixels[j + k:j + width:4] = channels[k * BLOCK:(k + 1) * BLOCK]
    samples = array("f")
    samples.frombytes(pixels)
    check(samples.itemsize == 4, "Need 32-bit floats")
    if sys.byteorder == "little":
        samples.byteswap()
    return samples


def tile_name(west, north):
    return f"{'N' if north >= 0 else 'S'}{abs(north):02}{'E' if west >= 0 else 'W'}{abs(west):03}"


class Surface:
    def __init__(self, cache, download):
        self.cache = cache
        self.download = download
        self.pins = range_pins()
        self.touched = set()
        self.header = lru_cache(maxsize=64)(self._header)
        self.tile = lru_cache(maxsize=48)(self._tile)

    def part(self, tag, offset, size):
        name = f"{tag}-{offset}-{size}.dat"
        check(name in self.pins, f"Unpinned source block {name}")
        path = self.cache / name
        if not path.exists() and self.download:
            buf = fetch_range(tag, offset, size)
            check(digest(buf) == self.pins[name], f"Source revision changed for {name}")
            self.cache.mkdir(parents=True, exist_ok=True)
            with path.open("xb") as out:
                out.write(buf)
        check(path.is_file(), f"Missing {name}. Supply the byte range or use --download.")
        check(path.stat().st_size == size, f"Unexpected byte count for {name}")
        buf = path.read_bytes()
        check(digest(buf) == self.pins[name], f"Local pin mismatch for {name}")
        self.touched.add(name)
        return buf

    def _header(self, west, north):
        return decode_header(self.part(tile_name(west, north), 0, 4096), west, north)

    def _tile(self, west, north, index):
        offset, size = self.header(west, north)[index]
        return decode_tile(self.part(tile_name(west, north), offset, size))

    def pixel(self, col, row):
        # First choose the 15-degree file, then its internal 256-pixel block.
        # Padding at the east and south file edges is outside the source grid.
        xfile, x = divmod(col % (360 * PIXELS), SIDE)
        yfile, y = divmod(row, SIDE)
        index = (y // BLOCK) * ACROSS + x // BLOCK
        block = self.tile(15 * xfile - 180, 90 - 15 * yfile, index)
        value = block[(y % BLOCK) * BLOCK + x % BLOCK]
        check(math.isfinite(value) and value != NODATA, "Missing ETOPO elevation")
        return value

    def depth(self, lon, lat, *, wet=False, seams=None):
        x = ((lon + 180) % 360) * PIXELS - 0.5
        y = (90 - lat) * PIXELS - 0.5
        i, j = math.floor(x), math.floor(y)
        check(0 <= j < 180 * PIXELS - 1, "No latitude brackets")
        if seams is not None:
            if i % (360 * PIXELS) == 360 * PIXELS - 1:
                seams["dateline"] += 1
            if i % SIDE == SIDE - 1 or j % SIDE == SIDE - 1:
                seams["file"] += 1
            if (i % SIDE) % BLOCK == BLOCK - 1 or (j % SIDE) % BLOCK == BLOCK - 1:
                seams["block"] += 1
        a, b = self.pixel(i, j), self.pixel(i + 1, j)
        c, d = self.pixel(i, j + 1), self.pixel(i + 1, j + 1)
        if wet:
            check(max(a, b, c, d) < 0, "Non-water cell on an acoustic track")
        u, t = x - i, y - j
        return -((1 - u) * (a + t * (c - a)) + u * (b + t * (d - b)))


def byte_counts(keys):
    sizes = [(int(PART.fullmatch(key)[2]), int(PART.fullmatch(key)[3])) for key in keys]
    headers = sum(offset == 0 for offset, _ in sizes)
    return dict(headers=headers, compressed_blocks=len(keys) - headers,
                bytes=sum(size for _, size in sizes))
