#!/usr/bin/env python3
"""Occluder core box per pool building, measured from the mesh.

The 30A GLBs carry their whole lot (fences, sand pad, decks, courtyard walls,
picnic tables), so "the footprint" is not the house. city_loader's occluder
must sit INSIDE what is drawn from every view or the culler hides things you
can see. This rasterises each model top-down:
  colmax[x,z] = highest geometry in the column
  colmin[x,z] = lowest geometry above the ground pad
picks the solid mass (columns taller than --mass of the model height), shrinks
its bbox until every column inside is that tall (largest-core search), and
sets the box top to the lowest roof point over it (eaves) and the bottom to
the median wall base on its rim (stilt pilings -> floor height). Writes
manifest "occluder": {"x0","x1","z0","z1","y0","y1"} in model-local metres.

  python art/gen/occluder_hint.py [--pool 30a] [--grid 32]
"""
import argparse
import json
import struct
from pathlib import Path

import numpy as np

ROOT = Path(__file__).resolve().parents[2]
MODELS = ROOT / "assets" / "models"
CT = {5120: np.int8, 5121: np.uint8, 5122: np.int16, 5123: np.uint16, 5125: np.uint32, 5126: np.float32}
NC = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4, "MAT4": 16}


def _acc(j, bin_, i):
    a = j["accessors"][i]
    bv = j["bufferViews"][a["bufferView"]]
    dt = np.dtype(CT[a["componentType"]])
    n = NC[a["type"]]
    off = bv.get("byteOffset", 0) + a.get("byteOffset", 0)
    stride = bv.get("byteStride", 0) or dt.itemsize * n
    return np.ndarray((a["count"], n), dt, buffer=bin_, offset=off, strides=(stride, dt.itemsize))


def _node_mats(j):
    def local(nd):
        if "matrix" in nd:
            return np.array(nd["matrix"], float).reshape(4, 4).T
        t = np.eye(4)
        t[:3, 3] = nd.get("translation", [0, 0, 0])
        x, y, z, w = nd.get("rotation", [0, 0, 0, 1])
        r = np.array([[1 - 2 * (y * y + z * z), 2 * (x * y - z * w), 2 * (x * z + y * w)],
                      [2 * (x * y + z * w), 1 - 2 * (x * x + z * z), 2 * (y * z - x * w)],
                      [2 * (x * z - y * w), 2 * (y * z + x * w), 1 - 2 * (x * x + y * y)]])
        s = np.diag(nd.get("scale", [1, 1, 1]))
        m = np.eye(4)
        m[:3, :3] = r @ s
        return t @ m
    out = []

    def walk(i, parent):
        m = parent @ local(j["nodes"][i])
        if "mesh" in j["nodes"][i]:
            out.append((j["nodes"][i]["mesh"], m))
        for c in j["nodes"][i].get("children", []):
            walk(c, m)
    for r in j["scenes"][j.get("scene", 0)]["nodes"]:
        walk(r, np.eye(4))
    return out


def tris_world(glb: Path) -> np.ndarray:
    b = glb.read_bytes()
    n = struct.unpack("<I", b[12:16])[0]
    j = json.loads(b[20:20 + n])
    bin_ = b[20 + n + 8:]
    out = []
    for mi, m in _node_mats(j):
        for p in j["meshes"][mi]["primitives"]:
            v = _acc(j, bin_, p["attributes"]["POSITION"]).astype(float)
            v = (np.c_[v, np.ones(len(v))] @ m.T)[:, :3]
            ix = _acc(j, bin_, p["indices"]).reshape(-1).astype(np.int64)
            out.append(v[ix].reshape(-1, 3, 3))
    return np.concatenate(out)


def core_box(t: np.ndarray, grid: int, mass: float) -> dict:
    lo, hi = t.reshape(-1, 3).min(0), t.reshape(-1, 3).max(0)
    H = hi[1] - lo[1]
    # samples per triangle: vertices + centroid
    a, b_, c = t[:, 0], t[:, 1], t[:, 2]
    pts = np.concatenate([a, b_, c, (a + b_ + c) / 3])
    cs = (hi[[0, 2]] - lo[[0, 2]]) / grid
    gx = np.clip(((pts[:, 0] - lo[0]) / cs[0]).astype(int), 0, grid - 1)
    gz = np.clip(((pts[:, 2] - lo[2]) / cs[1]).astype(int), 0, grid - 1)
    y = pts[:, 1] - lo[1]
    colmax = np.zeros((grid, grid))
    np.maximum.at(colmax, (gx, gz), y)
    pad = 0.06 * H  # ground pad / lot surface
    yy = np.where(y > pad, y, np.inf)
    colmin = np.full((grid, grid), np.inf)
    np.minimum.at(colmin, (gx, gz), yy)
    solid = colmax >= mass * H
    if not solid.any():
        return {}
    # largest axis-aligned rectangle of solid columns (histogram method)
    best, rect = 0, None
    h = np.zeros(grid, int)
    for i in range(grid):
        h = np.where(solid[i], h + 1, 0)
        stack = []
        for k in range(grid + 1):
            cur = h[k] if k < grid else 0
            start = k
            while stack and stack[-1][1] >= cur:
                start, hh = stack.pop()
                area = hh * (k - start)
                if area > best:
                    best, rect = area, (i - hh + 1, i, start, k - 1)
            stack.append((start, cur))
    i0, i1, k0, k1 = rect
    # wall base: the rect's own rim columns hold the wall triangles (the
    # interior of a shell only sees the roof underside)
    rim = np.concatenate([colmin[i0, k0:k1 + 1], colmin[i1, k0:k1 + 1],
                          colmin[i0:i1 + 1, k0], colmin[i0:i1 + 1, k1]])
    # shrink one cell all round: walls are thin, keep the box inside them
    i0, i1, k0, k1 = i0 + 1, i1 - 1, k0 + 1, k1 - 1
    if i1 <= i0 or k1 <= k0:
        return {}
    top = float(colmax[i0:i1 + 1, k0:k1 + 1].min()) * 0.95
    rim = rim[np.isfinite(rim)]
    base = float(np.percentile(rim, 25)) if rim.size else 0.0  # most of the rim is wall to the pad
    base = 0.0 if base < 0.12 * H else base  # walls reach the pad
    if top - base < 0.2 * H:
        return {}
    return {"x0": round(float(lo[0] + i0 * cs[0]), 3), "x1": round(float(lo[0] + (i1 + 1) * cs[0]), 3),
            "z0": round(float(lo[2] + k0 * cs[1]), 3), "z1": round(float(lo[2] + (k1 + 1) * cs[1]), 3),
            "y0": round(float(lo[1] + base), 3), "y1": round(float(lo[1] + top), 3)}


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--pool", default="30a")
    ap.add_argument("--grid", type=int, default=32)  # ~0.4 m cells: vertex samples leave no holes
    ap.add_argument("--mass", type=float, default=0.55, help="solid column = taller than this x model height")
    a = ap.parse_args()
    mpath = MODELS / "manifest.json"
    man = json.loads(mpath.read_text())
    for key, e in man["assets"].items():
        if e.get("pool") != a.pool:
            continue
        if e.get("backend") == "coastal":
            print(f"SKIP {key}: authored by art/gen/coastal.py")
            continue
        src = MODELS / e["file"]  # the master: dense samples, true silhouette
        box = core_box(tris_world(src), a.grid, a.mass)
        if box:
            e["occluder"] = box
        sz = e["size"]
        print(f"OCC {key} size={sz} box={box}")
    mpath.write_text(json.dumps(man, indent=1) + "\n")


if __name__ == "__main__":
    main()
