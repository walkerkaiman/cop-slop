"""Probe 2: does a coarser voxel grid let quadriflow survive high genus?"""
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import cs_common as cs  # noqa: E402

for asset, res in (("cop_interceptor", 200), ("cop_interceptor", 120),
                   ("palm_tree", 200), ("palm_tree", 120)):
    d = HERE.parent / "gen" / "out" / asset
    cs.reset_scene()
    obj = cs.join_meshes(cs.import_glb(d / "raw.glb"), asset)
    cs.clean(obj)
    cs.make_manifold(obj, resolution=res)
    cs.clean(obj)
    nV, nE, nF = len(obj.data.vertices), len(obj.data.edges), len(obj.data.polygons)
    print(f"PROBE {asset} res={res} voxel_polys={nF} chi={nV - nE + nF} islands={len(cs.islands(obj))}")
    cs.smooth(obj)
    ret = cs.bpy.ops.object.quadriflow_remesh(mode="FACES", target_faces=4000,
                                              use_mesh_symmetry=False,
                                              use_preserve_sharp=False,
                                              use_preserve_boundary=False)
    print(f"PROBE {asset} res={res} qf ret={ret} polys_after={len(obj.data.polygons)}")
