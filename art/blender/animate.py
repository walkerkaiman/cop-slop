"""rigged.glb (UniRig) -> animated pawn in assets/models/character/<id>.glb.

Puts the pawn on the Universal Animation Library skeleton (cs_rig.py), then
loads the clips its assets.json entry names: {"game_clip": "Library_Clip"} or
{"game_clip": "@procedural"}. Renders the rest pose and a mid-frame of each clip.

  run.sh animate.py <gen_out_dir> <models_dir> [ids...]
"""
import json
import math
import sys
from pathlib import Path

import bpy
from mathutils import Matrix

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import cs_common as cs  # noqa: E402
import cs_rig  # noqa: E402

args = cs.script_args()
gen_out, models = Path(args[0]), Path(args[1])
spec = {a["id"]: a for a in json.loads((HERE.parent / "gen" / "assets.json").read_text())["generated"]
        if a["group"] == "character"}
ids = args[2:] or list(spec)
manifest_path = models / "manifest.json"
manifest = json.loads(manifest_path.read_text())

for asset in ids:
    a, d = spec[asset], gen_out / asset
    if not (d / "rigged.glb").exists():
        print(f"ANIMATE {asset} MISSING rigged.glb (gen_assets.py --stage rig)")
        continue
    cs.reset_scene()
    bpy.context.scene.render.fps = cs_rig.FPS
    library, authored_height = cs_rig.load_library(gen_out / "ual")

    imported = cs.import_glb(d / "rigged.glb")
    unirig = next(o for o in imported if o.type == "ARMATURE")
    mesh = next(o for o in imported if o.type == "MESH" and o.vertex_groups)
    for obj in [o for o in imported if o not in (unirig, mesh)]:
        bpy.data.objects.remove(obj)
    mesh.name = mesh.data.name = asset

    # real metres, feet on the ground, centred; both objects, then baked in
    lo, hi = cs.bbox(mesh)
    k = float(a["fit"]["m"]) / (hi.z - lo.z)
    move = Matrix.Scale(k, 4) @ Matrix.Translation((-(lo.x + hi.x) / 2, -(lo.y + hi.y) / 2, -lo.z))
    for obj in {unirig, mesh} if mesh.parent is None else {unirig}:
        obj.matrix_world = move @ obj.matrix_world
    bpy.context.view_layer.update()
    bpy.ops.object.select_all(action="DESELECT")
    for obj in (unirig, mesh):
        obj.select_set(True)
    bpy.context.view_layer.objects.active = unirig
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)

    names = cs_rig.map_unirig(unirig)
    joints = cs_rig.conform(unirig, mesh, names, library)
    bpy.data.objects.remove(unirig)
    scale = float(a["fit"]["m"]) / authored_height
    # leg length ratio pawn/mannequin: how far library pelvis travel should carry this pawn
    travel = joints["thigh_l"].z / (library.matrix_world @ library.data.bones["thigh_l"].head_local).z
    cs_rig.fit(library, joints, scale)
    cs_rig.bind(mesh, library, names)

    actions = {}
    for clip, source in a["clips"].items():
        if source.startswith("@"):
            actions[clip] = cs_rig.procedural_clip(library, clip, source[1:], float(a["fit"]["m"]))
        else:
            actions[clip] = cs_rig.library_clip(clip, source, travel)
        cs_rig.push(library, actions[clip])

    # the library faces +Z in glTF; one turned root makes the pawn face Godot -Z like every vehicle
    root = bpy.data.objects.new(asset, None)
    bpy.context.scene.collection.objects.link(root)
    root.rotation_euler = (0, 0, math.pi)
    library.parent = root
    bpy.context.view_layer.update()

    lo, hi = cs.bbox(mesh)
    entry = {"group": "character", "file": f"character/{asset}.glb",
             "size": [round(hi.x - lo.x, 3), round(hi.z, 3), round(hi.y - lo.y, 3)],
             "tris": cs.tri_count(mesh), "skeleton": "Quaternius Universal Animation Library (CC0)",
             "clips": {clip: {"source": source, "frames": int(actions[clip].frame_range[1])}
                       for clip, source in a["clips"].items()},
             "bones": [b.name for b in library.data.bones]}
    cs.export_glb(models / "character" / f"{asset}.glb", [root, library, mesh], animations=True)
    manifest["assets"][asset] = entry
    manifest_path.write_text(json.dumps(manifest, indent=1) + "\n")
    print(f"ANIMATE {asset} joints={len(joints)}/{len(names)} travel={travel:.3f} scale={scale:.3f} clips={list(actions)}")

    library.animation_data.use_nla = False          # exported; show the rest pose, then one frame per clip
    library.animation_data.action = None
    cs_rig.reset_pose(library)
    bpy.context.view_layer.update()
    cs.render_views([mesh], str(d / "final_preview.png"))
    for clip, action in actions.items():
        cs_rig.hold(library, action, action.frame_range[1] * 0.4)
        cs.render_views([mesh], str(d / f"pose_{clip}.png"), views=("front34", "right"))
