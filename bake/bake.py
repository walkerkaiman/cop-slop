#!/usr/bin/env python3
"""Cop Slop city bake: Overpass JSON -> Godot-loadable city data.

Usage: python3 bake/bake.py --raw bake/raw/<city>.json --out data/cities/<city>

Outputs (into --out):
  roads.json      ribbons: {cls, width, pts:[[x,y,z],...]}   (Godot m; +x east, +z south)
  buildings.json  extrusions: {ring:[[x,z],...], base, height}
  road_graph.json A* graph: {nodes:{key:[x,z,y]}, edges:[[ka,kb],{cls,len,speed_ms,z,one_way}]}
  meta.json       center + stats

Design decision 4 (elevated bridges): explicit layer wins; bridge=yes => +1;
tunnel => -1; y = layer * LEVEL_H. Junctions are keyed spatially
(0.1 m grid + layer) — works with `out geom` (no node ids) and keeps
grade-separated crossings split.
"""
import argparse, json, math, os, re
from collections import Counter

LEVEL_H = 4.5  # meters per OSM layer

ROAD_W = {  # per-class ribbon width (m); classes absent are skipped
    "motorway": 12.0, "motorway_link": 7.0,
    "trunk": 10.0, "trunk_link": 6.0,
    "primary": 9.0, "secondary": 8.0, "tertiary": 7.0,
    "unclassified": 6.5, "residential": 6.5, "living_street": 5.0,
    "service": 5.0, "road": 6.5, "construction": 6.5,
}
DEF_SPEED_MPH = {
    "motorway": 70, "motorway_link": 50, "trunk": 60, "trunk_link": 40,
    "primary": 45, "secondary": 40, "tertiary": 35,
    "unclassified": 25, "residential": 25, "living_street": 10,
    "service": 15, "road": 30, "construction": 15,
}

def parse_maxspeed(tags, cls):
    raw = tags.get("maxspeed")
    if raw:
        m = re.search(r"(\d+)", str(raw))
        if m:
            mph = int(m.group(1))
            if "mph" not in str(raw) and mph > 100:  # km/h value
                mph = int(mph * 0.621371)
            return mph
    return DEF_SPEED_MPH.get(cls, 25)

def way_layer(t):
    if "layer" in t:
        try:
            return int(t["layer"])
        except ValueError:
            return 0
    if t.get("bridge") in ("yes", "viaduct", "moveable", "low"):
        return 1
    if t.get("tunnel"):
        return -1
    return 0

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--raw", required=True)
    ap.add_argument("--out", required=True)
    a = ap.parse_args()

    els = json.load(open(a.raw))["elements"]
    ways = [e for e in els if e["type"] == "way"]
    hw_ways = [w for w in ways if w.get("tags", {}).get("highway") in ROAD_W]
    bd_ways = [w for w in ways if "building" in w.get("tags", {}) and "highway" not in w.get("tags", {})]

    def coords(w):
        """[(lat, lon), ...] from `out geom` geometry or embedded node objects."""
        if "geometry" in w:
            return [(g["lat"], g["lon"]) for g in w["geometry"]]
        out = []
        for n in w.get("nodes", []):
            if isinstance(n, dict):
                out.append((n["lat"], n["lon"]))
        return out

    pts_all = [p for w in hw_ways for p in coords(w)]
    if not pts_all:
        raise SystemExit("no drivable highway vertices in raw file — did the fetch use `out geom`?")
    lat0 = sum(p[0] for p in pts_all) / len(pts_all)
    lon0 = sum(p[1] for p in pts_all) / len(pts_all)
    kx = 111320.0 * math.cos(math.radians(lat0))
    ky = 110540.0
    def project(lat, lon):
        return ((lon - lon0) * kx, -(lat - lat0) * ky)

    # ---- roads + spatial junction counting
    roads = []
    way_data = []          # (cls, tags, layer, xz, keys)
    node_count = Counter()
    for w in hw_ways:
        t = w["tags"]
        cls = t["highway"]
        L = way_layer(t)
        xz = [project(lat, lon) for (lat, lon) in coords(w)]
        if len(xz) < 2:
            continue
        keys = [(round(x * 10), round(z * 10), L) for (x, z) in xz]
        # run-dedupe keys (and matching xz) so shared vertices collapse
        d_xz, d_keys = [xz[0]], [keys[0]]
        for p, k in zip(xz[1:], keys[1:]):
            if k != d_keys[-1]:
                d_xz.append(p)
                d_keys.append(k)
        if len(d_keys) < 2:
            continue
        for k in set(d_keys):
            node_count[k] += 1
        roads.append({"cls": cls, "width": ROAD_W[cls],
                      "pts": [[round(x, 2), round(L * LEVEL_H + 0.06, 2), round(z, 2)]
                              for (x, z) in d_xz]})
        way_data.append((cls, t, L, d_xz, d_keys))

    # ---- graph: split each way at junction keys, dedupe undirected edges
    graph_nodes = {}
    edges = []
    edge_seen = set()
    for cls, t, L, xz, keys in way_data:
        speed = parse_maxspeed(t, cls) * 0.44704
        one_way = t.get("oneway") in ("yes", "true", "1") or cls.endswith("_link") or cls == "motorway"
        cuts = [i for i, k in enumerate(keys) if node_count[k] >= 2]
        if cuts and cuts[0] != 0:
            cuts.insert(0, 0)
        if cuts and cuts[-1] != len(keys) - 1:
            cuts.append(len(keys) - 1)
        if len(cuts) < 2:
            continue
        for i0, i1 in zip(cuts, cuts[1:]):
            if i0 == i1:
                continue
            ka, kb = keys[i0], keys[i1]
            if ka == kb:
                continue
            u = (ka, kb) if ka <= kb else (kb, ka)
            if u in edge_seen:
                continue
            edge_seen.add(u)
            xa, za = xz[i0]
            xb, zb = xz[i1]
            plen = math.hypot(xb - xa, zb - za)
            if plen < 1.0:
                continue
            edges.append([[str(ka), str(kb)], {
                "cls": cls, "len": round(plen, 1), "speed_ms": round(speed, 1),
                "z": L * LEVEL_H, "one_way": one_way}])
    for k, c in node_count.items():
        if c >= 2:
            graph_nodes[str(k)] = [round(k[0] / 10.0, 2), round(k[1] / 10.0, 2), k[2] * LEVEL_H]

    # ---- buildings
    buildings = []
    for w in bd_ways:
        t = w["tags"]
        ring = [[round(x, 1), round(z, 1)] for (x, z) in
                (project(lat, lon) for (lat, lon) in coords(w))]
        if len(ring) > 3 and ring[0] == ring[-1]:
            ring.pop()
        if len(ring) < 3:
            continue
        h = None
        if "height" in t:
            m = re.search(r"[\d.]+", t["height"])
            h = float(m.group(0)) if m else None
        if h is None and "building:levels" in t:
            m = re.search(r"\d+", t["building:levels"])
            h = float(m.group(0)) * 3.2 if m else None
        if h is None:
            h = 4.5 if t.get("building") in ("residential", "house", "apartments", "sem_detached") else 9.0
        h = max(3.0, min(h, 120.0))
        L = way_layer(t)
        base = L * LEVEL_H if L > 0 else 0.0
        buildings.append({"ring": ring, "base": base, "height": round(h, 1)})

    os.makedirs(a.out, exist_ok=True)
    stats = {
        "ways_highway": len(hw_ways), "roads_out": len(roads),
        "buildings": len(buildings), "graph_nodes": len(graph_nodes),
        "graph_edges": len(edges),
        "elevated_ways": sum(1 for w in hw_ways if way_layer(w["tags"]) > 0),
        "tunnel_ways": sum(1 for w in hw_ways if way_layer(w["tags"]) < 0),
        "classes": dict(Counter(w["tags"]["highway"] for w in hw_ways)),
    }
    json.dump(roads, open(f"{a.out}/roads.json", "w"), separators=(",", ":"))
    json.dump(buildings, open(f"{a.out}/buildings.json", "w"), separators=(",", ":"))
    json.dump({"nodes": graph_nodes, "edges": edges},
              open(f"{a.out}/road_graph.json", "w"), separators=(",", ":"))
    json.dump({"center": [lat0, lon0], "projection": "equirect",
               "level_h": LEVEL_H, "stats": stats},
              open(f"{a.out}/meta.json", "w"), indent=1)
    print(json.dumps(stats, indent=1))

if __name__ == "__main__":
    main()
