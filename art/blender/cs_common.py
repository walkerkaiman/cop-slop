"""Shared Blender helpers for the Cop Slop asset pipeline (run inside blender -b)."""
import math
import sys
from pathlib import Path

import bmesh
import bpy
from mathutils import Vector


def script_args() -> list[str]:
    return sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []


def reset_scene() -> None:
    bpy.ops.wm.read_factory_settings(use_empty=True)


def import_glb(path) -> list:
    before = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=str(path))
    return [o for o in bpy.data.objects if o not in before]


def join_meshes(objs, name: str):
    """Bake world transforms and join every mesh into one object at the origin."""
    meshes = [o for o in objs if o.type == "MESH"]
    bpy.ops.object.select_all(action="DESELECT")
    for o in meshes:
        o.select_set(True)
    bpy.context.view_layer.objects.active = meshes[0]
    if len(meshes) > 1:
        bpy.ops.object.join()
    obj = bpy.context.view_layer.objects.active
    bpy.ops.object.parent_clear(type="CLEAR_KEEP_TRANSFORM")
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    for o in objs:
        if o.type != "MESH" and o.name in bpy.data.objects:
            bpy.data.objects.remove(o)
    obj.name = name
    obj.data.name = name
    return obj


def bbox(obj):
    pts = [obj.matrix_world @ v.co for v in obj.data.vertices]
    lo = Vector((min(p.x for p in pts), min(p.y for p in pts), min(p.z for p in pts)))
    hi = Vector((max(p.x for p in pts), max(p.y for p in pts), max(p.z for p in pts)))
    return lo, hi


def islands(obj) -> list[list[int]]:
    """Connected components as vertex-index lists, largest first."""
    bm = bmesh.new()
    bm.from_mesh(obj.data)
    bm.verts.ensure_lookup_table()
    seen, out = set(), []
    for v in bm.verts:
        if v.index in seen:
            continue
        stack, comp = [v], []
        seen.add(v.index)
        while stack:
            cur = stack.pop()
            comp.append(cur.index)
            for e in cur.link_edges:
                o = e.other_vert(cur)
                if o.index not in seen:
                    seen.add(o.index)
                    stack.append(o)
        out.append(comp)
    bm.free()
    return sorted(out, key=len, reverse=True)


def clean(obj, merge_dist: float = 1e-5, min_island_frac: float = 0.002) -> None:
    """Weld, drop debris islands, fix normals."""
    bm = bmesh.new()
    bm.from_mesh(obj.data)
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=merge_dist)
    bm.to_mesh(obj.data)
    bm.free()
    comps = islands(obj)
    floor = max(8, int(len(obj.data.vertices) * min_island_frac))
    drop = {i for c in comps if len(c) < floor for i in c}
    if drop:
        bm = bmesh.new()
        bm.from_mesh(obj.data)
        bm.verts.ensure_lookup_table()
        bmesh.ops.delete(bm, geom=[bm.verts[i] for i in drop], context="VERTS")
        bm.to_mesh(obj.data)
        bm.free()
    bm = bmesh.new()
    bm.from_mesh(obj.data)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(obj.data)
    bm.free()
    obj.data.update()


def smooth(obj, iterations: int = 2, factor: float = 0.5) -> None:
    """Knock voxel stair-stepping down before decimation (manifold meshes only)."""
    bm = bmesh.new()
    bm.from_mesh(obj.data)
    for _ in range(iterations):
        bmesh.ops.smooth_vert(bm, verts=bm.verts, factor=factor, use_axis_x=True,
                              use_axis_y=True, use_axis_z=True)
    bm.to_mesh(obj.data)
    bm.free()
    for poly in obj.data.polygons:
        poly.use_smooth = True


def make_manifold(obj, resolution: int = 420) -> None:
    """Voxel-remesh into one closed manifold skin. Hunyuan's surface-net output
    has edges shared by 3+ faces, which stalls collapse decimation at ~40k faces
    and tears under vertex smoothing."""
    lo, hi = bbox(obj)
    obj.data.remesh_voxel_size = max(hi - lo) / resolution
    obj.data.remesh_voxel_adaptivity = 0.0
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj
    bpy.ops.object.voxel_remesh()


def tri_count(obj) -> int:
    return sum(len(p.vertices) - 2 for p in obj.data.polygons)


def decimate(obj, target_tris: int) -> None:
    n = tri_count(obj)
    if n <= target_tris:
        return
    bpy.context.view_layer.objects.active = obj
    mod = obj.modifiers.new("dec", "DECIMATE")
    mod.ratio = target_tris / n
    bpy.ops.object.modifier_apply(modifier=mod.name)
    for poly in obj.data.polygons:
        poly.use_smooth = True
def flat_material(name: str, color, rough: float, metal: float = 0.0):
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    bsdf = mat.node_tree.nodes["Principled BSDF"]
    bsdf.inputs["Base Color"].default_value = (*color, 1)
    bsdf.inputs["Roughness"].default_value = rough
    bsdf.inputs["Metallic"].default_value = metal
    return mat


def make_wheel(radius: float, width: float):
    """Lathe a tyre + dished steel rim about the X axle. Outer face is +X."""
    r, w = radius, width / 2
    rim = r * 0.62
    profile = [  # (x along axle, radius) from the inner sidewall round to the hub face
        (-w, rim), (-w, r * 0.93), (-w * 0.8, r), (w * 0.8, r), (w, r * 0.93), (w, rim),
        (w * 0.55, rim * 0.96), (w * 0.45, rim * 0.4), (w * 0.7, rim * 0.34), (w * 0.7, 0.0)]
    tyre_until = 5
    seg = 24
    bm = bmesh.new()
    rings = [[bm.verts.new((x, rad * math.cos(2 * math.pi * i / seg), rad * math.sin(2 * math.pi * i / seg)))
              for i in range(seg)] if rad > 0 else [bm.verts.new((x, 0, 0))] for x, rad in profile]
    inner_cap = bm.faces.new(list(reversed(rings[0])))
    inner_cap.material_index = 0
    for k in range(len(rings) - 1):
        a, b = rings[k], rings[k + 1]
        for i in range(seg):
            j = (i + 1) % seg
            face = bm.faces.new((a[i], a[j], b[0]) if len(b) == 1 else (a[i], a[j], b[j], b[i]))
            face.material_index = 0 if k < tyre_until else 1
            face.smooth = True
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    mesh = bpy.data.meshes.new("wheel")
    bm.to_mesh(mesh)
    bm.free()
    mesh.materials.append(flat_material("tyre", (0.02, 0.02, 0.022), 0.9))
    mesh.materials.append(flat_material("rim", (0.42, 0.43, 0.45), 0.45, 0.9))
    return mesh


def export_glb(path, objs=None, animations: bool = False) -> None:
    Path(path).parent.mkdir(parents=True, exist_ok=True)
    if objs is not None:
        bpy.ops.object.select_all(action="DESELECT")
        for o in objs:
            o.select_set(True)
    kw = {"export_animation_mode": "NLA_TRACKS"} if animations else {}
    bpy.ops.export_scene.gltf(filepath=str(path), export_format="GLB",
                              use_selection=objs is not None, export_apply=not animations,
                              export_yup=True, export_image_format="JPEG", export_jpeg_quality=88,
                              export_animations=animations, **kw)


VIEWS = {"front34": (0.7, 0.9, 0.45), "right": (1, 0, 0.12), "back34": (-0.7, -0.9, 0.45), "top": (0, 0.001, 1)}


def _deformed_bbox(obj):
    """World bbox of the mesh as posed (modifiers and armature applied)."""
    ev = obj.evaluated_get(bpy.context.evaluated_depsgraph_get())
    pts = [ev.matrix_world @ v.co for v in ev.data.vertices]
    return (Vector((min(p.x for p in pts), min(p.y for p in pts), min(p.z for p in pts))),
            Vector((max(p.x for p in pts), max(p.y for p in pts), max(p.z for p in pts))))


def render_views(objs, out_png, res: int = 480, samples: int = 24, views=tuple(VIEWS)) -> None:
    """Lit contact sheet, two views per row, Cycles on CPU. Blender frame: +Y is
    the asset's FRONT (glTF -Z after export). Safe to call repeatedly."""
    import numpy as np
    scene = bpy.context.scene
    scene.render.engine = "CYCLES"
    scene.cycles.device = "CPU"
    scene.cycles.samples = samples
    scene.cycles.use_denoising = False
    scene.render.resolution_x = scene.render.resolution_y = res
    scene.render.film_transparent = False
    scene.view_settings.view_transform = "Standard"
    if scene.world is None:
        world = bpy.data.worlds.new("preview")
        world.use_nodes = True
        world.node_tree.nodes["Background"].inputs[0].default_value = (0.55, 0.58, 0.62, 1)
        world.node_tree.nodes["Background"].inputs[1].default_value = 0.6
        scene.world = world
        for name, energy, direction in (("key", 4.0, (0.6, -0.7, 1.0)), ("fill", 1.5, (-0.8, -0.3, 0.4)),
                                        ("rim", 2.0, (0.2, 0.9, 0.6))):
            light = bpy.data.objects.new(name, bpy.data.lights.new(name, "SUN"))
            light.data.energy = energy
            light.rotation_euler = Vector(direction).to_track_quat("Z", "Y").to_euler()
            scene.collection.objects.link(light)
        cam = bpy.data.objects.new("preview_cam", bpy.data.cameras.new("preview_cam"))
        cam.data.type = "ORTHO"
        scene.collection.objects.link(cam)
        scene.camera = cam
    cam = scene.camera
    los, his = zip(*(_deformed_bbox(o) for o in objs if o.type == "MESH"))
    lo = Vector((min(v.x for v in los), min(v.y for v in los), min(v.z for v in los)))
    hi = Vector((max(v.x for v in his), max(v.y for v in his), max(v.z for v in his)))
    center, radius = (lo + hi) / 2, (hi - lo).length / 2
    cam.data.ortho_scale = radius * 2.1
    cam.data.clip_end = radius * 20 + 100
    cols = 2
    rows = -(-len(views) // cols)
    buf = np.zeros((res * rows, res * cols, 4), dtype=np.float32)
    for i, name in enumerate(views):
        dv = Vector(VIEWS[name]).normalized()
        cam.location = center + dv * (radius * 6 + 5)
        cam.rotation_euler = dv.to_track_quat("Z", "Y").to_euler()
        scene.render.filepath = f"{out_png}.{name}.png"
        bpy.ops.render.render(write_still=True)
        img = bpy.data.images.load(scene.render.filepath)
        px = np.array(img.pixels[:], dtype=np.float32).reshape(res, res, 4)
        r, c = rows - 1 - i // cols, i % cols      # image rows are bottom-up
        buf[r * res:(r + 1) * res, c * res:(c + 1) * res] = px
        bpy.data.images.remove(img)
        Path(scene.render.filepath).unlink()
    sheet = bpy.data.images.new("sheet", res * cols, res * rows)
    sheet.pixels = buf.ravel()
    sheet.filepath_raw = str(out_png)
    sheet.file_format = "PNG"
    sheet.save()
    bpy.data.images.remove(sheet)
