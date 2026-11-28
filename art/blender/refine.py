"""painted.glb (+ raw.glb) -> game-ready GLB in assets/models/<group>/<id>.glb.

Per asset: bake a tangent normal map from the raw high-poly onto the painted
low-poly (flat panels shade clean again), turn it to face Godot -Z, scale to
real metres, put the origin at ground centre, then the group-specific pass:
  vehicle + "wheels": cut the fused wheels off, add clean spinning wheels
  character:          shared skeleton, auto weights, baked clips
Writes a lit preview sheet next to the GLB source and one manifest entry.

  run.sh refine.py <gen_out_dir> <models_dir> [ids...]
"""
import json
import math
import sys
from pathlib import Path

import bmesh
import bpy
from mathutils import Matrix

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import cs_common as cs  # noqa: E402
import cs_rig  # noqa: E402

args = cs.script_args()
gen_out, models = Path(args[0]), Path(args[1])
spec = {a["id"]: a for a in json.loads((HERE.parent / "gen" / "assets.json").read_text())["generated"]}
ids = args[2:] or list(spec)

HUNYUAN_FRONT_YAW = 180.0   # Hunyuan faces glTF +Z; Godot forward is -Z
TEX_SIZE = {"vehicle": 1024, "character": 1024, "prop": 1024}


def set_active(obj) -> None:
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj


def bake_normal_map(low, high, size: int):
    """Selected-to-active tangent normal bake, high -> low's existing UVs."""
    scene = bpy.context.scene
    scene.render.engine = "CYCLES"
    scene.cycles.device = "CPU"
    scene.cycles.samples = 1
    for poly in high.data.polygons:
        poly.use_smooth = True
    mat = low.data.materials[0]
    nodes, links = mat.node_tree.nodes, mat.node_tree.links
    img = bpy.data.images.new(f"{low.name}_normal", size, size, alpha=False)
    img.colorspace_settings.name = "Non-Color"
    tex = nodes.new("ShaderNodeTexImage")
    tex.image = img
    nodes.active = tex
    extent = max(cs.bbox(low)[1] - cs.bbox(low)[0])
    bpy.ops.object.select_all(action="DESELECT")
    high.select_set(True)
    low.select_set(True)
    bpy.context.view_layer.objects.active = low
    bpy.ops.object.bake(type="NORMAL", use_selected_to_active=True, cage_extrusion=extent * 0.012,
                        max_ray_distance=extent * 0.03, margin=8)
    nmap = nodes.new("ShaderNodeNormalMap")
    links.new(tex.outputs["Color"], nmap.inputs["Color"])
    links.new(nmap.outputs["Normal"], nodes["Principled BSDF"].inputs["Normal"])
    img.pack()
    return img


def shrink_textures(obj, size: int) -> None:
    for mat in obj.data.materials:
        for node in mat.node_tree.nodes:
            if node.type == "TEX_IMAGE" and node.image and node.image.size[0] > size:
                node.image.scale(size, size)
                node.image.pack()


def place(obj, yaw_deg: float, fit: dict) -> float:
    """Yaw, scale to real size, drop onto z=0 centred in x/y.

    Image-to-3D foreshortens vehicles along their length, so a fit that names
    both "height" and a length scales uniformly by height and then stretches
    the length only. Returns that length stretch (1.0 when uniform)."""
    obj.matrix_world = Matrix.Rotation(math.radians(yaw_deg), 4, "Z") @ obj.matrix_world
    set_active(obj)
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    lo, hi = cs.bbox(obj)
    size = hi - lo
    stretch = 1.0
    if "dims" in fit:               # every axis forced: [width, height, length]
        w, h, l = (float(v) for v in fit["dims"])
        obj.matrix_world = Matrix.Diagonal((w / size.x, l / size.y, h / size.z, 1.0))
        k = None
    elif "height" in fit and "m" in fit and fit["axis"] == "length":
        k = float(fit["height"]) / size.z
        stretch = float(fit["m"]) / (size.y * k)
    else:
        k = float(fit["m"]) / {"length": size.y, "height": size.z, "max": max(size)}[fit["axis"]]
    if k is not None:
        obj.matrix_world = Matrix.Diagonal((k, k * stretch, k, 1.0))
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    lo, hi = cs.bbox(obj)
    obj.matrix_world = Matrix.Translation((-(lo.x + hi.x) / 2, -(lo.y + hi.y) / 2, -lo.z))
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    return stretch


# ------------------------------------------------------------------ wheels
def find_wheels(body, stretch: float) -> list[dict]:
    """Locate the four fused wheels from their ground contact patches.
    Radius comes from the chord the tyre cuts at a known height above ground
    (chord measured along the length, so undo the length stretch)."""
    lo, hi = cs.bbox(body)
    height = hi.z
    verts = [v.co for v in body.data.vertices]
    patch = [c for c in verts if c.z < height * 0.03]
    wheels = []
    for sx in (-1, 1):
        for sy in (1, -1):
            pts = [c for c in patch if c.x * sx > 0 and c.y * sy > 0]
            if not pts:
                raise RuntimeError("wheel contact patch not found")
            yc = sum(c.y for c in pts) / len(pts)
            x_out = max(abs(c.x) for c in pts)
            zs = height * 0.07
            band = [c for c in verts if c.x * sx > 0 and abs(c.z - zs) < height * 0.012
                    and abs(c.y - yc) < height * 0.45 and abs(c.x) > x_out - 0.12]
            chord = (max(c.y for c in band) - min(c.y for c in band)) / 2 / stretch
            radius = (chord * chord + zs * zs) / (2 * zs)
            wheels.append({"sx": sx, "sy": sy, "x_out": x_out, "y": yc, "r": radius})
    r = sorted(w["r"] for w in wheels)[1:3]
    for w in wheels:   # one tyre size per car; the median pair is the robust read
        w["r"] = sum(r) / 2
    return wheels


def cut_wheels(body, wheels: list[dict], width: float, stretch: float):
    """Delete the fused wheel faces and back the open arches with a dark tub."""
    bm = bmesh.new()
    bm.from_mesh(body.data)
    doomed = []
    for f in bm.faces:
        for w in wheels:
            if all(v.co.x * w["sx"] > w["x_out"] - width * 1.25
                   and math.hypot((v.co.y - w["y"]) / stretch, v.co.z - w["r"]) < w["r"] * 1.06 for v in f.verts):
                doomed.append(f)
                break
    bmesh.ops.delete(bm, geom=doomed, context="FACES")
    bm.to_mesh(body.data)
    bm.free()
    lo, hi = cs.bbox(body)
    r = wheels[0]["r"]
    x_in = min(w["x_out"] for w in wheels) - width * 0.9
    y_f = max(w["y"] for w in wheels) + r * 1.15 * stretch
    y_r = min(w["y"] for w in wheels) - r * 1.15 * stretch
    bpy.ops.mesh.primitive_cube_add(size=1)
    tub = bpy.context.active_object
    tub.name = "underbody"
    tub.scale = (x_in * 2, y_f - y_r, r * 1.9)
    tub.location = (0, (y_f + y_r) / 2, r * 0.35 + r * 0.95)
    tub.data.materials.append(cs.flat_material("underbody", (0.012, 0.012, 0.014), 0.95))
    set_active(tub)
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    return tub


def build_wheels(body, root, stretch: float, width: float = 0.2) -> dict:
    wheels = find_wheels(body, stretch)
    x_out = sum(w["x_out"] for w in wheels) / 4          # one track width, one y per axle
    for w in wheels:
        w["x_out"] = x_out
        w["y"] = sum(o["y"] for o in wheels if o["sy"] == w["sy"]) / 2
    tub = cut_wheels(body, wheels, width, stretch)
    tub.parent = root
    mesh = cs.make_wheel(wheels[0]["r"], width)
    info = {"radius": round(wheels[0]["r"], 3), "width": width, "nodes": {}}
    for w in wheels:
        name = f"wheel_{'f' if w['sy'] > 0 else 'r'}{'r' if w['sx'] > 0 else 'l'}"
        obj = bpy.data.objects.new(name, mesh)
        bpy.context.scene.collection.objects.link(obj)
        obj.location = (w["sx"] * (w["x_out"] - width / 2), w["y"], w["r"])
        if w["sx"] < 0:
            obj.rotation_euler = (0, 0, math.pi)
        obj.parent = root
        # Godot frame: x right, y up, z back (Blender y forward -> Godot -z)
        info["nodes"][name] = [round(obj.location.x, 3), round(obj.location.z, 3), round(-obj.location.y, 3)]
    return info


# ------------------------------------------------------------------ main loop
manifest_path = models / "manifest.json"
manifest = json.loads(manifest_path.read_text()) if manifest_path.exists() else {
    "_comment": "Generated by art/blender/refine.py + procedural.py. Units metres, Godot frame "
                "(-Z forward, +Y up), every origin at ground centre. Vehicle consumers lift the "
                "visual by their own ride height.", "assets": {}}

for asset in ids:
    a, d = spec[asset], gen_out / asset
    if not (d / "painted.glb").exists():
        print(f"REFINE {asset} MISSING painted.glb")
        continue
    cs.reset_scene()
    low = cs.join_meshes(cs.import_glb(d / "painted.glb"), asset)
    high = cs.join_meshes(cs.import_glb(d / "raw.glb"), "high")
    size = TEX_SIZE[a["group"]] * (2 if a.get("hero") else 1)
    bake_normal_map(low, high, size)
    bpy.data.objects.remove(high)
    shrink_textures(low, size)
    for poly in low.data.polygons:
        poly.use_smooth = True
    stretch = place(low, HUNYUAN_FRONT_YAW + float(a.get("yaw", 0.0)), a["fit"])

    entry = {"group": a["group"], "file": f"{a['group']}/{asset}.glb"}
    export = [low]
    if a.get("wheels"):
        root = bpy.data.objects.new(asset, None)
        bpy.context.scene.collection.objects.link(root)
        low.name = "body"
        low.parent = root
        entry["wheels"] = build_wheels(low, root, stretch)
        export = [root] + list(root.children)
    elif a["group"] == "character":
        arm = cs_rig.rig(low, a.get("clips", ["idle", "walk"]))
        entry["clips"] = [t.name for t in arm.animation_data.nla_tracks]
        entry["bones"] = [b.name for b in arm.data.bones]
        export = [arm, low]

    meshes = [o for o in export if o.type == "MESH"]
    los, his = zip(*(cs.bbox(o) for o in meshes))
    entry["size"] = [round(max(h.x for h in his) - min(l.x for l in los), 3),
                     round(max(h.z for h in his), 3),
                     round(max(h.y for h in his) - min(l.y for l in los), 3)]
    entry["tris"] = sum(cs.tri_count(o) for o in meshes)
    out = models / a["group"] / f"{asset}.glb"
    cs.export_glb(out, export, animations=a["group"] == "character")
    manifest["assets"][asset] = entry
    manifest_path.write_text(json.dumps(manifest, indent=1) + "\n")
    print(f"REFINE {asset} {entry}")
    if export[0].type == "ARMATURE":            # exported; stop the NLA stack overriding hand-set poses
        export[0].animation_data.use_nla = False
    cs.render_views(meshes, str(d / "final_preview.png"))
    for clip in entry.get("clips", []):        # one mid-clip pose each, to eyeball the skin
        cs_rig.pose_at(export[0], clip, 0.25)
        cs.render_views(meshes, str(d / f"pose_{clip}.png"))
