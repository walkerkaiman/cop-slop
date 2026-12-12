#!/usr/bin/env python3
"""Distance-only proxies for undecimated building masters.

The 30A set ships the BLIP-3D master as-is (owner: no decimation step). Its
UVs are so fragmented that Godot's import LODs floor at ~35-47k tris, so a
city of them draws tens of millions of tris. This writes a FAR proxy per pool
building (art/blender/far_proxy.py: weld + collapse decimate to the entry's
"far_tris"; gltfpack -sp stalls at 45-60k on these unwelded masters) and
records it in the manifest as "far"; city_loader shows it only beyond FAR_LOD_M (visibility ranges), so
everything the player sees up close is still the full master.

  python art/gen/far_lod.py [--pool 30a] [--skip-build]
"""
import argparse
import json
import struct
import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
MODELS = ROOT / "assets" / "models"


def tris(glb: Path) -> int:
    b = glb.read_bytes()
    n = struct.unpack("<I", b[12:16])[0]
    j = json.loads(b[20:20 + n])
    return sum(j["accessors"][p["indices"]]["count"] // 3
               for m in j["meshes"] for p in m["primitives"])


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--pool", default="30a")
    ap.add_argument("--skip-build", action="store_true", help="only re-record existing proxies")
    a = ap.parse_args()
    spec = {e["id"]: e for e in json.loads((ROOT / "art/gen/assets.json").read_text())["generated"]}
    mpath = MODELS / "manifest.json"
    man = json.loads(mpath.read_text())
    for key, e in man["assets"].items():
        if e.get("pool") != a.pool:
            continue
        if e.get("backend") == "coastal":
            print(f"SKIP {key}: authored by art/gen/coastal.py")
            continue
        sp = spec.get(key.removeprefix("building_"), {})
        # two distance tiers: "far" (FAR_LOD_M) and "far2" (FAR2_LOD_M)
        for tier, default in (("far", 25000), ("far2", 6000)):
            target = int(sp.get(f"{tier}_tris", default))
            rel = e["file"].replace(".glb", f"_{tier}.glb")
            if not a.skip_build:
                subprocess.run(["bash", str(ROOT / "art/blender/run.sh"), "far_proxy.py",
                                str(MODELS / e["file"]), str(MODELS / rel), str(target)],
                               check=True, capture_output=True)
            e[tier] = rel
            e[f"{tier}_tris"] = tris(MODELS / rel)
            print(f"{tier.upper()} {key} {e['tris']} -> {e[f'{tier}_tris']} tris ({rel})")
    mpath.write_text(json.dumps(man, indent=1) + "\n")


if __name__ == "__main__":
    main()
