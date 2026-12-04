"""First-pass asset generation: Krea2 concept -> rembg -> Hunyuan3D mesh -> Hunyuan3D-Paint.

Runs on the local ComfyUI farm through blender-image-sculpt's farm_client
(run with that repo's venv python and PYTHONPATH). Resumable: any artifact
already on disk is skipped. GEN_SKIP_GPU=1 stops before the first farm call
(CPU smoke of argument/template resolution).

  python gen_assets.py [--only id,id] [--group g] [--stage concept|mesh|paint|rig|all] [--seed N]

concept+mesh run on the ComfyUI farm; paint runs the Hunyuan3D-2.1 checkout
directly on a free GPU and needs lod.glb (art/blender/prep_lod.py) first, so
"all" means concept+mesh only. rig runs UniRig on the characters' rig_input.glb
(art/blender/refine.py), also on a free GPU.
"""
from __future__ import annotations

import argparse
import asyncio
import json
import os
import sys
import time
import zlib
from pathlib import Path

from studio import farm_client
from studio.auto_rig import UniRigRunner
from studio.auto_texture import TextureError, TextureRunner
from studio.intake import strip_background

HERE = Path(__file__).resolve().parent
OUT = HERE / "out"
SIZE = int(os.environ.get("GEN_CONCEPT_SIZE", "1024"))
GPU_WAIT_S = float(os.environ.get("GEN_GPU_WAIT_S", "120"))


def seed_for(asset_id: str, base: int) -> int:
    return (zlib.crc32(asset_id.encode()) + base) % (2**31)


async def concept(client, asset: dict, d: Path, seed: int) -> None:
    raw, cut = d / "concept.png", d / "concept_rgba.png"
    if not raw.exists():
        framing = asset.get("framing")
        prompt = f"{asset['prompt']}, {framing}" if framing else farm_client.augmented_prompt(asset["prompt"])
        graph = farm_client.load_template("concept-krea2.json", PROMPT=json.dumps(prompt)[1:-1],
                                          SEED=str(seed), WIDTH=str(SIZE), HEIGHT=str(SIZE))
        graph = farm_client.apply_lora(graph, None)
        entry = await client.wait(await client.submit(graph))
        img = client.output_images(entry)[0]
        await client.download(client.view_url(img), raw)
    if not cut.exists():
        cut.write_bytes(strip_background(raw.read_bytes()))


async def mesh(client, asset: dict, d: Path, seed: int) -> None:
    glb = d / "raw.glb"
    if glb.exists():
        return
    name = await client.upload_image(d / "concept_rgba.png", name=f"copslop_{asset['id']}.png")
    graph = farm_client.load_template("hunyuan3d-image-to-mesh.json", IMAGE_PATH=name, SEED=str(seed))
    entry = await client.wait(await client.submit(graph), timeout=1200)
    got = await client.fetch_first(entry, d, ".glb")
    if got is None:
        raise RuntimeError(f"{asset['id']}: farm returned no GLB")
    got.rename(glb)


async def paint(asset: dict, d: Path) -> None:
    out = d / "painted.glb"
    if out.exists():
        return
    # stage 4b quad lane when the entry opts in (see PIPELINE.md A/B verdict)
    base = d / "retopo.glb" if asset.get("retopo") else d / "lod.glb"
    if not base.exists():
        stage = "retopo.py" if base.name == "retopo.glb" else "prep_lod.py"
        raise RuntimeError(f"{asset['id']}: {base.name} missing (run art/blender/{stage})")
    # the previous paint's VRAM takes a few seconds to drain; a "no free GPU"
    # right after it is a wait, not a failure
    deadline = time.monotonic() + GPU_WAIT_S
    while True:
        try:
            got = await asyncio.to_thread(TextureRunner().run, base, d / "concept_rgba.png", d)
            break
        except TextureError as e:
            if "No GPU is free" not in str(e) or time.monotonic() > deadline:
                raise
            await asyncio.sleep(5)
    Path(got).rename(out)


async def rig(asset: dict, d: Path) -> None:
    out = d / "rigged.glb"
    if out.exists():
        return
    if not (d / "rig_input.glb").exists():
        raise RuntimeError(f"{asset['id']}: rig_input.glb missing (run art/blender/refine.py)")
    got = await asyncio.to_thread(UniRigRunner().run, d / "rig_input.glb", d)
    Path(got).rename(out)


async def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--only", default="")
    ap.add_argument("--group", default="", help="only this assets.json group (vehicle, building, ...)")
    ap.add_argument("--stage", default="all", choices=["concept", "mesh", "paint", "rig", "all"])
    ap.add_argument("--seed", type=int, default=0)
    args = ap.parse_args()

    assets = json.loads((HERE / "assets.json").read_text())["generated"]
    only = {s for s in args.only.split(",") if s}
    unknown = only - {a["id"] for a in assets}
    if unknown:
        print(f"unknown asset ids: {sorted(unknown)}")
        return 2
    assets = [a for a in assets if (not only or a["id"] in only) and (not args.group or a["group"] == args.group)]

    # resolve both templates up front so a token/template bug fails before any GPU work
    farm_client.apply_lora(farm_client.load_template("concept-krea2.json", PROMPT="x", SEED="1",
                                                     WIDTH=str(SIZE), HEIGHT=str(SIZE)), None)
    farm_client.load_template("hunyuan3d-image-to-mesh.json", IMAGE_PATH="x.png", SEED="1")
    print(f"{len(assets)} assets, stage={args.stage}, out={OUT}", flush=True)
    if os.environ.get("GEN_SKIP_GPU") == "1":
        print("GEN_SKIP_GPU=1: resolution OK, stopping before the farm")
        return 0

    failed = []
    if args.stage in ("paint", "rig"):
        if args.stage == "rig":
            assets = [a for a in assets if a["group"] == "character"]
        for a in assets:
            t = time.monotonic()
            try:
                await (paint if args.stage == "paint" else rig)(a, OUT / a["id"])
                print(f"[{args.stage}] {a['id']} ok {time.monotonic() - t:.0f}s", flush=True)
            except Exception as e:  # noqa: BLE001 — one bad asset must not sink the batch
                failed.append((args.stage, a["id"]))
                print(f"[{args.stage}] {a['id']} FAILED: {e!r}", flush=True)
        print(f"done; failed={failed}", flush=True)
        return 1 if failed else 0

    if not farm_client.start(wait_ready=180.0):
        print("farm did not come up")
        return 3
    client = farm_client.ComfyClient()
    # all concepts first, then all meshes: the farm swaps models once, not per asset
    stages = [s for s in ("concept", "mesh") if args.stage in (s, "all")]
    for stage in stages:
        for a in assets:
            d = OUT / a["id"]
            d.mkdir(parents=True, exist_ok=True)
            t = time.monotonic()
            try:
                await (concept if stage == "concept" else mesh)(client, a, d, seed_for(a["id"], args.seed))
                print(f"[{stage}] {a['id']} ok {time.monotonic() - t:.0f}s", flush=True)
            except Exception as e:  # noqa: BLE001 — one bad asset must not sink the batch
                failed.append((stage, a["id"]))
                print(f"[{stage}] {a['id']} FAILED: {e!r}", flush=True)
    print(f"done; failed={failed}", flush=True)
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(asyncio.run(main()))
