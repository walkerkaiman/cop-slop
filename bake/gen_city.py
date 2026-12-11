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

    # buildings: beach-town FRONTAGE lots (30A layout). Each block gets a row
    # of square lots along all four street edges (setback from the curb, side
    # yards between neighbours) plus one interior lot when the courtyard is
    # big enough. Lots are sized to real houses/shops (--lot-min/--lot-max):
    # the loader places real-scale buildings (scale ~1.0) centred in the lot,
    # so the lot is the building + its yard, never a 45 m slab.
    buildings = []
    lot_lo, lot_hi = args.lot_min, args.lot_max
    setback, gap_lo, gap_hi = args.setback, args.gap_min, args.gap_max

    def lot(lx0, lz0, side, yaw):
        # yaw (deg): turns the model's -Z front toward this lot's street —
        # north row 0, south 180, west 90, east 270 (loader reads "yaw")
        h = round(rng.uniform(args.h_min, args.h_max), 1)
        ring = [[round(lx0, 1), round(lz0, 1)], [round(lx0 + side, 1), round(lz0, 1)],
                [round(lx0 + side, 1), round(lz0 + side, 1)], [round(lx0, 1), round(lz0 + side, 1)]]
        buildings.append({"ring": ring, "base": 0.0, "height": h, "yaw": yaw})

    # lot sizes from the real building set when a manifest pool is given:
    # draw a type by its "weight", size the lot so that type fills
    # --lot-fill of it (same rule as city_loader LOT_FILL) + a little slack
    pool = []
    if args.pool and os.path.exists(args.manifest):
        with open(args.manifest) as f:
            for v in json.load(f)["assets"].values():
                if v.get("pool") == args.pool and v.get("size"):
                    pool.append((max(v["size"][0], v["size"][2]), float(v.get("weight", 1.0))))
    if pool:
        print(f"[gen] lots sized from pool '{args.pool}': {len(pool)} types")

    def lot_side():
        if not pool:
            return rng.uniform(lot_lo, lot_hi)
        side = rng.choices([p[0] for p in pool], [p[1] for p in pool])[0]
        return side / args.lot_fill * rng.uniform(1.0, 1.1)

    def row(a0, a1, place):
        """Pack lots along [a0, a1]; place(a, side) emits one. Returns the
        deepest side used (so the cross rows know where to start)."""
        a, deepest = a0, 0.0
        while True:
            side = lot_side()
            if a + side > a1:
                break
            if rng.random() > args.vacancy:
                place(a, side)
                deepest = max(deepest, side)
            a += side + rng.uniform(gap_lo, gap_hi)
        return deepest

    for i in range(n - 1):
        for j in range(n - 1):
            x0, x1 = j * av + setback, (j + 1) * av - setback
            z0, z1 = i * st + setback, (i + 1) * st - setback
            if x1 - x0 < lot_lo or z1 - z0 < lot_lo:
                continue
            if rng.random() < 0.03:
                continue  # rare empty block / park
            # north + south rows span the full block width
            dn = row(x0, x1, lambda a, s: lot(a, z0, s, 0))
            ds = row(x0, x1, lambda a, s: lot(a, z1 - s, s, 180))
            # east + west rows fill between them
            za, zb = z0 + max(dn, ds) + gap_lo, z1 - max(dn, ds) - gap_lo
            dw = row(za, zb, lambda a, s: lot(x0, a, s, 90))
            de = row(za, zb, lambda a, s: lot(x1 - s, a, s, 270))
            # interior courtyard lot
            ix0, ix1 = x0 + dw + gap_lo, x1 - de - gap_lo
            if ix1 - ix0 >= lot_lo and zb - za >= lot_lo:
                side = min(lot_side(), ix1 - ix0, zb - za)
                lot((ix0 + ix1 - side) / 2, (za + zb - side) / 2, side,
                    rng.choice((0, 90, 180, 270)))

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
    # beach-town lots (see the buildings section): square lot side range,
    # curb setback, side-yard gap range, vacancy fraction, ring heights
    p.add_argument("--lot-min", type=float, default=15.0)
    p.add_argument("--lot-max", type=float, default=24.0)
    p.add_argument("--setback", type=float, default=7.5)
    p.add_argument("--gap-min", type=float, default=1.5)
    p.add_argument("--gap-max", type=float, default=4.0)
    p.add_argument("--vacancy", type=float, default=0.08)
    p.add_argument("--h-min", type=float, default=6.0)
    p.add_argument("--h-max", type=float, default=14.0)
    p.add_argument("--pool", default="30a", help="manifest building pool to size lots from ('' = uniform range)")
    p.add_argument("--manifest", default="assets/models/manifest.json")
    p.add_argument("--lot-fill", type=float, default=0.86, help="keep == city_loader LOT_FILL")
    a = p.parse_args()
    gen(a)
