"""Check coastline distance, ETOPO1 samples and the Argo origins of four tracks.

Run from the source root. Only --download may fetch the pinned public cases.
"""

from array import array
from collections import Counter
from concurrent.futures import ThreadPoolExecutor
import argparse
import csv
import gzip
import json
import math
from pathlib import Path
import struct
import subprocess
import sys
import zlib
from tempfile import TemporaryDirectory
from urllib.parse import urlencode
from urllib.request import urlopen
from zipfile import ZipFile, BadZipFile

from bed_tiles import DATA, RELIEF, ROOT, check, digest, json_data
from bgc_io import Cast
from bgc_profiles import reference
from verify_bgc import GSW_FILES, build_reference, stage
from verify_science import GDAC, GSW, PINS

PINS_PATH = Path(__file__).resolve().parents[1] / "docs/etopo1-pins.csv"
COAST = {
    "110m": "664449b39070027e882abb295974d182afec18ca21107273d17e9e8bf6f64817",
    "50m": "640f805509b822f57f4840a2e18d9ff2412cf1cf6976124701c2789436166fde",
}
ENDPOINT = ("https://gis.ngdc.noaa.gov/arcgis/rest/services/DEM_mosaics/"
            "ETOPO1_bedrock/ImageServer/getSamples")
TERRAIN = ROOT / "_build/js/release/build/cmd/terrain/terrain.js"


def inputs():
    with PINS_PATH.open(encoding="ascii", newline="") as source:
        pins = {item["file"]: item["elevations_sha256"] for item in csv.DictReader(source)}
    core = {Path(k).name: (GDAC[0] + k, v) for k, v in PINS.items() if k.endswith(".nc")}
    check(pins.keys() == core.keys() and len(core) == 9, "Expected the nine science profiles")
    files = dict(core)
    for catalog in ("profiles.json", "transects.json"):
        for item in json_data(DATA / catalog):
            path = item["path"]
            name = Path(path).name
            if name in {"D6902757_001.nc", "D6902771_001.nc", "D6904087_001.nc", "D5904679_001.nc"}:
                files[name] = (GDAC[0] + path, item["sha256"])
    check(len(files) == 13, "Incomplete Argo track endpoints")
    for scale, sha in COAST.items():
        name = f"ne_{scale}_coastline.zip"
        files[name] = (f"https://naturalearth.s3.amazonaws.com/{scale}_physical/{name}", sha)
    files.update({key: (GSW + key, PINS[key]) for key in GSW_FILES})
    return pins, files


def coordinates(cast):
    check(cast.text("POSITION_QC") == "1" and
          cast.text("VERTICAL_SAMPLING_SCHEME").partition(":")[0].strip() == "Primary sampling",
          "Expected primary sampling with position QC 1")
    x, y = cast.row("LONGITUDE")[0], cast.row("LATITUDE")[0]
    check(abs(x) <= 180 and abs(y) < 89.9, "Unexpected station location")
    return x, y


def verify_origins(cache):
    checked = set()
    for leg in json_data(DATA / "track-bed.json")["legs"]:
        for label, coord in (("from", "a"), ("to", "b")):
            wmo = leg[label]
            check(wmo.isascii() and wmo.isdigit() and len(wmo) == 7, "Invalid endpoint ID")
            original = Cast(cache / f"D{wmo}_001.nc")
            xy = coordinates(original)
            check(all(abs(a - b) < 1e-9 for a, b in zip(xy, leg[coord], strict=True)),
                  "Endpoint disagrees with first Argo profile")
            checked.add(wmo)
    check(len(checked) == 7, "Expected seven distinct origins")
    return len(checked)


def samples_query(lon, lat):
    # In these nine files the unique midpoint tie is 61.375 E.
    # The service returns the western grid point for that longitude.
    col, row = (round(60 * x) for x in (lon, lat))
    points = [[(col + dx) / 60, (row + dy) / 60] for dy in (-1, 0, 1) for dx in (-1, 0, 1)]
    points.append([lon, lat])
    return dict(geometryType="esriGeometryMultipoint",
                geometry=dict(points=points, spatialReference=dict(wkid=4326)),
                interpolation="RSP_NearestNeighbor", f="json")


def validate_samples(body, query, pin):
    samples = json.loads(body)["samples"]
    check(len(samples) == 10 and all(type(x["locationId"]) is int for x in samples)
          and sorted(x["locationId"] for x in samples) == list(range(10)),
          "Expected exactly nine cells and one station sample")
    elevations = []
    for row in sorted(samples, key=lambda x: x["locationId"]):
        coord = row["location"]
        x, y = query["geometry"]["points"][row["locationId"]]
        check(coord["spatialReference"]["wkid"] == 4326 and
              abs(x - coord["x"]) < 1e-9 and abs(y - coord["y"]) < 1e-9 and
              abs(row["resolution"] - 1 / 60) < 1e-12, "Wrong ETOPO1 location or resolution")
        value = float(row["value"])
        check(value.is_integer() and -12000 < value < 9000, "Missing or invalid ETOPO1 elevation")
        elevations.append(int(value))
    check(elevations[4] == elevations[9], "Station differs from nearest grid center")
    check(digest(struct.pack(">10i", *elevations)) == pin, "ETOPO1 elevation revision changed")
    return elevations


def obtain_samples(cache, name, query, pin, download):
    file = cache / (Path(name).stem + "-etopo1.json")
    if not file.exists() and download:
        params = dict(query, geometry=json.dumps(query["geometry"], separators=(",", ":")))
        with urlopen(ENDPOINT + "?" + urlencode(params), timeout=60) as response:
            check(response.url.startswith("https://"), "Insecure ETOPO1 redirect")
            body = response.read(65537)
        check(len(body) <= 65536, "Oversized ETOPO1 response")
        validate_samples(body, query, pin)
        with file.open("xb") as stream:
            stream.write(body)
    check(file.is_file() and file.stat().st_size <= 65536,
          f"Missing or oversized {file.name}. Supply the JSON or use --download.")
    return file, validate_samples(file.read_bytes(), query, pin)


def accepted_depths(cast, executable):
    lon, lat = coordinates(cast)
    observations, groups = [], []
    for g in range(cast.nprof):
        start = len(observations)
        mode = cast.text("DATA_MODE", g)
        time_qc, loc_qc = (int(cast.text(k, g)) for k in ("JULD_QC", "POSITION_QC"))
        scheme = cast.text("VERTICAL_SAMPLING_SCHEME", g).partition(":")[0].strip()
        row = dict(index=g, mode=mode, scheme=scheme, time_qc=time_qc, position_qc=loc_qc,
                   levels=0, deepest_m=None)
        groups.append(row)
        if mode != "D":
            row["status"] = "excluded_mode"
            continue
        if time_qc not in (1, 8) or loc_qc != 1 or not abs(cast.row("JULD", g)[0]) < 99999:
            row["status"] = "excluded_location_time"
            continue
        check((lon, lat) == (cast.row("LONGITUDE", g)[0], cast.row("LATITUDE", g)[0]),
              "Secondary profile moved")
        fields = [cast.series(k + "_ADJUSTED" + suffix, g)
                  for k in ("PRES", "TEMP", "PSAL") for suffix in ("", "_QC", "_ERROR")]
        for p, pq, pe, t, tq, te, s, sq, se in zip(*fields, strict=True):
            if (pq == tq == sq == "1" and all(0 <= v < 99999 for v in (pe, te, se))
                    and 0 <= p <= 10000 and -2.5 <= t <= 40 and 2 <= s <= 41):
                check(len(observations) == start or p > observations[-1][0], "Non-increasing pressure")
                observations.append((p, lat))
        row["levels"] = len(observations) - start
        row["status"] = "included" if row["levels"] else "no_eligible_data"
    levels = [r[0] for r in reference(executable, observations)]
    end = 0
    for row in groups:
        end += row["levels"]
        if row["levels"]:
            row["deepest_m"] = levels[end - 1]
    return levels, groups


def unit(lon, lat):
    x, y = map(math.radians, (lon, lat))
    return (math.cos(y) * math.cos(x), math.cos(y) * math.sin(x), math.sin(y))


def dot(a, b):
    return a[0] * b[0] + a[1] * b[1] + a[2] * b[2]


def arc_segment(a, b):
    # u is the forward tangent at a in the great-circle plane.
    cosine = dot(a, b)
    tangent = tuple(b[i] - cosine * a[i] for i in range(3))
    sine = math.hypot(*tangent)
    check(sine > 1e-14, "Unexpected zero or antipodal segment")
    return a, b, tuple(q / sine for q in tangent), math.atan2(sine, cosine)


def coastline(cache, work, scale):
    key = f"ne_{scale}_coastline"
    with ZipFile(cache / (key + ".zip")) as archive:
        check(archive.read(key + ".VERSION.txt").strip() == b"4.1.0", "Unexpected coastline version")
        check(b"GCS_WGS_1984" in archive.read(key + ".prj"), "Expected WGS84 longitude/latitude")
        info = archive.getinfo(key + ".shp")
        check(info.file_size <= 2 * 1024**2, "Unexpected coastline size")
        raw = archive.read(info)
    shape = work / (key + ".shp")
    shape.write_bytes(raw)
    check(struct.unpack_from(">I", raw)[0] == 9994 and
          struct.unpack_from(">I", raw, 24)[0] * 2 == len(raw) and
          struct.unpack_from("<II", raw, 28) == (1000, 3), "Expected PolyLine shape")
    pos, segments = 100, []
    while pos < len(raw):
        length = struct.unpack_from(">I", raw, pos + 4)[0] * 2
        pos += 8
        check(struct.unpack_from("<I", raw, pos)[0] == 3, "Non-polyline record")
        n, count = struct.unpack_from("<II", raw, pos + 36)
        check(0 < n <= count and length == 44 + n * 4 + count * 16, "Bad line length")
        cuts = (*struct.unpack_from(f"<{n}I", raw, pos + 44), count)
        check(cuts[0] == 0, "Missing first polyline")
        points = [unit(*xy) for xy in struct.iter_unpack("<dd", raw[pos + 44 + n * 4:pos + length])]
        for j in range(n):
            a, b = cuts[j], cuts[j + 1]
            check(a + 1 < b <= count, "Invalid part boundary")
            segments.extend(arc_segment(points[k], points[k + 1]) for k in range(a, b - 1))
        pos += length
    check(pos == len(raw), "Incomplete shapefile")
    return shape, segments


def separation_km(a, b):
    return 12742 * math.asin(min(1, math.dist(a, b) / 2))


def nearest_point(q, segment):
    a, b, tangent, length = segment
    angle = math.atan2(dot(q, tangent), dot(q, a))
    if 0 < angle < length:
        c, s = math.cos(angle), math.sin(angle)
        return tuple(c * u + s * v for u, v in zip(a, tangent))
    return a if dot(q, a) > dot(q, b) else b


def check_coast(lon, lat, segments, output):
    q = unit(lon, lat)
    # Maximize q.u along each closed arc. Compare by chord length to retain
    # precision near a vertex and allow either adjacent segment at a tie.
    target = min((nearest_point(q, arc) for arc in segments), key=lambda u: math.dist(q, u))
    distance = separation_km(q, target)
    i = output["segment"]
    check(output["segments"] == len(segments) and type(i) is int and 0 <= i < len(segments),
          "Wrong coast segment count or index")
    check(abs(output["lon"]) <= 180 and abs(output["lat"]) <= 90, "Invalid coastline point")
    reported = unit(output["lon"], output["lat"])
    point_error = max(separation_km(reported, target),
                      separation_km(reported, nearest_point(q, segments[i])))
    err = abs(distance - output["distance_km"])
    check(err < 1e-6 and point_error < 1e-6, "Coastline distance or point mismatch")
    return distance, err, point_error


def compare(actual, expected, label="terrain"):
    if isinstance(expected, dict):
        check(isinstance(actual, dict), f"Expected object at {label}")
        for key, value in expected.items():
            compare(actual[key], value, f"{label}.{key}")
    elif isinstance(expected, list):
        check(isinstance(actual, list) and len(actual) == len(expected), f"Wrong size at {label}")
        for i, item in enumerate(expected):
            compare(actual[i], item, f"{label}[{i}]")
    elif type(expected) in (int, float):
        tolerance = 1e-7 if label.endswith("_m") else 1e-9
        check(type(actual) in (int, float) and abs(actual - expected) < tolerance,
              f"Numeric mismatch at {label}")
    else:
        check(actual == expected, f"Mismatch at {label}")


def patch(elevations, deepest):
    check(len(elevations) == 10 and max(elevations) < 0, "Expected nine wet cells plus station")
    lo, hi = -max(elevations[:9]), -min(elevations[:9])
    margin = None if deepest is None else lo - deepest
    status = "no_valid_profile" if margin is None else "above_all_nine" if margin > 0 else "check"
    return dict(status=status, wet_cells=9, nearest_m=-elevations[4], min_m=lo, max_m=hi,
                margin_m=margin)


def run_terrain(cast_file, shp, samples, reject=False):
    proc = subprocess.run(["node", TERRAIN, cast_file, f"--coast={shp}", f"--etopo={samples}"],
                          capture_output=True, timeout=45)
    if reject:
        check(proc.returncode == 2 and b"ETOPO1" in proc.stderr, "CLI accepted incorrect ETOPO1 data")
        return None
    check(proc.returncode == 0, f"Terrain command failed for {cast_file.name}")
    return json.loads(proc.stdout)


def station_depths():
    meta = json_data(RELIEF / "sites.json")
    raw = (RELIEF / "depth.f32").read_bytes()
    check(digest(raw) == meta["sha256"], "Changed ETOPO 2022 station grid")
    values, cursor = {}, 0
    for key, item in meta["sites"].items():
        size = item["w"] * item["h"]
        values[key] = (item["lon"], item["lat"], struct.unpack_from("<f", raw, 4 * (cursor + size // 2))[0])
        cursor += size
    check(len(raw) == 4 * cursor, "Wrong length of station grids")
    return values


def verify_context(cache, pins, work, download):
    check(TERRAIN.is_file(), "Build cmd/terrain for JS release first")
    exe = build_reference(cache, work)
    coasts = {k: coastline(cache, work, k) for k in COAST}
    check([len(arcs) for _, arcs in coasts.values()] == [4994, 58987], "Unexpected coast segment count")
    files = {key: Cast(cache / key) for key in pins}
    queries = {key: samples_query(*coordinates(cast)) for key, cast in files.items()}

    def load(key):
        return key, obtain_samples(cache, key, queries[key], pins[key], download)

    with ThreadPoolExecutor(max_workers=2) as pool:
        samples = dict(pool.map(load, pins))
    states, issues = Counter(), []
    scales = {k: dict(segments=len(arcs), max_error_km=0, max_point_error_km=0)
              for k, (_, arcs) in coasts.items()}
    local = station_depths()
    differences, model_deltas = [], []
    nlevels = nprofiles = negatives = 0
    for key, cast in files.items():
        x, y = coordinates(cast)
        source, heights = samples[key]
        depths, rows = accepted_depths(cast, exe)
        deepest = max(depths, default=None)
        grid = patch(heights, deepest)
        station = f"{cast.wmo}/{cast.cycle}"
        if station in local:
            u, v, z = local[station]
            check(abs(u - x) < 1e-9 and abs(v - y) < 1e-9, "Grid and Argo coordinates differ")
            model_deltas.append(dict(file=key, etopo2022_m=z, etopo1_m=grid["nearest_m"],
                                     difference_m=z - grid["nearest_m"]))
        expect = dict(kind="terrain", wmo=cast.wmo, direction=cast.direction, cycle=cast.cycle,
                      position_qc=1, lon=x, lat=y, levels=len(depths), deepest_m=deepest,
                      profiles=rows, etopo1=grid, etopo1_request=queries[key])
        distances = {}
        for scale, (shape, arcs) in coasts.items():
            result = run_terrain(cache / key, shape, source)
            compare(result, expect)
            km, err, miss = check_coast(x, y, arcs, result["coast"])
            metrics = scales[scale]
            metrics["max_error_km"] = max(metrics["max_error_km"], err)
            metrics["max_point_error_km"] = max(metrics["max_point_error_km"], miss)
            distances[scale] = km
        delta = abs(distances["110m"] - distances["50m"])
        differences.append(dict(file=key, distance_km=distances, delta_km=delta))
        states[grid["status"]] += 1
        nlevels += len(depths)
        nprofiles += len(rows)
        if grid["status"] != "above_all_nine":
            review = dict(file=key, deepest_m=deepest, **grid)
            if station in local and deepest is not None:
                review["etopo2022_m"] = local[station][2]
                review["etopo2022_margin_m"] = local[station][2] - deepest
            issues.append(review)
        if x == 61.375:
            # Synthetic negative. Replacing only the station's sampled value with
            # the eastern neighbor must fail despite the matching geometry.
            altered = json_data(source)
            records = {s["locationId"]: s for s in altered["samples"]}
            check(heights[4] == -4488 and heights[5] == -4450, "Midpoint control changed")
            records[9]["value"] = records[5]["value"]
            bad = work / "inconsistent-station.json"
            bad.write_text(json.dumps(altered), encoding="ascii")
            run_terrain(cache / key, coasts["110m"][0], bad, reject=True)
            negatives += 1
    check(nlevels == 1734 and nprofiles == 14 and negatives == 1, "Changed Argo case counts")
    check(states == {"above_all_nine": 7, "check": 1, "no_valid_profile": 1}, "Changed patch outcomes")
    check(len(model_deltas) == 8, "Wrong overlap across terrain products")
    return dict(argo_files=len(files), profiles=nprofiles, levels=nlevels,
                stations=len(files), source_samples=len(files) * 10, outcomes=states,
                review=issues, coast=scales, largest_scale_difference=max(differences, key=lambda e: e["delta_km"]),
                colocated_centers=len(model_deltas),
                largest_model_difference=max(model_deltas, key=lambda e: abs(e["difference_m"])),
                rejected_counterexamples=negatives)


def earth_texture(path):
    from PIL import Image

    check(path.is_file() and path.stat().st_size <= 25000000, "Expected the reduced ETOPO1 export")
    with Image.open(path) as im:
        tags = im.tag_v2
        check(im.mode == "I" and im.size == (4096, 2048) and tags[258] == (16,) and tags[339] == (2,),
              "Expected 4096 x 2048 signed integer ETOPO1")
        check(tags[33550] == (360 / 4096, 180 / 2048, 0) and tags[33922] == (0, 0, 0, -180, 90, 0),
              "Wrong ETOPO1 registration")
        keys = dict((k, val) for k, loc, n, val in zip(*[iter(tags[34735][4:])] * 4, strict=True)
                    if loc == 0 and n == 1)
        check(keys[2048] == 4326 and keys[1025] == 1, "Expected a WGS84 area raster")
        ints = array("i")
        ints.frombytes(im.tobytes())
    values = array("h", ints)
    check(len(values) == 4096 * 2048 and (min(values), max(values)) == (-10513, 6761),
          "ETOPO1 extent or range changed")
    if sys.byteorder == "big":
        values.byteswap()
    sha = digest(values.tobytes())
    if sys.byteorder == "big":
        values.byteswap()
    check(sha == "6704bd21ac9e2520259c766e66d95030779a05327ca3a0e45015595700fae394",
          "Different signed ETOPO1 raster")
    # Compare every texture byte, not the gzip headers.
    with gzip.open(DATA / "earth.gz", "rb") as src:
        packed = src.read(len(values) + 1)
    table = bytes(160 + min(95, int(math.sqrt(h) * 1.14)) if h >= 0 else
                  159 - min(159, int(-h * 0.0205)) for h in range(-10513, 6762))
    check(packed == bytes(table[h + 10513] for h in values), "Global texture encoding mismatch")
    return dict(samples=len(values), min_m=min(values), max_m=max(values), signed_i16le_sha256=sha,
                texture_sha256=digest(packed))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--cache", type=Path, default=ROOT / "_build/terrain-context")
    parser.add_argument("--download", action="store_true", help="Fetch missing pinned public inputs")
    parser.add_argument("--earth-tif", type=Path, help="Also check the reduced ETOPO1 export with Pillow")
    args = parser.parse_args()
    cache = args.cache.resolve()
    pins, files = inputs()
    stage(cache, files, args.download)
    result = dict(track_origins=verify_origins(cache))
    with TemporaryDirectory(dir=cache) as tmp:
        result["context"] = verify_context(cache, pins, Path(tmp), args.download)
    if args.earth_tif:
        result["global_texture"] = earth_texture(args.earth_tif)
    print(json.dumps(result, indent=2, allow_nan=False))


if __name__ == "__main__":
    try:
        main()
    except (ValueError, OSError, KeyError, IndexError, TypeError, OverflowError,
            ImportError, struct.error, BadZipFile, subprocess.SubprocessError, zlib.error) as exc:
        reason = "I/O error. Check the cache, source and runtime." if isinstance(exc, OSError) else str(exc)
        print("Terrain verification failed:", reason, file=sys.stderr)
        sys.exit(1)
