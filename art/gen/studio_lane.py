#!/usr/bin/env python3
"""Drive Mesh Studio (:8772) for Cop Slop assets: concept -> master -> game copy.

Stages (resumable, per asset id from gen/assets.json):
  concept  POST /api/intake/concept with "<prompt>, <framing>"; variants are
           copied to out/<id>/concepts/v<N>.png and the intake record to
           out/<id>/intake.json (intake ids live in the studio's memory —
           do not restart sculpt-studio.service between concept and mesh).
  mesh     approve the picked variant (--pick id=N), POST /sessions/from_mesh
           with the asset's backend (entry "backend", default from the
           server), then /game-mesh at the entry "faces" budget; fetches
           master/master.glb -> raw.glb and the game copy -> painted.glb.

Usage:
  python art/gen/studio_lane.py concept --only a,b
  python art/gen/studio_lane.py mesh --pick a=2,b=0
"""
from __future__ import annotations

import argparse
import base64
import json
import os
import shutil
import sys
import time
import urllib.error
import urllib.request
from pathlib import Path

HERE = Path(__file__).resolve().parent
OUT = HERE / "out"
BASE = os.environ.get("MESH_STUDIO_URL", "http://127.0.0.1:8772/sculpt")


def api(method: str, path: str, body: dict | None = None, timeout: float = 3600):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"})
    try:
        with urllib.request.urlopen(req, timeout=timeout) as r:
            return json.loads(r.read() or b"{}")
    except urllib.error.HTTPError as e:
        raise StudioError(f"{method} {path} -> {e.code}: {e.read().decode()[:800]}")


class StudioError(RuntimeError):
    """A studio route answered non-2xx (body carries the real cause)."""


def fetch(path: str, dest: Path) -> None:
    dest.parent.mkdir(parents=True, exist_ok=True)
    with urllib.request.urlopen(BASE + path, timeout=600) as r, open(dest, "wb") as f:
        shutil.copyfileobj(r, f)
    if not dest.read_bytes()[:4] == b"glTF":
        raise SystemExit(f"{dest} is not a GLB")


def entries(only: set[str]) -> list[dict]:
    spec = json.loads((HERE / "assets.json").read_text())
    picked = [a for a in spec["generated"] if a["id"] in only]
    missing = only - {a["id"] for a in picked}
    if missing:
        raise SystemExit(f"unknown asset ids: {sorted(missing)}")
    return picked


def concept(a: dict) -> None:
    d = OUT / a["id"]
    prompt = ", ".join(p for p in (a["prompt"], a.get("framing", "")) if p)
    t = time.time()
    res = api("POST", "/api/intake/concept", {"prompt": prompt,
                                              "boosts": a.get("boosts") or None})
    cdir = d / "concepts"
    if cdir.exists():
        shutil.rmtree(cdir)
    cdir.mkdir(parents=True)
    for i, v in enumerate(res.get("variants", [])):
        # the public response carries the render inline (no server paths)
        if v.get("image_b64"):
            (cdir / f"v{i}.png").write_bytes(base64.b64decode(v["image_b64"]))
    slim = {**res, "variants": [{k: val for k, val in v.items() if k != "image_b64"}
                                for v in res.get("variants", [])]}
    (d / "intake.json").write_text(json.dumps(slim, indent=1, default=str))
    print(f"CONCEPT {a['id']} intake={res['intake_id']} "
          f"variants={len(res.get('variants', []))} {time.time() - t:.0f}s", flush=True)


def mesh(a: dict, pick: int) -> None:
    d = OUT / a["id"]
    rec = json.loads((d / "intake.json").read_text())
    iid = rec["intake_id"]
    api("POST", "/api/intake/approve", {"intake_id": iid, "variant_index": pick})
    body = {"intake_id": iid, "variant_index": pick, "name": a["id"],
            "has_face": False}
    if a.get("backend"):
        body["backend"] = a["backend"]
    t = time.time()
    # BLIP-3D runs with a fresh random seed per call; some seeds OOM in the
    # mesh decode on a 24 GiB card — retry the generation, not the pipeline
    for attempt in range(1, 4):
        try:
            res = api("POST", "/api/sessions/from_mesh", body)
            break
        except StudioError as exc:
            if "blip3d_failed" not in str(exc) or attempt == 3:
                raise
            print(f"RETRY {a['id']} attempt {attempt}: {str(exc)[:200]}", flush=True)
            time.sleep(20)
    sid = res["session"]["id"]
    print(f"MASTER {a['id']} sid={sid} {time.time() - t:.0f}s", flush=True)
    if a.get("decimate", True):
        t = time.time()
        gm = api("POST", f"/api/sessions/{sid}/game-mesh",
                 {"category": "environment", "budget": int(a["faces"]),
                  "smooth": a.get("smooth")})
        print(f"GAME {a['id']} {json.dumps(gm.get('game_mesh', {}))[:300]} "
              f"{time.time() - t:.0f}s", flush=True)
    finish(a, sid, iid, pick, body.get("backend", "server-default"))


def regame(a: dict) -> None:
    """Re-derive the game copy from the existing master (budget/smooth
    changed in assets.json); force=true re-bakes."""
    d = OUT / a["id"]
    meta = json.loads((d / "session.json").read_text())
    t = time.time()
    gm = api("POST", f"/api/sessions/{meta['sid']}/game-mesh",
             {"category": "environment", "budget": int(a["faces"]),
              "smooth": a.get("smooth"), "force": True})
    print(f"REGAME {a['id']} {json.dumps(gm.get('game_mesh', {}))[:200]} "
          f"{time.time() - t:.0f}s", flush=True)
    finish(a, meta["sid"], meta["intake_id"], meta["pick"], meta["backend"])


def finish(a: dict, sid: str, iid: str, pick: int, backend: str) -> None:
    d = OUT / a["id"]
    sess = api("GET", f"/api/sessions/{sid}")
    sess = sess.get("session", sess)
    fetch(f"/api/sessions/{sid}/files/master/master.glb", d / "raw.glb")
    if a.get("decimate", True):
        game_rel = sess.get("source_mesh") or "game/game.glb"
        fetch(f"/api/sessions/{sid}/files/{game_rel}", d / "painted.glb")
    else:  # no decimation: the master IS the game mesh
        game_rel = "master/master.glb"
        shutil.copyfile(d / "raw.glb", d / "painted.glb")
    (d / "session.json").write_text(json.dumps(
        {"sid": sid, "intake_id": iid, "pick": pick, "game": game_rel,
         "backend": backend}, indent=1))
    print(f"FETCHED {a['id']} raw+painted <- {sid}/{game_rel}", flush=True)


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("stage", choices=["concept", "mesh", "regame"])
    ap.add_argument("--only", default="")
    ap.add_argument("--pick", default="", help="id=N,id=N (mesh stage)")
    args = ap.parse_args()
    picks = dict(kv.split("=") for kv in args.pick.split(",") if kv)
    ids = set(filter(None, args.only.split(","))) or set(picks)
    if not ids:
        raise SystemExit("--only or --pick required")
    for a in entries(ids):
        if args.stage == "concept":
            concept(a)
        elif args.stage == "regame":
            regame(a)
        else:
            mesh(a, int(picks[a["id"]]))


if __name__ == "__main__":
    sys.exit(main())
