"""Procedural coastal building surfaces: sRGB, OpenGL normal, G roughness / B metalness."""

import numpy as np
from PIL import Image, ImageDraw, ImageFont
import subprocess

# Atlas slots, metres across per repeat. Zero means frame the whole artwork.
TILES = dict(
    paint=4,
    lap=4,
    shake=4,
    zinc=4,
    sand=5,
    lime=4,
    wood=4,
    glass=0,
    shutter=2,
    bermuda=4,
    paver=4,
    canvas=4,
    tin=4,
    bar=0,
    fish=0,
    reed=0,
)
N = 512
PAD = 16
P = N - 2 * PAD
MAPS = ["coast_color.png", "coast_normal.png", "coast_mr.png"]


def artwork(kind):
    im = Image.new("RGB", (P, P), "#164747" if kind == "bar" else "#f7d789")
    d = ImageDraw.Draw(im)
    ink = "#ffedbd" if kind == "bar" else "#9a3424"
    path = subprocess.check_output(
        ["fc-match", "-f", "%{file}", "DejaVu Serif:style=Bold"], text=True
    )
    font = ImageFont.truetype(path, 100)

    def label(text, box, color):
        x, y, w, h = box
        mask = Image.new("L", (1400, 180))
        ImageDraw.Draw(mask).text((8, 0), text, fill=255, font=font)
        im.paste(
            color,
            (x, y, x + w, y + h),
            mask.crop(mask.getbbox()).resize((w, h), Image.Resampling.LANCZOS),
        )

    for s in (9, 19):
        d.rectangle((s, s, P - s, P - s), outline=ink, width=4 if s == 9 else 2)
    if kind == "bar":
        label("G R A Y T O N", (148, 46, 184, 66), "#fab769")
        label("LOW TIDE", (36, 138, 408, 167), ink)
        label("O Y S T E R   B A R", (100, 356, 280, 64), ink)
        for y in [74, 383]:
            for x in [42, 396]:
                d.line((x, y, x + 42, y), fill=ink, width=5)
    else:
        d.polygon([(55, 70), (117, 132), (55, 204)], fill=ink)
        d.ellipse((98, 60, 424, 212), fill=ink)
        d.ellipse((349, 96, 374, 121), fill="#f7d789")
        label("FRESH FISH", (40, 248, 400, 151), ink)
    return np.asarray(im).astype(float)


def bake(directory):
    rng = np.random.default_rng(309)
    y, x = np.mgrid[:P, :P] / P

    def noise(w, h=None):
        a = rng.standard_normal((h or w, w)).astype("f")
        return np.asarray(Image.fromarray(a).resize((P, P), Image.Resampling.BICUBIC))

    atlases = [Image.new("RGB", (4 * N, 4 * N)) for _ in MAPS]
    for i, kind in enumerate(TILES):
        grit = noise(P)
        cloud = noise(7) * 0.55 + noise(17) * 0.35 + noise(63) * 0.25
        grain = noise(5, 290) * 0.42 + noise(17, 132) * 0.4 + 0.25 * grit
        height = 0.015 * grit
        shade = 1 + 0.022 * cloud + 0.007 * grit
        base = np.array([251, 249, 245])
        rough = 0.68 + 0.035 * cloud
        metal = x * 0
        if kind in ("wood", "paint", "lap", "shake", "shutter"):
            t = 1 if kind in ("wood", "shake") else 0.34
            shade += t * (grain * 0.12 + cloud * 0.056)
            height += grain * 0.09 * t
            if kind == "wood":
                # Irregular salt bleached fibres; not a flat timber tint.
                shade -= 0.19 * np.maximum(0, grain - 0.38)
                shade += 0.06 * np.sin(240 * y + 3 * noise(4, 22))
                base = np.array([234, 217, 192])
            if kind not in ("paint", "wood"):
                count = {"lap": 24, "shake": 18, "shutter": 24}[kind]
                course = y * count
                row = course.astype(int)
                v = course % 1
                joint = np.exp(-(((v - 0.054) / 0.049) ** 2))
                shade += (
                    rng.normal(0, 0.036, count)[row]
                    - 0.24 * joint
                    - 0.13 * np.exp(-v * 7)
                )
                height += v * 0.48 - 0.34 * joint
                if kind == "shutter":
                    shade -= 0.34 * (1 - v)
                    height += v * 0.8
                if kind == "shake":
                    u = x * 26 + rng.random(count)[row]
                    edge = np.exp(-(((u % 1 - 0.07) / 0.06) ** 2))
                    shade += (
                        rng.normal(-0.08, 0.094, (count, 28))[row, u.astype(int)]
                        - 0.34 * edge
                    )
                    height -= edge * 0.42
                    shade += 0.06 * noise(225, 9)
        elif kind in ("zinc", "tin"):
            u = x * 10
            seam = np.exp(-(((u % 1 - 0.10) / 0.038) ** 2))
            rough = 0.39 + 0.06 * cloud + 0.025 * grit
            metal = 0.63 + 0 * x
            shade += (
                0.04 * noise(120, 4)
                + 0.03 * grit
                + 0.04 * rng.standard_normal(10)[u.astype(int)]
            )
            if kind == "zinc":
                shade += 0.08 * seam - 0.23 * np.exp(-(((u % 1 - 0.17) / 0.045) ** 2))
                height += 1.6 * seam
                base = np.array([209, 218, 221])
            else:
                wave = np.cos(2 * np.pi * 44 * y)
                height += 0.62 * wave
                shade += 0.07 * wave
                rust = np.clip((noise(18, 5) + cloud + grit * 0.3 - 0.6) * 1.4, 0, 1)
                base = np.array([182, 186, 176]) + rust[:, :, None] * [1, -101, -122]
                metal *= 1 - rust
                rough += 0.29 * rust
        elif kind in ("lime", "sand", "paver", "bermuda"):
            k = 0.48 if kind == "lime" else 1
            height += k * (0.105 * grit + 0.12 * noise(160) + 0.15 * cloud)
            shade += k * (0.055 * grit + 0.046 * cloud + 0.032 * noise(140))
            rough += 0.12
            if kind in ("paver", "bermuda"):
                rows = 12 if kind == "paver" else 16
                v = (y * rows) % 1
                row = (y * rows).astype(int)
                u = x * 7 + (row % 2) * 0.5
                edge = np.exp(-(((v - 0.045) / 0.035) ** 2))
                if kind == "paver":
                    edge += np.exp(-(((u % 1 - 0.025) / 0.02) ** 2))
                    shade += rng.normal(-0.04, 0.055, (rows, 9))[row, u.astype(int)]
                else:
                    shade -= 0.22 * np.exp(-v * 8)
                    height += v * 0.83
                shade -= 0.25 * edge
                height -= 0.52 * edge
        elif kind == "glass":
            # Sky over darkened curtains. No transparent pass.
            base = np.array([24, 41, 47]) + (1 - y[:, :, None]) ** 1.6 * [58, 84, 98]
            shade += 0.07 * noise(20, 3) - 0.24 * np.exp(-np.minimum(1 - x, x) * 9)
            rough = 0.26 + 0.012 * cloud
            metal = x * 0 + 0.42
            height = cloud * 0.018
        elif kind == "canvas":
            height += 0.055 * grit
            shade += 0.04 * grit - 0.07 * np.cos(16 * np.pi * x)
        elif kind in ("bar", "fish"):
            base = artwork(kind)
            shade += grain * 0.095 - 0.18 * ((grit + cloud) > 2.3)
            height += grain * 0.11
        elif kind == "reed":
            shade *= 0.65 + y * 0.35 + 0.11 * np.cos(15 * x) + 0.06 * noise(80, 2)
            height += 0.22 * np.sin(19 * x)
        dy, dx = np.gradient(height)
        normal = np.stack((-dx, dy, np.ones_like(x)), 2)
        normal /= np.linalg.norm(normal, axis=2, keepdims=True)
        for im, arr in zip(
            atlases,
            [
                base * shade[:, :, None],
                127.5 * (normal + 1),
                255 * np.stack((x * 0 + 1, rough, metal), 2),
            ],
        ):
            tile = np.pad(
                np.clip(arr, 0, 255).round().astype("uint8"),
                ((PAD, PAD), (PAD, PAD), (0, 0)),
                mode="edge",
            )
            im.paste(Image.fromarray(tile), ((i % 4) * N, (i // 4) * N))
    for im, name in zip(atlases, MAPS):
        im.save(directory / name)
