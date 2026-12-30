"""Rebuild published acoustic tracks and check optional multiscale station grids."""

import argparse
from array import array
from collections import Counter
from concurrent.futures import ThreadPoolExecutor
import gzip
import json
import math
from pathlib import Path
import struct
import subprocess
import sys
import zlib

from bed_tiles import DATA, RELIEF, ROOT, PART, Surface, byte_counts, check, digest, json_data

RADIUS_KM = 6371
MAX_SPACING_KM = 0.45
LEGS = (("6902746", "6902757"), ("6902757", "6902771"),
        ("6904086", "6904087"), ("5904676", "5904679"))


class GreatCircle:
    """Solve the spherical inverse and direct problems using an initial bearing."""

    def __init__(self, a, b):
        lon, lat, other_lon, other_lat = map(math.radians, (*a, *b))
        delta = math.remainder(other_lon - lon, 2 * math.pi)
        h = math.sin((other_lat - lat) / 2)**2 + math.cos(lat) * math.cos(other_lat) * math.sin(delta / 2)**2
        check(0 < h < 1, "Need distinct, non-antipodal endpoints")
        self.angle = 2 * math.atan2(math.sqrt(h), math.sqrt(1 - h))
        self.bearing = math.atan2(math.sin(delta) * math.cos(other_lat),
                                  math.cos(lat) * math.sin(other_lat)
                                  - math.sin(lat) * math.cos(other_lat) * math.cos(delta))
        self.lon, self.lat = lon, lat
        self.km = RADIUS_KM * self.angle

    def point(self, fraction):
        angle = fraction * self.angle
        c, s = math.cos(angle), math.sin(angle)
        cp, sp = math.cos(self.lat), math.sin(self.lat)
        lat = math.asin(sp * c + cp * s * math.cos(self.bearing))
        lon = self.lon + math.atan2(math.sin(self.bearing) * s * cp, c - sp * math.sin(lat))
        return math.remainder(math.degrees(lon), 360.0), math.degrees(lat)


def line(depths, i, fraction):
    return depths[i] * (1 - fraction) + depths[i + 1] * fraction


def sensitivity(arc, dense, factor, coarse, stored):
    intervals = len(coarse) - 1
    check(len(dense) == intervals * factor + 1, "Wrong dense sampling count")
    differences = []
    unrounded = []
    for n, direct in enumerate(dense):
        i = min(n // factor, intervals - 1)
        t = (n - i * factor) / factor
        differences.append(direct - line(stored, i, t))
        unrounded.append(direct - line(coarse, i, t))
    j = max(range(len(dense)), key=lambda k: abs(differences[k]))
    fraction = j / (factor * intervals)
    return dict(points=len(dense), min_direct_m=min(dense), max_abs_m=abs(differences[j]),
                signed_at_max_m=differences[j], along_km=fraction * arc.km,
                position_lon_lat=arc.point(fraction), max_abs_unrounded_m=max(map(abs, unrounded)),
                rms_m=math.sqrt(math.fsum(d * d for d in differences) / len(dense)))


def check_tracks(surface):
    tracks = json_data(DATA / "track-bed.json")
    check(tuple((leg["from"], leg["to"]) for leg in tracks["legs"]) == LEGS, "Unexpected transects")
    reconstructed, results = [], []
    seams = Counter()
    for leg in tracks["legs"]:
        arc = GreatCircle(leg["a"], leg["b"])
        reverse = GreatCircle(leg["b"], leg["a"])
        steps = math.ceil(arc.km / MAX_SPACING_KM)
        stored = leg["depths"]
        check(abs(arc.km - leg["km"]) < 1e-8 and len(stored) == steps + 1,
              "Published length or interval count changed")
        check(all(type(x) in (int, float) and 0 < x < 12000 for x in stored), "Missing track sample")
        dense = [surface.depth(*arc.point(i / (steps * 32)), wet=True, seams=seams)
                 for i in range(steps * 32 + 1)]
        coarse = dense[::32]
        backwards = [surface.depth(*reverse.point(1 - j / steps), wet=True) for j in range(steps + 1)]
        rounding = max(abs(a - b) for a, b in zip(stored, coarse, strict=True))
        reversed_error = max(abs(a - b) for a, b in zip(backwards, coarse, strict=True))
        quantized = [round(x, 3) for x in coarse]
        check(rounding <= 0.00050001 and quantized == stored, "Track depth does not round to the public value")
        check(reversed_error < 1e-7, "Inconsistent forward and reverse sampling")
        reconstructed.append(dict(leg, km=arc.km, depths=quantized))
        result = dict(start=leg["from"], end=leg["to"], km=arc.km, nodes=steps + 1,
                      step_m=1000 * arc.km / steps, min_stored_m=min(stored),
                      max_node_error_m=rounding, max_reversed_error_m=reversed_error)
        result["x8"] = sensitivity(arc, dense[::4], 8, coarse, stored)
        result["x32"] = sensitivity(arc, dense, 32, coarse, stored)
        check(result["x32"]["max_abs_m"] >= result["x8"]["max_abs_m"], "Dense grids not nested")
        results.append(result)
    first, second = reconstructed[:2]
    check(first["b"] == second["a"] and first["depths"][-1] == second["depths"][0],
          "North Atlantic shared endpoint mismatch")
    usage = byte_counts(surface.touched)
    check(usage == dict(headers=4, compressed_blocks=13, bytes=868897), "Track coverage changed")
    check(sum(x["nodes"] for x in results) == 1535, "Track node count changed")
    report = dict(legs=results, inputs=usage, dense_seams=seams)
    return report, dict(tracks, legs=reconstructed)


def grid_point(lon, lat, east_km, north_km):
    """Rotate northward on the reference meridian, then turn east on the sphere."""
    alpha = east_km / RADIUS_KM
    phi = math.radians(lat) + north_km / RADIUS_KM
    x = math.cos(alpha) * math.cos(phi)
    y = math.sin(alpha)
    z = math.cos(alpha) * math.sin(phi)
    return (math.remainder(lon + math.degrees(math.atan2(y, x)), 360),
            math.degrees(math.atan2(z, math.hypot(x, y))))


def grid_file(surface, directory, regional, expected_sites, expected_count):
    info = json_data(directory / "sites.json")
    blob = (directory / ("depth.i16" if regional else "depth.f32")).read_bytes()
    check(digest(blob) == info["sha256"], "Published grid byte hash mismatch")
    cells = array("h" if regional else "f")
    cells.frombytes(blob)
    if sys.byteorder == "big":
        cells.byteswap()
    check(len(cells) == expected_count and len(info["sites"]) == expected_sites, "Grid counts changed")
    half_x, half_y = (96, 96) if regional else (26, 22.4)
    idx = 0
    worst = 0.0
    midpoints = alternative_ties = 0
    centers, examples, seams = {}, {}, Counter()
    for name, meta in info["sites"].items():
        w, h, lon, lat = (meta[k] for k in ("w", "h", "lon", "lat"))
        check(w > 1 and h > 1 and w % 2 and h % 2, "Expected odd grid dimensions")
        center = cells[idx + w * (h // 2) + w // 2]
        centers[name] = (lon, lat, center)
        for row in range(h):
            dy = half_y * (1 - 2 * row / (h - 1))
            for col in range(w):
                dx = half_x * (2 * col / (w - 1) - 1)
                x, y = grid_point(lon, lat, dx, dy)
                stored = cells[idx]
                idx += 1
                source = surface.depth(x, y, seams=seams)
                diff = abs(source - stored)
                half_step = 0.5 if regional else math.ldexp(1, math.frexp(abs(stored))[1] - 25)
                check(diff <= half_step + 1e-7, f"Grid mismatch {name}, row {row}, col {col}")
                nearest = round(source) if regional else struct.unpack("<f", struct.pack("<f", source))[0]
                at_half = abs(diff - half_step) < 1e-7
                if at_half:
                    midpoints += 1
                if stored != nearest:
                    check(at_half, "Grid value is not the nearest representation")
                    alternative_ties += 1
                worst = max(worst, diff)
                if name == "5903565/1" and row == h // 2 and abs(x) > 179.9:
                    # Explicitly check equivalent longitudes near the map wrap.
                    other = surface.depth(x + (360 if x < 0 else -360), y)
                    check(abs(other - source) < 1e-6, "Longitude wrap changed depth")
                    side = "west" if x < 0 else "east"
                    if side not in examples or abs(x) > abs(examples[side]["lon"]):
                        examples[side] = dict(lon=x, row=row, col=col, error_m=diff)
    check(idx == expected_count, "Grid payload not exhausted")
    if "5903565/1" in centers:
        check(len(examples) == 2, "Station grid does not straddle the date line")
        if not regional:
            check(seams["dateline"] > 0, "No local brackets across the date line")
        # Coarse nodes straddle the seam without necessarily lying within half a pixel.
        # Probe the seam itself at the station latitude in both longitude conventions.
        latitude = centers["5903565/1"][1]
        center = surface.depth(-180, latitude)
        sides = [surface.depth(x, latitude) for x in (180 - 1 / 480, -180 + 1 / 480)]
        err = abs(center - sum(sides) / 2)
        check(center == surface.depth(180, latitude) and err < 1e-6, "Wrong seam interpolation")
        examples["midpoint_error_m"] = err
    result = dict(sites=expected_sites, nodes=idx, max_abs_m=worst, seams=seams,
                  near_half_steps=midpoints, different_nearest_near_tie=alternative_ties,
                  negative_depths=sum(x < 0 for x in cells), zero_depths=cells.count(0))
    if examples:
        result["dateline_examples"] = examples
    return result, centers


def check_padding(surface, remaining):
    """Check that the extra source blocks intersect regional bounding rectangles."""
    details = []
    regions = json_data(RELIEF / "region/sites.json")["sites"]
    check(len(remaining) == 2, "Unexpected number of bounding-box ranges")
    for filename in sorted(remaining):
        tag, offset, size = PART.fullmatch(filename).groups()
        west = int(tag[4:]) * (-1 if tag[3] == "W" else 1)
        north = int(tag[1:3]) * (-1 if tag[0] == "S" else 1)
        index = surface.header(west, north).index((int(offset), int(size)))
        surface.tile(west, north, index)  # include byte-hash and decoded-size checks
        x0, y0 = (index % 15) * 256, (index // 15) * 256
        x1, y1 = min(x0 + 256, 3600), min(y0 + 256, 3600)
        hits = 0
        for key, meta in regions.items():
            # Filter by latitude only. A 192 km square reaches < 2° from its center.
            if not north - 17 <= meta["lat"] <= north + 2:
                continue
            cells = []
            for y in range(97):
                for x in range(97):
                    lon, lat = grid_point(meta["lon"], meta["lat"], x * 2 - 96, 96 - y * 2)
                    i = math.floor(math.remainder(lon - west, 360) * 240 - 0.5)
                    j = math.floor((north - lat) * 240 - 0.5)
                    cells.append((i, j))
            cols, rows = zip(*cells)
            dx = min(x1, max(cols) + 2) - max(x0, min(cols))
            dy = min(y1, max(rows) + 2) - max(y0, min(rows))
            if dx > 0 and dy > 0:
                check(not any(x0 - 1 <= i < x1 and y0 - 1 <= j < y1 for i, j in cells),
                      "An interpolation bracket used a block classified as padding")
                details.append(dict(site=key, file=tag, block=index, overlap_pixels=[dx, dy]))
                hits += 1
        check(hits, "Unused range has no overlap with a regional bounding box")
    return details


def check_grids(surface):
    grid_ranges = set()
    for path in ("files.json", "nearby-files.json", "region-files.json"):
        grid_ranges.update(json_data(RELIEF / path)["sha256"])
    if surface.download:
        # Fetch the 495 published grid ranges with bounded concurrency.

        def prepare(key):
            tag, offset, length = PART.fullmatch(key).groups()
            surface.part(tag, int(offset), int(length))

        with ThreadPoolExecutor(max_workers=2) as pool:
            list(pool.map(prepare, sorted(grid_ranges)))
        surface.touched.clear()  # count only blocks reached by the grid calculation
    built, base = grid_file(surface, RELIEF, False, 29, 245883)
    added, more = grid_file(surface, RELIEF / "nearby", False, 20, 300506)
    region, coarse = grid_file(surface, RELIEF / "region", True, 49, 461041)
    check(not base.keys() & more.keys() and (base.keys() | more.keys()) == coarse.keys(),
          "Station sets do not match")
    offsets = []
    for name, (lon, lat, depth) in (base | more).items():
        x, y, rounded = coarse[name]
        check((lon, lat) == (x, y), f"Grid centers differ for {name}")
        offsets.append(abs(depth - rounded))
    used = byte_counts(surface.touched)
    check(used == dict(headers=60, compressed_blocks=433, bytes=22739200),
          "Changed set of contributing grid blocks")
    corners = check_padding(surface, grid_ranges - surface.touched)
    counts = byte_counts(surface.touched)
    check(surface.touched == grid_ranges and
          counts == dict(headers=60, compressed_blocks=435, bytes=22847562),
          "Some published range hashes were not verified")
    return dict(built_in=built, nearby=added, region=region, inputs=counts,
                used_by_interpolation=used, bounding_box_only=corners,
                max_center_delta_m=max(offsets), shared_centers=len(offsets))


def coarse_depth(texture, lon, lat):
    """Independently interpolate the reduced texture for non-polar test routes."""
    x = ((lon + 180) % 360) * 4096 / 360 - 0.5
    y = (90 - lat) * 2048 / 180 - 0.5
    i, j = math.floor(x), math.floor(y)
    check(0 <= j < 2047, "Example needs north and south brackets")
    depths = []
    for row in (j, j + 1):
        for col in (i, i + 1):
            code = texture[row * 4096 + col % 4096]
            if code >= 159:
                return 0.0
            depths.append((159 - code) / 0.0205)
    return line([line(depths, 0, x - i), line(depths, 2, x - i)], 0, y - j)


def slope_depths(surface):
    meta = json_data(RELIEF / "sites.json")
    sites = meta["sites"]
    raw = (RELIEF / "depth.f32").read_bytes()
    check(digest(raw) == meta["sha256"], "Local slope grid bytes changed")
    start = 0
    for key, site in sites.items():
        w, h = site["w"], site["h"]
        if key == "6904086/1":
            break
        start += w * h
    check(key == "6904086/1" and w == 553 and h == 97, "Missing local slope grid")
    middle = struct.unpack_from(f"<{w}f", raw, 4 * (start + h // 2 * w))
    depths, direct = [], []
    for k in range(161):
        east = k / 8
        q = (26 + east) * (w - 1) / 52
        depths.append(line(middle, int(q), q % 1))
        point = grid_point(site["lon"], site["lat"], east, 0)
        direct.append(surface.depth(*point, wet=True))
    errors = [abs(a - b) for a, b in zip(depths, direct, strict=True)]
    return depths, dict(nodes=len(depths), start_m=depths[0], end_m=depths[-1],
                        min_local_m=min(depths), max_abs_to_source_m=max(errors),
                        at_km=errors.index(max(errors)) / 8)


def check_workbench(surface, rebuilt):
    """Exercise forward, reverse, joined, slope, date-line and coastal paths."""
    with gzip.open(DATA / "earth.gz", "rb") as source:
        texture = source.read(4096 * 2048 + 1)
    check(len(texture) == 4096 * 2048 and
          digest(texture) == "9dd0c7e22d22cb0e9d4919ef42c409c2d3dffbd347f2ed3efab738cb9ad63cb1",
          "Reduced ETOPO1 texture changed")
    cases, expected = [], []

    def add(points, legs):
        # A None value models a route without a published 15'' transect.
        sites, bed = [], []
        km = 0
        for i, (wmo, xy) in enumerate(points):
            if i:
                arc = GreatCircle(points[i - 1][1], xy)
                n = math.ceil(arc.km / MAX_SPACING_KM)
                depths = legs[i - 1]
                if depths is None:
                    depths = [coarse_depth(texture, *arc.point(k / n)) for k in range(n + 1)]
                if bed:
                    bed[-1][1] = min(bed[-1][1], depths[0])
                for j in range(int(bool(bed)), n + 1):
                    bed.append([1000 * (km + arc.km * j / n), depths[j]])
                km += arc.km
            sites.append(dict(wmo=wmo, lon=xy[0], lat=xy[1], distance_km=km,
                              leg_km=arc.km if i else 0))
        cases.append(dict(sites=sites, slope=False))
        expected.append((bed, [leg is None for leg in legs]))

    for leg in rebuilt["legs"]:
        a, b = (leg["from"], leg["a"]), (leg["to"], leg["b"])
        add([a, b], [leg["depths"]])
        add([b, a], [leg["depths"][::-1]])
    first, second, arctic, _ = rebuilt["legs"]
    a, b = (first["from"], first["a"]), (first["to"], first["b"])
    add([a, b, (second["to"], second["b"])], [first["depths"], second["depths"]])
    add([a, b, ("9999991", (-59.7, 22.1))], [first["depths"], None])
    add([("9999990", (179.9, 0)), ("9999991", (-179.9, 0))], [None])
    add([("9999990", (-123.5, 37.8)), ("9999991", (-122.2, 37.8))], [None])
    shore = [z for _, z in expected[-1][0]]
    check(min(shore) == 0 and max(shore) > 0, "Coastal case needs both water and stopped samples")
    add([(arctic["from"], (arctic["a"][0] + 0.03, arctic["a"][1])),
         (arctic["to"], (arctic["b"][0] + 0.03, arctic["b"][1]))], [None])
    slope, report = slope_depths(surface)
    cases.append(dict(sites=cases[4]["sites"], slope=True))
    expected.append(([[i * 125, d] for i, d in enumerate(slope)], [False]))
    script = Path(__file__).with_name("bed_workbench.mjs")
    run = subprocess.run(["node", script], input=json.dumps(cases).encode(), capture_output=True, timeout=45)
    check(run.returncode == 0, "Cannot run the workbench terrain adapter. Check the platform build.")
    output = json.loads(run.stdout)
    max_x = max_z = count = 0
    for index, (actual, (bed, coarse)) in enumerate(zip(output, expected, strict=True)):
        check(actual["coarse"] == coarse, f"Wrong source selection for route {index}")
        for (x, z), (u, v) in zip(actual["bed"], bed, strict=True):
            err_x, err_z = abs(x - u), abs(z - v)
            check(err_x < 1e-6 and err_z < 1e-6, f"Wrong bed for route {index}")
            max_x, max_z = max(max_x, err_x), max(max_z, err_z)
            count += 1
    return dict(routes=len(expected), nodes=count, max_along_error_m=max_x, max_depth_error_m=max_z,
                slope=report, combined_track_slope_inputs=byte_counts(surface.touched))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--cache", type=Path, default=ROOT / "_build/platform/relief/tiles")
    parser.add_argument("--download", action="store_true", help="Fetch missing NOAA ranges")
    parser.add_argument("--grids", action="store_true", help="Also check all 98 station grids")
    parser.add_argument("--workbench", action="store_true", help="Check workbench bed assembly with Node")
    parser.add_argument("--write-track", type=Path, help="Write a reconstructed track to a new file")
    args = parser.parse_args()
    surface = Surface(args.cache.resolve(), args.download)
    report, rebuilt = check_tracks(surface)
    answer = dict(tracks=report)
    if args.grids:
        answer["grids"] = check_grids(Surface(args.cache.resolve(), args.download))
    if args.workbench:
        answer["workbench"] = check_workbench(surface, rebuilt)
    if args.write_track:
        with args.write_track.open("x", encoding="utf-8", newline="\n") as out:
            json.dump(rebuilt, out, ensure_ascii=False, allow_nan=False, separators=(",", ":"))
            out.write("\n")
    print(json.dumps(answer, indent=2, allow_nan=False))


if __name__ == "__main__":
    try:
        main()
    except (ValueError, OSError, KeyError, IndexError, TypeError, zlib.error, struct.error,
            subprocess.SubprocessError) as exc:
        reason = "I/O error. Check the cache, NOAA endpoint and output path." if isinstance(exc, OSError) else str(exc)
        print("Bed verification failed:", reason, file=sys.stderr)
        sys.exit(1)
