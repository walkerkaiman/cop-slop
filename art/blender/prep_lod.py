"""raw.glb -> lod.glb: voxel-manifold, drop debris, smooth, decimate to the game budget.

Budget = the asset's "faces" in art/gen/assets.json, so the painted mesh is
already final game topology. Orientation is left untouched (the paint pass
needs the mesh in the pose the concept image shows).

  run.sh prep_lod.py <out_dir> [--preview] [ids...]
"""
import json
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import cs_common as cs  # noqa: E402

args = cs.script_args()
out_dir = Path(args[0])
preview = "--preview" in args
spec = {a["id"]: a for a in json.loads((HERE.parent / "gen" / "assets.json").read_text())["generated"]}
ids = [a for a in args[1:] if a != "--preview"] or list(spec)

for asset in ids:
    d = out_dir / asset
    if not (d / "raw.glb").exists():
        print(f"LOD {asset} MISSING raw.glb")
        continue
    cs.reset_scene()
    obj = cs.join_meshes(cs.import_glb(d / "raw.glb"), asset)
    n0 = len(obj.data.polygons)
    cs.clean(obj)
    cs.make_manifold(obj)
    cs.clean(obj)
    comps = cs.islands(obj)
    cs.smooth(obj)
    cs.decimate(obj, int(spec[asset]["faces"]))
    lo, hi = cs.bbox(obj)
    cs.export_glb(d / "lod.glb", [obj])
    size = hi - lo
    print(f"LOD {asset} tris {n0}->{cs.tri_count(obj)} islands={len(comps)} "
          f"size=({size.x:.2f},{size.y:.2f},{size.z:.2f})")
    if preview:
        cs.render_views([obj], str(d / "lod_preview.png"))
