#!/usr/bin/env python3
"""Where is the sun in an equirect .hdr, and how bright is the sky around it?

    python3 art/probes/hdri_sun.py assets/hdri/*.hdr

Prints the DirectionalLight3D rotation (degrees) that makes Godot's sun agree
with the picture, so shadows fall away from the sun the player can see.
Needs numpy only (own Radiance RGBE reader)."""
import math
import sys

import numpy as np


def read_hdr(path: str) -> np.ndarray:
    data = open(path, "rb").read()
    end = data.index(b"\n\n") + 2
    line_end = data.index(b"\n", end)
    tok = data[end:line_end].split()
    h, w = int(tok[1]), int(tok[3])
    buf = np.frombuffer(data, dtype=np.uint8, offset=line_end + 1)
    out = np.empty((h, w, 4), dtype=np.uint8)
    pos = 0
    for y in range(h):
        if buf[pos] != 2 or buf[pos + 1] != 2:
            raise SystemExit(f"{path}: only new-style RLE scanlines are handled")
        pos += 4
        for c in range(4):
            x = 0
            while x < w:
                n = int(buf[pos]); pos += 1
                if n > 128:
                    n -= 128
                    out[y, x:x + n, c] = buf[pos]; pos += 1
                else:
                    out[y, x:x + n, c] = buf[pos:pos + n]; pos += n
                x += n
    scale = np.ldexp(1.0, out[..., 3].astype(np.int32) - 136)
    return out[..., :3].astype(np.float64) * scale[..., None]


def main() -> None:
    for path in sys.argv[1:]:
        im = read_hdr(path)
        h, w, _ = im.shape
        lum = im @ np.array([0.2126, 0.7152, 0.0722])
        # the sun = centroid of the brightest 0.05% of the sky, not one hot pixel
        thresh = np.quantile(lum, 0.9995)
        ys, xs = np.nonzero(lum >= thresh)
        wts = lum[ys, xs]
        ang = (xs + 0.5) / w * math.tau
        u = (math.atan2((np.sin(ang) * wts).sum(), (np.cos(ang) * wts).sum()) % math.tau) / math.tau
        v = float((ys * wts).sum() / wts.sum() + 0.5) / h
        elev = 90.0 - v * 180.0
        # Godot PanoramaSkyMaterial (measured with art/probes/sun_check.sh, not
        # assumed): u = 0.5 looks down +Z and u grows toward -X. A
        # DirectionalLight3D's own +Z points back at the sun, so yaw = -heading.
        heading = (u - 0.5) * 360.0
        yaw = -heading
        sin_el = np.sin((np.arange(h) + 0.5) / h * math.pi)[:, None]
        upper = slice(0, h // 2)
        sky = (im[upper] * sin_el[upper, :, None]).sum((0, 1)) / (sin_el[upper].sum() * w)
        horizon = im[int(h * 0.44):int(h * 0.5)].mean((0, 1))
        print(f"{path}\n  {w}x{h}  peak {lum.max():.1f}  sun elev {elev:.1f} deg, u {u:.3f}"
              f"\n  DirectionalLight3D.rotation_degrees = ({-elev:.1f}, {yaw:.1f}, 0)"
              f"\n  sky mean rgb {np.round(sky, 3).tolist()}  horizon rgb {np.round(horizon, 3).tolist()}")


if __name__ == "__main__":
    main()
