"""raw.glb -> retopo.glb: clean QUAD topology at the game budget (stage 4b).

The Meshy "Smart Topology" equivalent for batch runs: voxel-manifold first
(mandatory — quadriflow stalls on Hunyuan's raw surface-net input, learned the
hard way in prep_lod), then Blender's native QuadriFlow remesh to the target,
then Smart UV so the mesh is bake/export ready. Orientation is left untouched
(the paint/refine stages need the mesh in the pose the concept image shows).

Budget arithmetic: assets.json `faces` is a TRIANGLE budget (glTF triangulates
on export), so the quad target is faces//2. A quad mesh at the same triangle
budget keeps far more shape than a collapse-decimated tri soup.

  run.sh retopo.py <out_dir> [--faces N] [--preview] [ids...]

--faces overrides the spec budget for every listed id (A/B runs, foreign specs).
Prints RETOPO <id> ... per asset; gate on artifacts, not the exit code.
"""
import json
import math
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import cs_common as cs  # noqa: E402

SMART_ANGLE_LIMIT = math.radians(66)
ISLAND_MARGIN = 0.005


def smart_uv(obj) -> None:
    """Non-overlapping UVs, headless-safe (same call shape as bake_bridge)."""
    for o in cs.bpy.context.scene.objects:
        o.select_set(False)
    obj.select_set(True)
    cs.bpy.context.view_layer.objects.active = obj
    cs.bpy.ops.object.mode_set(mode="EDIT")
    cs.bpy.ops.mesh.select_all(action="SELECT")
    cs.bpy.ops.uv.smart_project(angle_limit=SMART_ANGLE_LIMIT, island_margin=ISLAND_MARGIN)
    cs.bpy.ops.object.mode_set(mode="OBJECT")
    if obj.data.uv_layers.active is None:
        raise RuntimeError("smart_uv produced no UV layer")


def quadriflow(obj, target_quads: int) -> bool:
    """True if the mesh actually got retopologiced. Blender 5's QuadriFlow
    silently CANCELs on high-genus voxel meshes — always check the return."""
    for o in cs.bpy.context.scene.objects:
        o.select_set(False)
    obj.select_set(True)
    cs.bpy.context.view_layer.objects.active = obj
    ret = None
    try:
        ret = cs.bpy.ops.object.quadriflow_remesh(mode="FACES", target_faces=max(4, target_quads),
                                                  use_mesh_symmetry=False,
                                                  use_preserve_sharp=False,
                                                  use_preserve_boundary=False)
    except RuntimeError:
        # high-genus shells raise instead of returning CANCELLED
        return False
    return ret == {"FINISHED"} and len(obj.data.polygons) <= target_quads * 1.15


def _split_loose(obj) -> list:
    cs.bpy.ops.object.mode_set(mode="EDIT")
    cs.bpy.ops.mesh.select_all(action="SELECT")
    cs.bpy.ops.mesh.separate(type="LOOSE")
    cs.bpy.ops.object.mode_set(mode="OBJECT")
    return [o for o in cs.bpy.context.scene.objects if o.type == "MESH"]


def quad_retopo(d: Path, asset: str, budget: int, obj) -> bool:
    """QuadriFlow with fallbacks: whole mesh @420-voxel -> whole @200-voxel
    (coarser grid collapses small handles, drops genus) -> per-island.
    False = degraded (caller keeps the decimate lane for this asset)."""
    target = max(4, budget // 2)
    if quadriflow(obj, target):
        return obj
    # retry from a coarser voxelization
    cs.reset_scene()
    obj = cs.join_meshes(cs.import_glb(d / "raw.glb"), asset)
    cs.clean(obj)
    cs.make_manifold(obj, resolution=200)
    cs.clean(obj)
    cs.smooth(obj)
    if quadriflow(obj, target):
        print(f"RETOPO {asset} note: needed coarse-voxel retry")
        return obj
    # per-island: each shell gets its QF shot with a share of the budget
    for o in cs.bpy.context.scene.objects:
        o.select_set(o is obj)
    cs.bpy.context.view_layer.objects.active = obj
    shells = _split_loose(obj)
    total = sum(cs.tri_count(s) for s in shells) or 1
    ok = 0
    for s in shells:
        share = max(8, round(target * cs.tri_count(s) / total))
        if quadriflow(s, share):
            ok += 1
    if ok == len(shells) and shells:
        for o in cs.bpy.context.scene.objects:
            o.select_set(o in shells)
        cs.bpy.context.view_layer.objects.active = shells[0]
        cs.bpy.ops.object.join()
        print(f"RETOPO {asset} note: per-island quad retopo ({len(shells)} shells)")
        return shells[0]
    return None


args = cs.script_args()
out_dir = Path(args[0])
preview = "--preview" in args
faces_override = None
if "--faces" in args:
    faces_override = int(args[args.index("--faces") + 1])
spec_path = HERE.parent / "gen" / "assets.json"
spec = {a["id"]: a for a in json.loads(spec_path.read_text())["generated"]}
ids = []
skip_value = False
for a in args[1:]:
    if skip_value:
        skip_value = False
        continue
    if a.startswith("--"):
        skip_value = a == "--faces"
        continue
    ids.append(a)
if not ids:
    ids = list(spec)

for asset in ids:
    d = out_dir / asset
    if not (d / "raw.glb").exists():
        print(f"RETOPO {asset} MISSING raw.glb")
        continue
    budget = faces_override or spec.get(asset, {}).get("faces")
    if not budget:
        print(f"RETOPO {asset} NO BUDGET (not in spec, no --faces)")
        continue
    cs.reset_scene()
    obj = cs.join_meshes(cs.import_glb(d / "raw.glb"), asset)
    n0 = cs.tri_count(obj)
    cs.clean(obj)
    cs.make_manifold(obj)
    cs.clean(obj)
    cs.smooth(obj)
    obj = quad_retopo(d, asset, budget, obj)
    if obj is None:
        print(f"RETOPO_DEGRADED {asset} quadriflow failed all fallbacks — keep decimate lane")
        continue
    for poly in obj.data.polygons:
        poly.use_smooth = True
    smart_uv(obj)
    quads = sum(1 for p in obj.data.polygons if len(p.vertices) == 4)
    quads_pct = 100.0 * quads / max(1, len(obj.data.polygons))
    tris = cs.tri_count(obj)
    cs.export_glb(d / "retopo.glb", [obj])
    lo, hi = cs.bbox(obj)
    size = hi - lo
    print(f"RETOPO {asset} tris {n0}->{tris} quads={quads_pct:.0f}% budget={budget} "
          f"islands={len(cs.islands(obj))} size=({size.x:.2f},{size.y:.2f},{size.z:.2f})")
    if preview:
        cs.render_views([obj], str(d / "retopo_preview.png"))
