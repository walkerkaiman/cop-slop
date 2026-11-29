#!/usr/bin/env python3
"""Cop Slop synthetic city generator: procedural drivable city, no OSM needed.

Usage: python3 bake/gen_city.py --out data/cities/synth [--blocks N] [--seed S]

Emits the same 4 files bake.py produces (roads.json, buildings.json,
road_graph.json, meta.json) so CityLoader/road_graph/police_director work
unchanged. Manhattan grid: E-W streets every 100 m, N-S avenues every 140 m;
central avenues primary, inner streets secondary/residential, edge ring
motorway. Blocks get 1-6 buildings each (downtown falloff), heights 6-80 m.
"""
import argparse, json, math, os, random

LEVEL_H = 4.5

# same width/speed tables as bake.py (m, mph)
ROAD_W = {
    "motorway": 12.0, "motorway_link": 7.0,
    "trunk": 10.0, "trunk_link": 6.0,
    "primary": 9.0, "secondary": 8.0, "tertiary": 7.0,
    "unclassified": 6.5, "residential": 6.5, "living_street": 5.0,
    "service": 5.0,
}
DEF_SPEED_MPH = {
    "motorway": 70, "motorway_link": 50, "trunk": 60, "trunk_link": 40,
    "primary": 45, "secondary": 35, "tertiary": 30, "unclassified": 30,
    "residential": 25, "living_street": 15, "service": 20,
}
MPH = 0.44704  # mph -> m/s


def nkey(x: float, z: float, layer: int = 0) -> str:
    return f"({round(x * 10)}, {round(z * 10)}, {layer})"


def gen(args):
    rng = random.Random(args.seed)
    n = args.blocks  # grid of (n+1) x (n+1) junctions
    st = args.street  # E-W street spacing (m)
    av = args.avenue  # N-S avenue spacing (m)
    W = (n - 1) * av  # city width in x
    H = (n - 1) * st  # city depth in z

    nodes: dict[str, list[float]] = {}
    edges: list = []
    roads: list[dict] = []
    segs = []  # (ka, kb, cls, ax, az, bx, bz)

    def add_node(x, z):
        k = nkey(x, z)
        if k not in nodes:
            nodes[k] = [round(x, 1), round(z, 1), 0.0]
        return k

    # classify: middle avenue/street primary, next ring secondary, rest mix
    mid = n // 2

    def ew_cls(i: int) -> str:
        if i == mid:
            return "primary"
        if abs(i - mid) == 1:
            return "secondary"
        if i == 0 or i == n - 1:
            return "trunk"
        return rng.choice(["residential", "tertiary", "residential"])

    def ns_cls(j: int) -> str:
        if j == mid:
            return "primary"
        if abs(j - mid) == 1:
            return "secondary"
        if j == 0 or j == n - 1:
            return "trunk"
        return rng.choice(["residential", "tertiary", "residential"])

    # grid junctions: x = j*av, z = i*st
    for i in range(n):
        for j in range(n):
            add_node(j * av, i * st)

    def add_seg(ax, az, bx, bz, cls):
        ka = add_node(ax, az)
        kb = add_node(bx, bz)
        ln = math.hypot(bx - ax, bz - az)
        segs.append((ka, kb, cls, ax, az, bx, bz))
        edges.append([[ka, kb], {
            "cls": cls, "len": round(ln, 1),
            "speed_ms": round(DEF_SPEED_MPH[cls] * MPH, 1),
            "z": 0.0, "one_way": False,
        }])

    for i in range(n):  # E-W streets
        cls = ew_cls(i)
        for j in range(n - 1):
            add_seg(j * av, i * st, (j + 1) * av, i * st, cls)
    for j in range(n):  # N-S avenues
        cls = ns_cls(j)
        for i in range(n - 1):
            add_seg(j * av, i * st, j * av, (i + 1) * st, cls)

    # motorway ring outside the grid (4 corners, layer 0)
    ring = [(-120.0, -120.0), (W + 120.0, -120.0),
            (W + 120.0, H + 120.0), (-120.0, H + 120.0)]
    for c in range(4):
        ax, az = ring[c]
        bx, bz = ring[(c + 1) % 4]
        add_seg(ax, az, bx, bz, "motorway")
        # link from ring corner area into nearest grid junction
        gx = min(max(round(ax / av), 0), n - 1) * av
        gz = min(max(round(az / st), 0), n - 1) * st
        add_seg(ax, az, gx, gz, "motorway_link")

    # roads.json ribbons (visual): one per segment, pts with tiny y=0.06
    for ka, kb, cls, ax, az, bx, bz in segs:
        w = ROAD_W[cls]
        roads.append({"cls": cls, "width": w,
                      "pts": [[round(ax, 2), 0.06, round(az, 2)],
                              [round((ax + bx) / 2, 2), 0.06, round((az + bz) / 2, 2)],
                              [round(bx, 2), 0.06, round(bz, 2)]]})

    # buildings: per block, subdivide into 2-6 lots with tight setbacks
    # (dense-city feel: big footprints, minimal gaps)
    buildings = []
    for i in range(n - 1):
        for j in range(n - 1):
            x0, x1 = j * av + 6.0, (j + 1) * av - 6.0
            z0, z1 = i * st + 6.0, (i + 1) * st - 6.0
            if x1 - x0 < 8 or z1 - z0 < 8:
                continue
            if rng.random() < 0.03:
                continue  # rare empty lot / park
            # downtown falloff: height by distance from center
            dcx = (x0 + x1) / 2 - W / 2
            dcz = (z0 + z1) / 2 - H / 2
            dc = math.hypot(dcx, dcz) / max(W, H, 1.0)
            lots = rng.randint(2, 6)
            for _ in range(lots):
                # SQUARE footprints: kit GLBs scale uniformly (sxz fits the
                # narrow axis), so any rectangular ring leaves an invisible
                # collision apron past the visible model. Square rings =>
                # collision == visible model exactly. Cap side at 45 m so
                # blocks keep drivable gaps between buildings.
                side = rng.uniform(14.0, min(45.0, x1 - x0, z1 - z0))
                lx0 = x0 + rng.uniform(1.0, max(1.0, x1 - x0 - side - 1.0))
                lz0 = z0 + rng.uniform(1.0, max(1.0, z1 - z0 - side - 1.0))
                lx1 = lx0 + side
                lz1 = lz0 + side
                if lx1 - lx0 < 6 or lz1 - lz0 < 6:
                    continue
                # kit tiles are cube-ish (footprint 2x2u, height 1.0-1.7u) and
                # the loader scales them UNIFORMLY to the footprint: the
                # visible model height is side * (hm/2) ~ 0.5-0.85 x side, and
                # the collision extrusion uses the ring height verbatim. Emit
                # heights in that same ratio band so model == collider (no
                # invisible collar above the roofline).
                ratio = rng.uniform(0.5, 0.85)
                h = round(side * ratio, 1)
                ring = [[round(lx0, 1), round(lz0, 1)], [round(lx1, 1), round(lz0, 1)],
                        [round(lx1, 1), round(lz1, 1)], [round(lx0, 1), round(lz1, 1)]]
                buildings.append({"ring": ring, "base": 0.0, "height": h})

    stats = {
        "ways_highway": len(roads), "roads_out": len(roads),
        "buildings": len(buildings),
        "graph_nodes": len(nodes), "graph_edges": len(edges),
        "elevated_ways": 0, "tunnel_ways": 0,
        "classes": {},
    }
    for _, _, cls, *_ in segs:
        stats["classes"][cls] = stats["classes"].get(cls, 0) + 1

    out = args.out
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "roads.json"), "w") as f:
        json.dump(roads, f)
    with open(os.path.join(out, "buildings.json"), "w") as f:
        json.dump(buildings, f)
    with open(os.path.join(out, "road_graph.json"), "w") as f:
        json.dump({"nodes": nodes, "edges": edges}, f)
    with open(os.path.join(out, "meta.json"), "w") as f:
        json.dump({"center": [0.0, 0.0], "projection": "synthetic",
                   "level_h": LEVEL_H, "stats": stats}, f, indent=1)
    print(f"[gen] roads={len(roads)} buildings={len(buildings)} "
          f"nodes={len(nodes)} edges={len(edges)} -> {out}")


if __name__ == "__main__":
    p = argparse.ArgumentParser()
    p.add_argument("--out", default="data/cities/synth")
    p.add_argument("--blocks", type=int, default=16)
    p.add_argument("--street", type=float, default=80.0)
    p.add_argument("--avenue", type=float, default=100.0)
    p.add_argument("--seed", type=int, default=7)
    a = p.parse_args()
    gen(a)
