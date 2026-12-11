"""FAR-distance proxy for an undecimated building GLB (runtime LOD only).

  run.sh far_proxy.py <in.glb> <out.glb> <target_tris>

The shipped asset stays the full master; this proxy is shown only beyond
city_loader FAR_LOD_M. BLIP-3D masters are unwelded (verts ~ 0.85 x tris, split
at every tiny UV chart), so meshopt/Godot simplifiers stall at 45-60k tris.
Merge-by-distance welds positions while UVs stay per-loop, then Blender's
collapse decimate runs through the seams. Prints FAR_PROXY <tris>.
"""
import os
import sys
from pathlib import Path

import bmesh
import bpy

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import cs_common as cs  # noqa: E402

args = cs.script_args()
src, dst, target = args[:3]
target = int(target)
# optional 4th arg: drop loose islands under this many faces (debris/chart
# scraps that no collapse can remove; invisible at the far tier's range)
min_island = int(args[3]) if len(args) > 3 else 0
# optional 5th arg: weld distance in metres (cracks between BLIP-3D surface
# patches stop the collapse; a coarser weld closes them for far tiers)
weld = float(args[4]) if len(args) > 4 else 1e-4
cs.reset_scene()
objs = [o for o in cs.import_glb(src) if o.type == "MESH"]
for o in objs:
    bm = bmesh.new()
    bm.from_mesh(o.data)
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=weld)
    if min_island > 0:
        bm.faces.ensure_lookup_table()
        seen, drop = set(), []
        for f in bm.faces:
            if f.index in seen:
                continue
            stack, island = [f], []
            seen.add(f.index)
            while stack:
                g = stack.pop()
                island.append(g)
                for e in g.edges:
                    for h in e.link_faces:
                        if h.index not in seen:
                            seen.add(h.index)
                            stack.append(h)
            if len(island) < min_island:
                drop.extend(island)
        bmesh.ops.delete(bm, geom=drop, context="FACES")
        print(f"FAR_PROXY dropped {len(drop)} faces in islands < {min_island}", flush=True)
    bm.to_mesh(o.data)
    bm.free()
# collapse in passes: one ratio pass stalls on these meshes (topology checks
# reject most collapses late in a pass); re-running from the result digs on
for _pass in range(6):
    total = sum(cs.tri_count(o) for o in objs)
    if total <= target * 1.05:
        break
    for o in objs:
        mod = o.modifiers.new("far", "DECIMATE")
        mod.decimate_type = "COLLAPSE"
        mod.ratio = min(1.0, target / max(total, 1))
        mod.use_collapse_triangulate = True
        bpy.context.view_layer.objects.active = o
        bpy.ops.object.modifier_apply(modifier=mod.name)
    print(f"FAR_PROXY pass {_pass}: {total} -> {sum(cs.tri_count(o) for o in objs)}", flush=True)
bpy.context.view_layer.update()
cs.export_glb(dst, objs)
deg = bpy.context.evaluated_depsgraph_get()
out = sum(len(o.evaluated_get(deg).data.loop_triangles) for o in objs)
print(f"FAR_PROXY {out}", flush=True)
os._exit(0)
