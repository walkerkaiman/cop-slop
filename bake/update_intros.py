#!/usr/bin/env python3
"""Regenerate assets/video/intros/intros.json (the intro-video manifest).

The game reads intros.json at runtime — exported PCKs cannot be
directory-scanned, so the manifest IS the playlist. Run this after adding
or removing any .ogv in assets/video/intros/.

Usage: python3 bake/update_intros.py
"""
import json
import os

HERE = os.path.join(os.path.dirname(__file__), "..", "assets", "video", "intros")


def main() -> None:
    files = sorted(
        f for f in os.listdir(HERE)
        if f.lower().endswith(".ogv") and not f.startswith(".")
    )
    out = os.path.join(HERE, "intros.json")
    with open(out, "w") as f:
        json.dump(files, f, indent=1)
    print(f"[intros] {len(files)} clips -> {out}")
    for f in files:
        print("  ", f)


if __name__ == "__main__":
    main()
