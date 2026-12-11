"""painted.glb (+ raw.glb) -> game-ready GLB in assets/models/<group>/<id>.glb.

Per asset: bake a tangent normal map from the raw high-poly onto the painted
low-poly (flat panels shade clean again), turn it to face Godot -Z, scale to
real metres, put the origin at ground centre, then the group-specific pass:
  vehicle "parts": segmented into wheels/door/bumpers/lamps/rotor (cs_parts.py)
  character:       handed to UniRig as rig_input.glb, finished by animate.py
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
import cs_parts  # noqa: E402

args = cs.script_args()
gen_out, models = Path(args[0]), Path(args[1])
spec = {a["id"]: a for a in json.loads((HERE.parent / "gen" / "assets.json").read_text())["generated"]}
ids = args[2:] or list(spec)

HUNYUAN_FRONT_YAW = 180.0   # Hunyuan faces glTF +Z; Godot forward is -Z
TEX_SIZE = {"vehicle": 1024, "character": 1024, "prop": 1024, "building": 1024}


def _has_normal_map(obj) -> bool:
    """True when the mesh's materials already carry a baked normal map.

    Mesh Studio's game copy arrives with the master's PBR map set already
    baked (basecolor/normal/roughness/metallic/ao — the re-texture lane is
    bake/Phase C); re-baking normals from the same high-poly master is waste,
    so only bake when absent. Legacy Hunyuan-painted meshes have no normal
    map and still get the bake.
    """
    for mat in getattr(obj.data, "materials", []):
        nt = getattr(mat, "node_tree", None)
        if nt is None:
            continue
        for node in nt.nodes:
            if node.type == "NORMAL_MAP":
                return True
    return False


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


def force_opaque(obj) -> None:
    """Buildings render opaque: BLIP-3D emits a BLEND "translucent" glass
    material, and the game's dashcam post quad reads the screen texture, so
    anything in Godot's transparent pass vanishes (see-through windows). Cut
    the alpha link and pin alpha to 1 so the exporter writes OPAQUE."""
    for mat in obj.data.materials:
        nt = getattr(mat, "node_tree", None)
        if nt is None:
            continue
        for node in nt.nodes:
            if node.type == "BSDF_PRINCIPLED":
                sock = node.inputs["Alpha"]
                for link in list(sock.links):
                    nt.links.remove(link)
                sock.default_value = 1.0
        if hasattr(mat, "surface_render_method"):
            mat.surface_render_method = "DITHERED"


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
    # per-entry "tex" overrides the group texture cap (30A buildings ship 2048)
    size = int(a.get("tex") or TEX_SIZE[a["group"]] * (2 if a.get("hero") else 1))
    if a.get("decimate") is False:
        print(f"REFINE {asset}: undecimated master — no normal re-bake", flush=True)
    elif _has_normal_map(low):
        print(f"REFINE {asset}: normal map already baked (Mesh Studio PBR) — skipping re-bake",
              flush=True)
    else:
        bake_normal_map(low, high, size)
    bpy.data.objects.remove(high)
    shrink_textures(low, size)
    if a["group"] == "building":
        force_opaque(low)
    for poly in low.data.polygons:
        poly.use_smooth = True
    if a["group"] == "character":
        # pawns leave here still in Hunyuan's pose: UniRig (gen_assets --stage rig)
        # rigs that, then animate.py places, retargets clips and exports
        cs.export_glb(d / "rig_input.glb", [low])
        print(f"REFINE {asset} -> rig_input.glb")
        continue
    stretch = place(low, HUNYUAN_FRONT_YAW + float(a.get("yaw", 0.0)), a["fit"])

    entry = {"group": a["group"], "file": f"{a['group']}/{asset}.glb"}
    export = [low]
    if a.get("parts"):
        root = bpy.data.objects.new(asset, None)
        bpy.context.scene.collection.objects.link(root)
        low.name = "body"
        low.parent = root
        entry.update(cs_parts.segment(low, root, a["parts"], stretch))
        export = [root] + list(root.children)
        entry["nodes"] = sorted(o.name for o in root.children)

    bpy.context.view_layer.update()             # new parts' transforms -> matrix_world
    meshes = [o for o in export if o.type == "MESH"]
    los, his = zip(*(cs.bbox(o) for o in meshes))
    entry["size"] = [round(max(h.x for h in his) - min(l.x for l in los), 3),
                     round(max(h.z for h in his), 3),
                     round(max(h.y for h in his) - min(l.y for l in los), 3)]
    entry["tris"] = sum(cs.tri_count(o) for o in meshes)
    out = models / a["group"] / f"{asset}.glb"
    cs.export_glb(out, export, animations=a["group"] == "character")
    # The game looks buildings up as building_<id> and reads height_m from the
    # entry (scripts/model_lib.gd, city_loader landmark pass), so they keep that
    # key and any fields the game side added; everything else is keyed by id.
    key = f"building_{asset}" if a["group"] == "building" else asset
    if a["group"] == "building":
        entry["height_m"] = entry["size"][1]
    # placement pool + licence provenance travel with the asset (city_loader
    # picks buildings by "pool"; CC BY-NC sources must stay traceable)
    for k in ("pool", "license", "backend", "fit", "faces", "weight"):
        if a.get(k):
            entry[k] = a[k]
    manifest["assets"][key] = {**manifest["assets"].get(key, {}), **entry}
    manifest_path.write_text(json.dumps(manifest, indent=1) + "\n")
    print(f"REFINE {asset} {entry}")
    cs.render_views(meshes, str(d / "final_preview.png"))
    door = bpy.data.objects.get("door_fl")
    if door is not None:                        # second sheet with the door swung open
        door.rotation_euler = (0, 0, math.radians(entry["door"]["open_deg"]))
        bpy.context.view_layer.update()
        cs.render_views(meshes, str(d / "door_open.png"))
