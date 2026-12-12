"""Metre-space architectural primitives, vertex contact bake and single-draw glTF writer."""

from contextlib import contextmanager
import json
import struct
from math import sin, cos, pi, ceil
import numpy as np
from embreex.rtcore_scene import EmbreeScene
from embreex.mesh_construction import TriangleMesh
from coast_maps import MAPS, TILES, N, PAD, P

X, Y, Z = np.eye(3)


def unit(a):
    return a / np.linalg.norm(a, axis=-1, keepdims=True)


def contact(points, normals, centres, indices):
    # Sample slightly inside each face to keep shared corners from self-shadowing.
    scene = EmbreeScene()
    mesh = TriangleMesh(scene, points, indices.astype("i"))
    start = np.ascontiguousarray(
        points * 0.92 + centres * 0.08 + normals * 0.017, dtype="f"
    )
    t = unit(np.cross(normals, np.where(abs(normals[:, 1:2]) > 0.8, X, Y))).astype("f")
    b = np.cross(normals, t)
    limit = 1.65
    occlusion = np.zeros(len(points))
    samples = 24
    for i in range(samples):
        angle = 2.399963 * i
        r = ((i + 0.5) / samples) ** 0.5
        d = t * (r * cos(angle)) + b * (r * sin(angle)) + normals * (1 - r * r) ** 0.5
        hit = scene.run(
            start, d, dists=np.full(len(points), limit, "f"), query="DISTANCE"
        )
        occlusion += 1 - hit / limit
    del mesh
    return np.clip(1 - 0.81 * occlusion / samples, 0.24, 1)[:, None]


class Model:
    def __init__(self, level):
        self.level = level
        self.faces = []
        self.frame = np.eye(3)
        self.origin = np.zeros(3)

    @contextmanager
    def wall(self, x, z, turn=0):
        # Local -Z faces out. +1 looks to the right from the street.
        old = self.origin, self.frame
        self.origin = self.origin + self.frame @ [x, 0, z]
        c = round(cos(turn * pi / 2))
        s = round(sin(turn * pi / 2))
        self.frame = self.frame @ np.array([[c, 0, -s], [0, 1, 0], [s, 0, c]])
        yield
        self.origin, self.frame = old

    def face(self, mat, points, out, uv=None):
        p = np.asarray(points, float)
        if uv is None:
            uv = (
                [(0, 1), (1, 1), (1, 0), (0, 0)]
                if len(points) == 4
                else [(0, 1), (1, 1), (0.5, 0)]
            )
        self.faces.append((p @ self.frame.T + self.origin, self.frame @ out, mat, uv))

    def panel(self, mat, o, u, v, out):
        # Lower left anchor, horizontal and vertical spans. Tile without sampler wrap
        # across atlas cells. End caps and the undersides get their own UVs too.
        kind = mat[0]
        tile = TILES[kind]
        width = np.linalg.norm(u)
        height = np.linalg.norm(v)
        if tile and self.level != 2:
            nx, ny = ceil(width / tile), ceil(height / tile)
            a, b = width / (nx * tile), height / (ny * tile)
        else:
            nx = ny = 1
            a = b = 1
        u = u / nx
        v = v / ny
        uv = [(0, b), (a, b), (a, 0), (0, 0)]
        for i in range(nx):
            for j in range(ny):
                p = o + i * u + j * v
                self.face(mat, [p, p + u, p + u + v, p + v], out, uv)

    def box(self, mat, x, y, z, w, h, d, axes=(X, Y, Z)):
        c = np.array([x, y, z])
        a, b, e = axes
        u, v, q = a * w, b * h, e * d
        for sign in (-1, 1):
            self.panel(mat, c + (sign * q - u - v) / 2, u, v, sign * e)
            self.panel(mat, c + (sign * u - q - v) / 2, q, v, sign * a)
            self.panel(mat, c + (sign * v - u - q) / 2, u, q, sign * b)

    def beam(self, mat, start, end, w, d=None):
        s = np.array(start)
        e = np.array(end)
        u = unit(e - s)
        q = unit(np.cross(u, Y if abs(u[1]) < 0.99 else Z))
        v = np.cross(q, u)
        self.box(mat, *((e + s) * 0.5), np.linalg.norm(e - s), w, d or w, (u, v, q))

    def export(self, path, dimensions):
        # Author from the street (+x viewer's right, +z inland). Mirror to Godot -Z front.
        coords = []
        targets = []
        colors = []
        uvs = []
        inds = []
        centres = []
        for p, out, (kind, rgb), uv in self.faces:
            i = list(TILES).index(kind)
            base = len(coords)
            coords.extend(p)
            centres.extend([p.mean(axis=0)] * len(p))
            targets.extend([out] * len(p))
            colors.extend([bytes.fromhex(rgb)] * len(p))
            uvs.extend(
                (np.asarray(uv) * (P - 1) + PAD + 0.5 + np.array([i % 4, i // 4]) * N)
                / (4 * N)
            )
            inds.append([base, base + 1, base + 2])
            if len(p) == 4:
                inds.append([base, base + 2, base + 3])
        pos = np.array(coords)
        extent = np.ptp(pos, axis=0)
        origin = pos.min(axis=0) + extent * [0.5, 0, 0.5]
        scale = np.array(dimensions) / extent * [-1, 1, 1]
        pos = ((pos - origin) * scale).astype("f")
        centres = ((centres - origin) * scale).astype("f")
        idx = np.array(inds, dtype="uint32")
        a, b, c = pos[idx].transpose(1, 0, 2)
        normals = unit(np.cross(b - a, c - a))
        assert np.isfinite(normals).all()
        flip = (normals * (np.array(targets)[idx[:, 0]] * scale)).sum(axis=1) < 0
        idx[flip] = idx[flip, ::-1]
        normals[flip] *= -1
        norm = np.empty_like(pos)
        norm[idx] = normals[:, None, :]
        srgb = np.frombuffer(b"".join(colors), dtype="uint8").reshape(-1, 3) / 255.0
        rgb = ((srgb + 0.055) / 1.055) ** 2.4 * contact(pos, norm, centres, idx)
        arrays = [pos, norm, np.array(uvs, "f"), rgb.astype("f"), idx.flatten()]
        data = bytearray()
        views = []
        access = []
        for i, arr in enumerate(arrays):
            views.append(dict(buffer=0, byteOffset=len(data), byteLength=arr.nbytes))
            data.extend(arr.tobytes())
            access.append(
                dict(
                    bufferView=i,
                    componentType=5125 if i == 4 else 5126,
                    count=len(arr),
                    type=["VEC3", "VEC3", "VEC2", "VEC3", "SCALAR"][i],
                )
            )
        access[0].update(min=pos.min(0).tolist(), max=pos.max(0).tolist())
        prim = dict(
            attributes=dict(POSITION=0, NORMAL=1, TEXCOORD_0=2, COLOR_0=3),
            indices=4,
            material=0,
        )
        material = dict(
            name="Salt_air",
            pbrMetallicRoughness=dict(
                baseColorTexture=dict(index=0), metallicRoughnessTexture=dict(index=2)
            ),
            normalTexture=dict(index=1),
        )
        gltf = dict(
            asset=dict(version="2.0", generator="Cop Slop coastal kit"),
            scene=0,
            scenes=[dict(nodes=[0])],
            nodes=[dict(mesh=0, name=path.stem)],
            meshes=[dict(primitives=[prim])],
            materials=[material],
            images=[dict(uri=name) for name in MAPS],
            textures=[dict(source=i) for i in range(len(MAPS))],
            accessors=access,
            bufferViews=views,
            buffers=[dict(byteLength=len(data))],
        )
        text = json.dumps(gltf, separators=(",", ":")).encode()
        text += b" " * (-len(text) % 4)
        path.write_bytes(
            struct.pack(
                "<4sIII4s", b"glTF", 2, 28 + len(text) + len(data), len(text), b"JSON"
            )
            + text
            + struct.pack("<I4s", len(data), b"BIN\0")
            + data
        )
        return len(idx), origin, scale
