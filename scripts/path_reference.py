"""Independent planar ray integration for the fixed Tethys survey examples.

Integrate in physical path length, in a Cartesian frame tangent to the launch
point. The product instead advances by increasing surface range. This small
reference covers forward paths without grazing contacts in the eight cases.
"""
from bisect import bisect_left, bisect_right
from math import atan2, cos, hypot, radians, sin

from verify_science import require

R = 6371000.


def polar(point):
    x, y = point[:2]
    # Stable depth even very close to the reference surface.
    return R * atan2(x, R - y), ((2 * R - y) * y - x * x) / (R + hypot(x, R - y))


def cartesian(s, z, angle, time):
    theta = s / R
    return (R - z) * sin(theta), z + 2 * (R - z) * sin(theta / 2) ** 2, angle, time


def segment(column, z, descending):
    # Select the outgoing side of a knot. A rejected layer splits the column.
    find = bisect_right if descending else bisect_left
    k = find(column, z, key=lambda p: p["z"])
    if not 0 < k < len(column):
        return "coverage"
    a, b = column[k - 1:k + 1]
    dz = b["z"] - a["z"]
    if b["gap"] or a["level"] + 1 != b["level"] or dz > 100:
        return "gap"
    return a["z"], b["z"], a["c"], (b["c"] - a["c"]) / dz


def ray_rhs(left, right, start, end):
    def velocity(state):
        s, z = polar(state)
        a = state[2]
        q = a - s / R
        u = (s - start) / (end - start)
        c0 = left[2] + (z - left[0]) * left[3]
        c1 = right[2] + (z - right[0]) * right[3]
        speed = c0 + u * (c1 - c0)
        vertical = left[3] + u * (right[3] - left[3])
        horizontal = (c1 - c0) / ((end - start) * (1 - z / R))
        bend = (horizontal * sin(q) - vertical * cos(q)) / speed
        return cos(a), sin(a), bend, 1 / speed
    return velocity


def advance(state, rhs, step):
    def offset(k, h):
        return tuple(v + h * dv for v, dv in zip(state, k))
    a = rhs(state)
    b = rhs(offset(a, step / 2))
    c = rhs(offset(b, step / 2))
    d = rhs(offset(c, step))
    return tuple(v + step * (w + 2 * (x + y) + z) / 6 for v, w, x, y, z in zip(state, a, b, c, d))


def solve(route, launch, uniform, step, targets):
    casts, bed = route["casts"], route["bed"]
    if uniform and route["slope"]:
        bed = [[0, bed[0][1]], [launch["range"], bed[0][1]]]
    s, z, length = 0., float(launch["source"]), 0.
    point = cartesian(s, z, radians(launch["angle"]), 0.)
    events, checkpoints = [], []
    stops = [*targets, launch["range"]]
    leg = floor = 1

    def result(code):
        return dict(stop=code, x_m=s, z_m=z, time_s=point[3], length_m=length,
                    events=events, checkpoints=checkpoints)

    for _ in range(250000):
        if s == launch["range"]:
            return result("range")
        while s >= casts[leg]["x"]:
            leg += 1
        while s >= bed[floor][0]:
            floor += 1
        a, b = casts[leg - 1], casts[leg]
        down = point[2] >= s / R
        if uniform:
            left = right = segment(casts[0]["rows"], z, down)
        else:
            left, right = (segment(c["rows"], z, down) for c in (a, b))
        if isinstance(left, str) or isinstance(right, str):
            return result("coverage" if "coverage" in (left, right) else "gap")
        top, base = max(left[0], right[0]), min(left[1], right[1])
        (u, d0), (v, d1) = bed[floor - 1:floor + 1]
        slope = (d1 - d0) / (v - u)
        horizon = min(stops[len(checkpoints)], b["x"], v)
        rhs = ray_rhs(left, right, a["x"], b["x"])

        def violations(p):
            r, h = polar(p)
            return r - horizon, top - h, h - base, h - d0 - (r - u) * slope

        ds = step
        nxt = advance(point, rhs, ds)
        edge = None
        if max(violations(nxt)) >= 0:
            # Bracket the first boundary reached in this cell, then restart
            # with a fresh local interpolant and a reflected tangent if needed.
            lo, hi = 0., ds
            for _ in range(42):
                mid = (lo + hi) / 2
                if max(violations(advance(point, rhs, mid))) >= 0:
                    hi = mid
                else:
                    lo = mid
            ds = (lo + hi) / 2
            nxt = advance(point, rhs, ds)
            gaps = violations(nxt)
            edge = gaps.index(max(gaps))
        old = s
        s, z = polar(nxt)
        angle, time = nxt[2:]
        if edge == 0:
            s = horizon
        elif edge == 1:
            z = top
        elif edge == 2:
            z = base
        elif edge == 3:
            z = d0 + (s - u) * slope
            # Reflect the global Cartesian direction in the bed tangent.
            phi = s / R + atan2(slope, 1 - z / R)
            tx, ty = cos(phi), sin(phi)
            parallel = tx * cos(angle) + ty * sin(angle)
            angle = atan2(2 * parallel * ty - sin(angle), 2 * parallel * tx - cos(angle))
            events.append(dict(kind="bottom", x=s, z=z, time=time))
        require(s > old, f"Non-forward reference path at {s}")
        if s == stops[len(checkpoints)] and s < launch["range"]:
            checkpoints.append([s, z, time])
        length += ds
        point = nxt if edge is None else cartesian(s, z, angle, time)
    raise ValueError("Reference path exceeded the iteration limit")
