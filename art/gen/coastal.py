# /// script
# requires-python = ">=3.12"
# dependencies = ["numpy==2.5.5", "pillow==13.0.0", "embreex==4.4.0.post1"]
# ///
"""Generate the authored 30A pool in place. Run: uv run art/gen/coastal.py"""

import json
from math import pi, cos, sin, ceil
from pathlib import Path
import numpy as np
from coast_maps import bake
from coast_mesh import Model, X, Y, Z

ROOT = Path(__file__).resolve().parents[2] / "assets/models"
white = "paint", "fffcf2"
chalk = "lime", "fffdf5"
sand = "sand", "e2cfb0"
stone = "paver", "d7bea0"
silver = "zinc", "ebf5ff"
graphite = "zinc", "495260"
oak = "wood", "c69362"
teak = "wood", "885333"
black = "paint", "262423"
walnut = "wood", "774834"
blue = "paint", "6da8ad"
red = "lap", "ba4431"
glass = "glass", "e6faff"
brass = "zinc", "ecaf55"
S = (-1, 1)


def row(half, count):
    return np.linspace(-half, half, count)


class House(Model):
    def base(self, w, d, mat=stone):
        self.box(mat, 0, 0.055, 0, w, 0.11, d)

    def window(self, x, y, w, h, trim=white, shutter=None, bays=2, door=False):
        # Opaque recessed sash behind raised casings, stool and divided lights.
        B = self.box
        B(black, x, y, 0, w + 0.14, h + 0.14, 0.065)
        B(glass, x, y, -0.045, w, h, 0.04)
        if self.level == 2:
            return
        for s in S:
            B(trim, x + s * (w + 0.075) / 2, y, -0.085, 0.095, h + 0.17, 0.13)
            B(trim, x, y + s * (h + 0.08) / 2, -0.096, w + 0.25, 0.105, 0.18)
            if shutter:
                sw = w * 0.39
                sx = x + s * (w * 0.5 + 0.16 + sw * 0.5)
                B(("shutter", shutter[1]), sx, y, -0.077, sw, h + 0.12, 0.095)
                if not self.level:
                    for t in S:
                        B(
                            shutter,
                            sx + t * (sw - 0.04) / 2,
                            y,
                            -0.13,
                            0.045,
                            h + 0.12,
                            0.036,
                        )
                        B(shutter, sx, y + t * h * 0.48, -0.13, sw, 0.069, 0.036)
        if not self.level:
            B(trim, x, y + h / 2 + 0.107, -0.11, w + 0.34, 0.058, 0.24)
            B(trim, x, y + h * (0.27 if door else 0), -0.098, w, 0.055, 0.06)
            for i in range(1, bays):
                B(trim, x + w * (i / bays - 0.5), y, -0.096, 0.048, h, 0.058)
            if not door and h > 1.3:
                for s in S:
                    B(trim, x, y + s * h * 0.25, -0.09, w, 0.028, 0.04)
            if door:
                B(trim, x, y - 0.4 * h, -0.103, w, h * 0.20, 0.08)
                B(brass, x + w * 0.16, y - 0.12, -0.155, 0.045, 0.38, 0.06)

    def post(self, x, y, z, h, w, mat):
        B = self.box
        B(mat, x, y + h * 0.5, z, w, h, w)
        if not self.level:
            for dy, t, r in [
                (0.13, 0.26, 1.35),
                (0.29, 0.05, 1.54),
                (h - 0.16, 0.095, 1.38),
                (h - 0.065, 0.13, 1.73),
            ]:
                B(mat, x, y + dy, z, w * r, t, w * r)

    def rail(self, x, y, z, w, mat, cross=False):
        B = self.box
        B(mat, x, y + 0.96, z, w, 0.093, 0.131)
        if self.level == 2:
            return
        B(mat, x, y + 0.151, z, w, 0.082, 0.082)
        n = ceil(w / (1.2 if cross else (0.175 if not self.level else 0.32)))
        for j in range(n):
            left = x - w / 2 + w * j / n
            r = left + w / n
            if cross:
                for s in S:
                    self.beam(
                        mat,
                        (left, y + 0.55 - 0.375 * s, z),
                        (r, y + 0.55 + 0.375 * s, z),
                        0.072,
                        0.06,
                    )
                if j:
                    B(mat, left, y + 0.56, z, 0.089, 0.87, 0.094)
            else:
                B(mat, (left + r) / 2, y + 0.55, z, 0.046, 0.8, 0.055)

    def roof(self, x, z, w, d, y, rise, mat, ridge=0, fascia=white):
        # Four planar slopes, capped hips and actual folded seams; ridge along X.
        B = self.box
        B(fascia, x, y - 0.084, z, w, 0.16, d)
        if not self.level:
            B(fascia, x, y - 0.19, z, w - 0.19, 0.085, d - 0.18)
        for s in S:
            left = np.array([x - w / 2, y, z + s * d / 2])
            r = left + w * X
            a = np.array([x - ridge / 2, y + rise, z])
            b = a + ridge * X
            if ridge:
                self.face(
                    mat,
                    [left, r, b, a],
                    Y,
                    [
                        (0, 1),
                        (1, 1),
                        (0.5 + 0.5 * ridge / w, 0),
                        (0.5 - 0.5 * ridge / w, 0),
                    ],
                )
            else:
                self.face(mat, [left, r, a], Y)
            if w > ridge:
                self.face(
                    mat,
                    [
                        [x + s * w * 0.5, y, z - d * 0.5],
                        [x + s * w * 0.5, y, z + d * 0.5],
                        [x + s * ridge * 0.5, y + rise, z],
                    ],
                    Y,
                )
            else:
                self.face(
                    fascia,
                    [
                        [x + s * w * 0.5, y, z - d * 0.5],
                        [x + s * w * 0.5, y, z + d * 0.5],
                        [x + s * ridge * 0.5, y + rise, z],
                    ],
                    X * s,
                )
            for p, q in [(left, a), (r, b)]:
                self.beam(mat, p, q, 0.105)
            if self.level:
                continue
            if mat[0] == "bermuda":
                for f in np.arange(0.13, 1, 0.13):
                    dx = w * (1 - f) + ridge * f
                    dz = d * (1 - f)
                    yc = y + rise * f
                    B(mat, x, yc, z + s * dz / 2, dx, 0.067, 0.075)
                    B(mat, x + s * dx / 2, yc, z, 0.075, 0.067, dz)
            elif mat[0] == "zinc":
                for u in row(w / 2 - 0.24, ceil(w / 0.49)):
                    f = min(1, (w - 2 * abs(u)) / max(0.001, w - ridge))
                    self.beam(
                        mat,
                        (x + u, y, z + s * d / 2),
                        (x + u, y + f * rise, z + s * d / 2 * (1 - f)),
                        0.04,
                        0.036,
                    )
                if w > ridge:
                    for u in row(d / 2 - 0.24, ceil(d / 0.49)):
                        f = 1 - 2 * abs(u) / d
                        self.beam(
                            mat,
                            (x + s * w * 0.5, y, z + u),
                            (x + s * (w - f * (w - ridge)) * 0.5, y + f * rise, z + u),
                            0.04,
                            0.036,
                        )
        if ridge:
            B(mat, x, y + rise, z, ridge + 0.085, 0.129, 0.178)

    def gable(self, x, z, w, d, y, h, wall, roof, trim):
        B = self.box
        B(wall, x, y - 0.38, z, w, 0.76, d)
        for s in S:
            zp = z + s * d / 2
            self.face(
                wall, [(x - w / 2, y, zp), (x + w / 2, y, zp), (x, y + h, zp)], Z * s
            )
            self.beam(
                roof,
                (x + s * (w / 2 + 0.12), y - 0.085, z),
                (x, y + h, z),
                0.135,
                d + 0.38,
            )
            for side in S:
                self.beam(
                    trim,
                    (x + s * (w / 2 + 0.12), y - 0.15, z + side * (d / 2 + 0.18)),
                    (x, y + h - 0.03, z + side * (d / 2 + 0.18)),
                    0.14,
                    0.105,
                )
        B(roof, x, y + h + 0.045, z, 0.13, 0.12, d + 0.4)

    def steps(self, x, z, w, top, n, run, material):
        for i in range(n):
            h = top - i * (top - 0.11) / n
            self.box(material, x, h - 0.09, z - run * (i + 0.5), w, 0.18, run + 0.015)
        for s in S:
            xp = x + s * (w * 0.5 - 0.055)
            for dy in (-0.14, 0.93):
                self.beam(
                    material, (xp, top + dy, z), (xp, 0.11 + dy, z - n * run), 0.118
                )
            for i in range(0, n + 1, 1 if not self.level else n):
                self.box(
                    material,
                    xp,
                    top - (top - 0.11) * i / n + 0.39,
                    z - run * i,
                    0.083,
                    1.12,
                    0.083,
                )

    def plant(self, x, y, z, r, planter=True):
        # Low fan-shaped palmetto and agave clumps, not alpha cards.
        B = self.box
        if planter:
            B(("lime", "b5633d"), x, y + 0.32 * r, z, 0.69 * r, 0.64 * r, 0.69 * r)
            B(("lime", "d48858"), x, y + 0.59 * r, z, 0.79 * r, 0.135 * r, 0.79 * r)
            y += 0.63 * r
        for i in range([25, 12, 6][self.level]):
            theta = i * 2.4 + x + z * 1.78
            v = X * cos(theta) + Z * sin(theta)
            side = np.cross(v, Y)
            base = np.array([x, y, z])
            f = (i * 0.273 + x * 0.41 + z * 0.73) % 1
            top = base + r * (v * (0.16 + 0.69 * f) + Y * (1.21 - 0.75 * f))
            mid = (base + top) * 0.5 + Y * 0.26 * r
            if planter and not self.level and i % 4 == 0:
                # Small clusters of bougainvillea above the leaves.
                for j in range(3):
                    flower = top + side * (j - 1) * r * 0.063 + Y * (j % 2) * r * 0.072
                    self.box(
                        ("paint", ("bf2557", "f65d77", "ff958b")[j]),
                        *flower,
                        0.108 * r,
                        0.105 * r,
                        0.117 * r,
                    )
            for s in S:
                edge = mid + s * side * r * (0.103 if not self.level else 0.145)
                mat = "reed", ("709043", "436e40", "a1b052", "5d8652", "849a46")[i % 5]
                for up in S:
                    self.face(
                        mat,
                        [base, edge, top],
                        up * Y,
                        [(0.5, 0), (0.5 + s * 0.5, 0.5), (0.5, 1)],
                    )

    def lantern(self, x, y):
        if self.level:
            return
        self.box(black, x, y, -0.15, 0.21, 0.4, 0.24)
        self.box(("paint", "ffda80"), x, y, -0.17, 0.217, 0.29, 0.25)
        self.box(black, x, y + 0.23, -0.15, 0.28, 0.074, 0.3)

    def seaside_cottage(self):
        B = self.box
        mint = "lap", "95e1ca"
        awning = "paint", "29665d"
        self.base(12, 14.4, ("sand", "e5d5b6"))
        B(stone, 0, 0.14, -4.6, 2.25, 0.08, 5.2)
        B(white, 0, 0.43, 1.25, 8.48, 0.72, 9.75)
        B(mint, 0, 3.45, 2.25, 8.3, 5.42, 7.55)
        for s in S:
            for t in S:
                B(white, 4.11 * s, 3.46, 2.25 + t * 3.77, 0.18, 5.46, 0.18)
            with self.wall(4.15 * s, 2.25, s):
                for x in (-2.39, 0, 2.39):
                    for y in (2.26, 4.84):
                        self.window(x, y, 1.03, 1.51, white, awning)
        for z, t in [(-1.525, 0), (6.025, 2)]:
            with self.wall(0, z, t):
                for x in (-2.62, 0, 2.62):
                    self.window(x, 4.85, 1.18, 1.53, white, awning)
                    if x or t:
                        self.window(x, 2.22, 1.2, 1.62, white, awning)
                if not t:
                    self.window(0, 1.95, 1.2, 2.29, white, None, 3, True)
                    B(("paint", "ed7846"), 0, 1.62, -0.14, 1.14, 1.51, 0.095)
                    B(brass, 0.39, 1.62, -0.21, 0.074, 0.21, 0.08)
                    for s in S:
                        self.lantern(s * 0.94, 2.41)
        B(white, 0, 0.79, -2.61, 8.93, 0.17, 2.44)
        for x in (-4.2, -1.14, 1.14, 4.2):
            self.post(x, 0.82, -3.54, 2.47, 0.18, white)
        for s in S:
            self.rail(s * 2.67, 0.89, -3.54, 3.05, white)
            with self.wall(s * 4.2, -2.56, s):
                self.rail(0, 0.89, 0, 2, white)
            self.plant(s * 1.6, 0.88, -3.12, 0.55)
        self.steps(0, -3.82, 2.14, 0.86, 5, 0.29, white)
        self.roof(0, -2.22, 9.31, 3.59, 3.41, 0.62, silver, 6.64)
        self.roof(0, 2.22, 9.16, 8.51, 6.27, 1.47, silver, 3.3)
        B(white, 0, 7.94, 2.22, 1.68, 1.09, 1.68)
        for i in range(4):
            with self.wall(0, 2.22, i):
                B(("shutter", "50777b"), 0, 8.026, -0.85, 1.29, 0.55, 0.05)
        self.roof(0, 2.22, 2.14, 2.14, 8.55, 0.52, silver)
        for s in S:
            for x in [1.39, 3.54, 5.69]:
                self.post(s * x, 0.1, -6.87, 1.1, 0.154, white)
            for h in (0.32, 0.87):
                B(white, s * 3.54, h, -6.87, 4.31, 0.097, 0.075)
            for x in np.linspace(1.49, 5.58, [24, 15, 7][self.level]):
                h = 1 - 0.17 * sin((x - 1.4) * pi / 2.15) ** 2
                B(white, x * s, h / 2 + 0.1, -6.942, 0.104, h, 0.047)
                if not self.level:
                    self.face(
                        white,
                        [
                            (x * s - 0.052, h + 0.1, -6.966),
                            (x * s + 0.052, h + 0.1, -6.966),
                            (x * s, h + 0.195, -6.966),
                        ],
                        -Z,
                    )
            for x in (2.12, 3.38, 4.75):
                self.plant(x * s, 0.11, -5.66, 1.04, False)
                if not self.level:
                    self.plant((x + 0.56) * s, 0.11, -6.15, 0.61, False)
            for z in (-3.6, -1.08, 1.3, 3.8, 5.83):
                self.plant(5.09 * s, 0.11, z, 0.81, False)
        return (-4, -1.4, 0.2, 4, 5.9, 6)

    def arcade(self, x, z, w, y, spring, count, depth, mat):
        # True through openings: piers, intrados, spandrels, and thin archivolts.
        B = self.box
        span = w / count
        r = span * 0.395
        for j in range(count + 1):
            xp = x - w / 2 + span * j
            B(mat, xp, (y + spring) / 2, z, span - 2 * r, spring - y, depth)
            B(mat, xp, spring - 0.038, z, span - 2 * r + 0.14, 0.12, depth + 0.12)
        top = spring + r + 0.31
        B(mat, x, top, z, w + span - 2 * r + 0.12, 0.125, depth + 0.18)
        for j in range(count):
            xp = x - w / 2 + span * (j + 0.5)

            def point(a, rad, d):
                return np.array([xp + cos(a) * rad, spring + sin(a) * rad, z + d])

            angles = np.linspace(0, pi, [25, 13, 9][self.level])
            for a, b in zip(angles, angles[1:]):
                p, q = point(a, r, -depth / 2), point(b, r, -depth / 2)
                self.face(mat, [p, q, q + Z * depth, p + Z * depth], -Y)
                for s in S:
                    left, t = point(a, r, s * depth / 2), point(b, r, s * depth / 2)
                    self.face(
                        mat,
                        [left, t, [t[0], top, t[2]], [left[0], top, left[2]]],
                        Z * s,
                    )
                if not self.level:
                    left, t = (
                        point(a, r + 0.127, -depth / 2 - 0.055),
                        point(b, r + 0.127, -depth / 2 - 0.055),
                    )
                    self.face(white, [p, q, t, left], -Z)
                    self.face(mat, [left, t, t + Z * 0.06, left + Z * 0.06], Y)
            for s in S:
                B(
                    mat,
                    xp + s * (span * 0.5 + r) / 2,
                    (top + spring) / 2,
                    z,
                    span * 0.5 - r,
                    top - spring,
                    depth,
                )
        return top

    def alys_villa(self):
        B = self.box
        bermuda = "bermuda", "fcfaf2"
        bronze = "paint", "342d25"
        self.base(15, 21, ("paver", "ede0c6"))
        B(chalk, 0, 3.38, 3.05, 12.41, 6.66, 10.76)
        self.roof(0, 3.05, 12.97, 11.3, 6.89, 1.74, bermuda, 2.2, chalk)
        for s in S:
            # High, collared white chimneys.
            B(chalk, s * 5.78, 4.47, 3.56, 0.93, 8.81, 1.32)
            for y, w, h in [(7.97, 1.08, 0.12), (8.57, 1.13, 0.14), (8.88, 1.24, 0.18)]:
                B(chalk, 5.78 * s, y, 3.56, w, h, w + 0.35)
            B(bronze, s * 5.78, 8.715, 3.56, 1, 0.15, 1.38)
            with self.wall(s * 6.205, 3.05, s):
                for x in (-3.86, -1.87, 1.91, 3.86):
                    for y in (2.07, 5.38):
                        self.window(x, y, 0.85, 1.52, bronze)
            B(chalk, s * 5.18, 2.14, -3.46, 3.27, 4.1, 4.75)
            self.roof(s * 5.18, -3.46, 3.66, 5.15, 4.34, 0.68, bermuda, 0, chalk)
            with self.wall(s * 5.18, -5.84):
                self.window(0, 2.32, 0.87, 1.56, bronze)
                B(white, 0, 1.43, -0.12, 1.45, 0.14, 0.44)
                B(chalk, 0, 3.62, -0.065, 3.29, 0.13, 0.19)
            # Taper the garden enclosure down toward the open gate.
            B(chalk, s * 6.42, 0.87, -7.88, 0.36, 1.54, 4.42)
            B(white, s * 6.42, 1.66, -7.88, 0.47, 0.12, 4.5)
            B(chalk, s * 4.13, 0.88, -9.98, 4.85, 1.55, 0.38)
            B(white, s * 4.13, 1.67, -9.98, 4.94, 0.12, 0.47)
            self.post(s * 6.42, 0.11, -9.98, 1.83, 0.39, chalk)
            self.plant(s * 3.11, 0.11, -6.22, 1.05)
            for x in (3.96, 5.39):
                self.plant(s * x, 0.11, -8.22, 1.48, True)
            for x in (2.75, 4.1, 5.73):
                self.plant(s * x, 0.11, -9.18, 0.7, False)
        self.arcade(0, -5.41, 7.15, 0.11, 2.26, 3, 0.62, chalk)
        self.roof(0, -3.7, 7.9, 4.16, 3.71, 0.67, bermuda, 4.4, chalk)
        self.arcade(0, -9.94, 3.16, 0.11, 1.92, 1, 0.49, chalk)
        with self.wall(0, -10.21):
            for s in S:
                self.lantern(1.59 * s, 1.58)
        with self.wall(0, -2.34):
            for x in row(4.75, 5):
                self.window(x, 5.51, 1.06, 1.53, bronze)
                B(chalk, x, 4.64, -0.12, 1.52, 0.11, 0.36)
            for x in (-2.37, 0, 2.37):
                B(walnut, x, 1.5, -0.09, 1.59, 2.87, 0.18)
                if not self.level:
                    for k in row(0.7, 9):
                        B(teak, x + k, 1.5, -0.2, 0.15, 2.84, 0.065)
                for s in S:
                    B(brass, x + 0.12 * s, 1.32, -0.27, 0.056, 0.56, 0.084)
        with self.wall(0, 8.43, 2):
            for x in row(4.9, 5):
                for y in (1.81, 5.29):
                    self.window(x, y, 1.14, 2.05, bronze)
        return (-6, -2.2, 0.15, 6, 8.25, 6.5)

    def shop(self, x, w):
        B = self.box
        canvas = "canvas", "1b6558"
        self.window(x, 1.69, w, 3.04, walnut, None, 6, True)
        self.beam(canvas, (x, 3.47, -0.07), (x, 2.79, -1.32), 0.095, w + 0.42)
        B(canvas, x, 2.67, -1.32, w + 0.42, 0.29, 0.078)
        B(("paint", "efce8b"), x, 2.57, -1.32, w + 0.425, 0.041, 0.085)
        if not self.level:
            for s in S:
                xp = x + s * (w + 0.395) / 2
                self.face(
                    canvas,
                    [(xp, 3.47, -0.07), (xp, 2.79, -1.32), (xp, 2.79, -0.07)],
                    X * s,
                )

    def rosemary_townhouse(self):
        B = self.box
        cedar = "shake", "c6b8a6"
        ivory = "lime", "f6e6c8"
        self.base(22.4, 20.8)
        B(ivory, 0, 1.97, 0.49, 18.84, 3.79, 13.37)
        B(cedar, 0, 6.98, 1.29, 18.71, 6.14, 11.63)
        B(walnut, 0, 3.87, 0.49, 19.23, 0.29, 13.74)
        B(white, 0, 4.052, 0.49, 19.27, 0.082, 13.78)
        self.roof(0, 1.29, 19.87, 15.98, 10.14, 3.87, graphite, 8.32, walnut)
        for s in S:
            with self.wall(s * 9.42, 0.49, s):
                for x in row(4.27, 3):
                    self.shop(x, 3.62)
            with self.wall(s * 9.36, 1.29, s):
                for x in row(4.48, 4):
                    for y in (5.52, 8.46):
                        self.window(x, y, 1.41, 1.99, white, walnut)
            # Paired shed dormers set into the main roof.
            for z, t in [(-5.35, 0), (7.94, 2)]:
                with self.wall(s * 5.91, z, t):
                    B(cedar, 0, 10.93, 1.46, 3.09, 1.7, 2.94)
                    self.beam(graphite, (0, 11.78, -0.34), (0, 12.32, 3.33), 0.17, 3.58)
                    for u in (-0.68, 0.68):
                        self.window(u, 11.19, 1.03, 0.91, white)
            for x in (3.75, 6.16, 8.66):
                for y in (5.45, 8.48):
                    with self.wall(s * x, -4.53):
                        self.window(0, y, 1.42, 2.42, walnut, None, 3, True)
            for y in (4.07, 7.06):
                B(walnut, 6 * s, y, -5.49, 7.22, 0.22, 2.11)
                for x in (2.49, 4.82, 7.15, 9.48):
                    self.post(x * s, y, -6.28, 3, 0.205, walnut)
                for x in (3.655, 5.985, 8.315):
                    self.rail(s * x, y + 0.1, -6.28, 2.32, walnut, True)
                with self.wall(s * 9.48, -5.37, s):
                    self.rail(0, y + 0.09, 0, 1.82, walnut, True)
                if not self.level:
                    for x in (3.22, 8.74):
                        self.plant(s * x, y + 0.1, -5.94, 0.61)
            for x in (4.26, 7.84):
                with self.wall(s * x, -6.21):
                    self.shop(0, 3.04)
            for x in (2.52, 6.04, 9.51):
                self.post(s * x, 0.1, -6.29, 3.73, 0.37, ivory)
                with self.wall(s * x, -6.51):
                    self.lantern(0, 2.07)
            for x in (2.6, 9.45):
                self.plant(s * x, 0.11, -7.99, 1.08)
                if not self.level:
                    self.plant(s * (x - 0.67), 0.11, -8.2, 0.57)
        # The tall centre bay stands proud of two stacked loggias.
        B(ivory, 0, 5.39, -5.51, 5.16, 10.64, 2.86)
        self.gable(0, -3.54, 5.18, 6.84, 10.68, 2.99, ivory, graphite, white)
        with self.wall(0, -6.95):
            self.shop(0, 4.21)
            for y in (5.53, 8.55):
                for x in (-1.34, 0, 1.34):
                    self.window(x, y, 1.03, 2.02, walnut)
                B(white, 0, y - 1.16, -0.15, 4.52, 0.155, 0.43)
            self.window(0, 11.36, 1.22, 1.32, walnut)
            for y in (3.88, 10.15):
                B(white, 0, y, -0.11, 5.42, 0.21, 0.38)
        with self.wall(0, 7.18, 2):
            for x in row(7.54, 5):
                self.shop(x, 3)
                for y in (5.48, 8.44):
                    self.window(x, y, 1.73, 1.95, white, walnut)
        return (-9, -4.43, 0.19, 9, 7, 9.87)

    def beach_bar_shack(self):
        B = self.box
        tin = "tin", "fff6e5"
        pine = "wood", "ba956e"
        jade = "paint", "358883"
        self.base(10.16, 13.94, ("sand", "eddbb8"))
        B(red, 0, 2.23, 2.34, 8, 3.89, 7.42)
        B(pine, 0, 0.29, 1.25, 8.65, 0.36, 10.35)
        self.gable(0, 2.34, 8.36, 8.08, 4.19, 2.3, red, tin, pine)
        # Frame the serving hatch and wrap a battered tin canopy around the porch.
        self.beam(tin, (0, 4.19, -1.3), (0, 3.29, -4.18), 0.15, 9.25)
        B(jade, 0, 3.21, -4.15, 9.3, 0.19, 0.17)
        for x in row(4.24, 5):
            self.post(x, 0.4, -3.78, 2.91, 0.164, pine)
            if not self.level:
                self.beam(pine, (x, 3.22, -4.24), (x, 4.12, -1.24), 0.128)
                for s in S:
                    if abs(x + s * 0.54) < 4.45:
                        self.beam(
                            pine, (x, 2.64, -3.78), (x + s * 0.54, 3.24, -3.78), 0.105
                        )
        B(teak, 0, 0.206, -4.13, 1.97, 0.19, 0.48)
        for s in S:
            with self.wall(4 * s, 2.34, s):
                for x in (-2.28, 0, 2.28):
                    self.window(x, 2.32, 1.34, 1.41, pine, jade)
                B(("fish", "ffffff"), 0, 3.61, -0.098, 2.53, 0.76, 0.12)
            B(jade, s * 2.61, 1.024, -3.74, 3.09, 1.07, 0.12)
            B(pine, s * 2.66, 1.59, -3.78, 3.26, 0.14, 0.57)
            B(("fish", "ffffff"), s * 2.63, 1.02, -3.84, 1.81, 0.79, 0.1)
            with self.wall(0, -1.383):
                self.window(s * 2.44, 2.24, 2.65, 1.71, pine, None, 4)
                B(oak, s * 2.44, 1.39, -0.26, 2.92, 0.17, 0.58)
            self.plant(s * 4.26, 0.11, -4.57, 0.69)
            for z in (-1.66, 1.27, 4.67):
                self.plant(s * 4.47, 0.11, z, 0.67, False)
            # Trestle tables with angled legs and individually planked seats.
            with self.wall(s * 2.47, -5.47):
                for t in S:
                    B(teak, 0, 0.52, 0.68 * t, 2.34, 0.12, 0.34)
                    B(oak, 0, 0.956, 0.193 * t, 2.32, 0.111, 0.374)
                    for u in S:
                        self.beam(
                            pine,
                            (0.74 * t, 0.12, 0.57 * u),
                            (0.74 * t, 0.92, -0.11 * u),
                            0.132,
                        )
                    B(pine, t * 0.74, 0.395, 0, 0.115, 0.13, 1.63)
        with self.wall(0, -1.39):
            self.window(0, 1.72, 1.36, 2.49, jade, None, 2, True)
        with self.wall(0, 6.057, 2):
            for x in row(2.65, 3):
                self.window(x, 2.24, 1.53, 1.65, pine, jade)
        for s in S:
            B(walnut, 2.31 * s, 4.15, -2.42, 0.17, 2.99, 0.23)
            self.beam(walnut, (2.31 * s, 5.39, -2.41), (2.31 * s, 4.13, -1.26), 0.125)
        B(oak, 0, 4.95, -2.55, 5.84, 1.72, 0.22)
        self.face(
            ("bar", "ffffff"),
            [
                (-2.81, 4.19, -2.67),
                (2.81, 4.19, -2.67),
                (2.81, 5.71, -2.67),
                (-2.81, 5.71, -2.67),
            ],
            -Z,
        )
        if not self.level:
            for i in range(4):
                points = [
                    (2.12 * (i + j / 8 - 2), 3.11 - 0.27 * sin(pi * j / 8), -4.18)
                    for j in range(9)
                ]
                for p, q in zip(points, points[1:]):
                    self.beam(black, p, q, 0.025)
                    B(("paint", "ffda77"), p[0], p[1] - 0.067, p[2], 0.079, 0.13, 0.079)
        return (-3.89, -1.25, 0.36, 3.89, 5.94, 4.1)

    def stilt_beach_house(self):
        B = self.box
        gray = "shake", "b5a896"
        cypress = "wood", "ac9880"
        aqua = "paint", "439da0"
        self.base(14.4, 21, ("sand", "dfd0b2"))
        for x in row(5.62, 5):
            for z in row(6.5, 5) + 1.67:
                B(cypress, x, 1.59, z, 0.354, 3.09, 0.354)
                B(walnut, x, 0.327, z, 0.414, 0.438, 0.414)
                if not self.level:
                    for s in S:
                        if abs(x + 0.82 * s) < 5.65:
                            self.beam(
                                cypress, (x, 1.94, z), (x + 0.82 * s, 2.93, z), 0.175
                            )
        for s in S:
            for z in (-4.83, 1.67):
                for i in range(2):
                    self.beam(
                        cypress,
                        (s * 5.62, 0.5, z + 3.25 * i),
                        (s * 5.62, 2.89, z + 3.25 * (i + 1)),
                        0.17,
                    )
                    self.beam(
                        cypress,
                        (s * 5.62, 2.89, z + 3.25 * i),
                        (s * 5.62, 0.5, z + 3.25 * (i + 1)),
                        0.17,
                    )
        B(gray, 0, 6.18, 2.93, 11.27, 5.92, 10.54)
        for y in [3.11, 6.12]:
            B(cypress, 0, y, 1.68, 11.95, 0.32, 13.65)
            B(white, 0, y + 0.11, 1.68, 12.06, 0.16, 13.74)
            for x in (-5.64, -3.24, -1.04, 1.04, 3.24, 5.64):
                self.post(x, y + 0.16, -4.91, 2.91, 0.191, white)
            for s in S:
                for x, w in [(4.44, 2.4), (2.14, 2.2)]:
                    self.rail(s * x, y + 0.183, -4.91, w, white, True)
                with self.wall(s * 5.64, -3.63, s):
                    self.rail(0, y + 0.16, 0, 2.57, white, True)
                with self.wall(s * 5.64, 2.93, s):
                    for x in row(3.93, 4):
                        self.window(x, y + 1.58, 1.25, 1.78, white, blue)
                self.plant(s * 5.08, y + 0.17, -4.17, 0.72)
            if y > 5:
                self.rail(0, y + 0.18, -4.91, 2.08, white, True)
            with self.wall(0, -2.35):
                for x in (-4.31, -2.21, 2.21, 4.31):
                    self.window(x, y + 1.62, 1.21, 1.76, white, aqua)
                self.window(0, y + 1.41, 1.34, 2.45, aqua, None, 2, True)
                for s in S:
                    self.lantern(s * 0.96, y + 1.91)
            with self.wall(0, 8.21, 2):
                for x in row(4.12, 4):
                    self.window(x, y + 1.62, 1.46, 1.86, white, blue)
        self.roof(0, 1.61, 13.13, 14.81, 9.32, 2.67, silver, 1.44)
        self.gable(0, -3.86, 3.45, 3.62, 9.65, 1.53, gray, silver, white)
        B(("shutter", "436d71"), 0, 9.82, -5.688, 1.43, 0.77, 0.075)
        B(white, 0, 9.36, -5.71, 1.68, 0.125, 0.19)
        self.steps(0, -5.18, 2.02, 3.31, 17, 0.295, cypress)
        for s in S:
            for x in (2.05, 3.48, 4.84, 5.92):
                self.plant(
                    s * x,
                    0.11,
                    -5.85 + 0.39 * sin(x * s),
                    0.88 + 0.27 * cos(2 * x * s),
                    False,
                )
                if not self.level:
                    self.plant(s * (x - 0.22), 0.11, -6.51, 0.65, False)
            for k in range(5):
                self.plant(
                    s * (5.02 + 0.36 * k),
                    0.11,
                    -7.32 - 0.47 * k,
                    0.78 + 0.18 * sin(k),
                    False,
                )
            for z in (-3.78, -0.68, 2.68, 5.31, 7.91):
                self.plant(s * 6.37, 0.11, z, 0.78, False)
        # A rack of longboards against the front pilings.
        B(cypress, 3.95, 1.11, -5.08, 3.36, 0.16, 0.19)
        for x, color in [(3.12, "ee8656"), (3.83, "59bdb4"), (4.54, "f7c049")]:
            count = 18 if self.level == 0 else 8

            def rail(i):
                theta = i * pi / count
                return np.array(
                    [x, 0.16 + 1.24 * (1 - cos(theta)), -5.41 - 0.17 * cos(theta)]
                ), 0.327 * sin(theta) ** 0.67

            for i in range(count):
                a, w = rail(i)
                b, v = rail(i + 1)
                points = [a - w * X, a + w * X, b + v * X, b - v * X]
                if i == 0:
                    points.pop(0)
                if i == count - 1:
                    points.pop()
                for side in S:
                    self.face(("paint", color), points, Z * side)
            self.beam(white, (x, 0.19, -5.59), (x, 2.605, -5.245), 0.032)
        return (-5.5, -2.21, 3.34, 5.5, 8.1, 9.03)


def main():
    path = ROOT / "manifest.json"
    manifest = json.loads(path.read_text())
    bake(ROOT / "building")
    for key, item in manifest["assets"].items():
        if item.get("pool") != "30a":
            continue
        name = key.removeprefix("building_")
        for lod, tier in enumerate(("file", "far", "far2")):
            model = House(lod)
            x, z, y, x1, z1, y1 = getattr(model, name)()
            count, offset, scale = model.export(ROOT / item[tier], item["size"])
            print(item[tier], count, flush=True)
            item["tris" if not lod else tier + "_tris"] = count
            if not lod:
                item.update(
                    backend="coastal",
                    license="Original project geometry and procedural PBR textures; see CREDITS.md",
                )
                lo, hi = (np.array([[x1, y, z], [x, y1, z1]]) - offset) * scale
                item["occluder"] = {
                    axis + str(i): round(float(v), 3)
                    for axis, a, b in zip("xzy", lo[[0, 2, 1]], hi[[0, 2, 1]])
                    for i, v in enumerate([a, b])
                }
    path.write_text(json.dumps(manifest, indent=1) + "\n")


if __name__ == "__main__":
    main()
