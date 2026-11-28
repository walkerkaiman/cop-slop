#!/usr/bin/env python3
"""Turn the flat dark window squares in the facade albedo into glass.

    python3 art/textures/facade_glass.py assets/textures/facade_mid-diff.jpg

Each pane gets a sky reflection (pale at the top, dark at the sill), a frame
line and a mullion; some get a half-drawn blind so the grid stops reading as
identical holes. Safe to rerun: the untouched original is kept next to this
script as *.orig.jpg and every run paints from that. Roughness is left alone -
glossy panes mirror the sky and blow out at gameplay distance."""
import os
import random
import sys

import numpy as np
from PIL import Image

WINDOW_LUMA = 0.25            # the baked panes are a flat ~0.19; walls start at ~0.4
SKY_TOP = np.array([0.42, 0.52, 0.62])
SKY_SILL = np.array([0.07, 0.09, 0.11])
FRAME = np.array([0.72, 0.70, 0.66])
BLIND = np.array([0.74, 0.71, 0.64])


def panes(mask: np.ndarray) -> list[tuple[int, int, int, int]]:
    """Bounding boxes of the window rectangles (runs of masked rows x columns)."""
    def runs(flags):
        out, start = [], None
        for i, on in enumerate(list(flags) + [False]):
            if on and start is None:
                start = i
            if not on and start is not None:
                out.append((start, i)); start = None
        return out
    boxes = []
    for y0, y1 in runs(mask.mean(1) > 0.05):
        for x0, x1 in runs(mask[y0:y1].mean(0) > 0.5):
            if x1 - x0 > 8 and y1 - y0 > 8:
                boxes.append((x0, y0, x1, y1))
    return boxes


def main() -> None:
    path = sys.argv[1]
    orig = os.path.join(os.path.dirname(os.path.abspath(__file__)), os.path.basename(path).replace(".jpg", ".orig.jpg"))
    if not os.path.exists(orig):
        Image.open(path).save(orig, quality=95)
    img = np.asarray(Image.open(orig).convert("RGB")).astype(np.float64) / 255.0
    mask = img.mean(2) < WINDOW_LUMA
    rng = random.Random(7)
    boxes = panes(mask)
    for x0, y0, x1, y1 in boxes:
        h, w = y1 - y0, x1 - x0
        t = np.linspace(0.0, 1.0, h)[:, None, None] ** 0.7
        glass = SKY_TOP * (1 - t) + SKY_SILL * t
        glass = np.repeat(glass, w, axis=1)
        glass *= 1.0 + 0.08 * np.linspace(-1, 1, w)[None, :, None]      # slight sideways falloff
        if rng.random() < 0.45:                                           # blind part-way down
            drop = int(h * rng.uniform(0.25, 0.7))
            glass[:drop] = BLIND * rng.uniform(0.8, 1.0)
            glass[:drop:4] *= 0.86                                        # slats
        fw = max(2, w // 28)
        glass[:fw] = glass[-fw:] = FRAME
        glass[:, :fw] = glass[:, -fw:] = FRAME
        glass[:, w // 2 - fw // 2: w // 2 + (fw + 1) // 2] = FRAME        # mullion
        sel = mask[y0:y1, x0:x1][..., None]
        img[y0:y1, x0:x1] = np.where(sel, glass, img[y0:y1, x0:x1])
    Image.fromarray((img.clip(0, 1) * 255).astype(np.uint8)).save(path, quality=88)
    print(f"{path}: {len(boxes)} panes repainted")


if __name__ == "__main__":
    main()
