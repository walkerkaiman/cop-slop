"""Owner-review beauty sheet for building/prop GLBs (engine-free, Cycles CPU).

  run.sh beauty.py <out.png> <file.glb> [file.glb ...] [--views front34,right34,back34,left34]
                   [--res 720] [--samples 48] [--hdri <path.hdr>]

One ROW per GLB, one column per view: perspective camera framed from the
mesh's world bounds, HDRI sky + matching sun, AgX, a neutral ground plane
catching contact shadows. Blender frame: +Y is the asset FRONT (glTF -Z).
Prints BEAUTY <out.png>; gate on the artifact, not the exit code.
"""
import math
import os
import sys
from pathlib import Path

import bpy
from mathutils import Vector

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import cs_common as cs  # noqa: E402

AZ = {"front": 90.0, "front34": 55.0, "right34": -35.0, "back34": -125.0,
      "left34": 145.0, "right": 0.0, "back": -90.0, "left": 180.0}

args = cs.script_args()
opts = {"views": "front34,right34,back34,left34", "res": "720", "samples": "48",
        "hdri": str(HERE.parents[1] / "assets/hdri/kloofendal_48d_partly_cloudy_puresky_1k.hdr")}
files = []
i = 1
out = Path(args[0])
while i < len(args):
    if args[i].startswith("--"):
        opts[args[i][2:]] = args[i + 1]
        i += 2
    else:
        files.append(Path(args[i]))
        i += 1
views = opts["views"].split(",")
res, samples = int(opts["res"]), int(opts["samples"])


def setup_scene():
    scene = bpy.context.scene
    scene.render.engine = "CYCLES"
    scene.cycles.device = "CPU"
    scene.cycles.samples = samples
    scene.cycles.use_denoising = True
    scene.render.resolution_x = res
    scene.render.resolution_y = int(res * 0.75)
    scene.view_settings.view_transform = "AgX"
    scene.view_settings.look = "AgX - Medium High Contrast"
    world = bpy.data.worlds.new("beauty")
    world.use_nodes = True
    nt = world.node_tree
    env = nt.nodes.new("ShaderNodeTexEnvironment")
    env.image = bpy.data.images.load(opts["hdri"])
    nt.links.new(env.outputs["Color"], nt.nodes["Background"].inputs["Color"])
    nt.nodes["Background"].inputs["Strength"].default_value = 0.55
    scene.world = world
    sun = bpy.data.objects.new("sun", bpy.data.lights.new("sun", "SUN"))
    sun.data.energy = 2.4
    sun.data.angle = math.radians(2.0)
    sun.rotation_euler = (math.radians(42), 0.0, math.radians(35))
    scene.collection.objects.link(sun)
    cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam"))
    cam.data.lens = 40
    scene.collection.objects.link(cam)
    scene.camera = cam
    return scene, cam


def ground(lo, hi):
    size = max(hi.x - lo.x, hi.y - lo.y) * 6
    bpy.ops.mesh.primitive_plane_add(size=size, location=((lo.x + hi.x) / 2, (lo.y + hi.y) / 2, lo.z - 0.01))
    g = bpy.context.active_object
    m = bpy.data.materials.new("ground")
    m.use_nodes = True
    bsdf = m.node_tree.nodes["Principled BSDF"]
    bsdf.inputs["Base Color"].default_value = (0.16, 0.15, 0.13, 1)
    bsdf.inputs["Roughness"].default_value = 0.95
    g.data.materials.append(m)
    return g


def render_row(glb: Path, tag: str):
    cs.reset_scene()
    for w in list(bpy.data.worlds):
        bpy.data.worlds.remove(w)
    scene, cam = setup_scene()
    objs = [o for o in cs.import_glb(glb) if o.type == "MESH"]
    bpy.context.view_layer.update()
    pts = [o.matrix_world @ Vector(c) for o in objs for c in o.bound_box]
    lo = Vector((min(p.x for p in pts), min(p.y for p in pts), min(p.z for p in pts)))
    hi = Vector((max(p.x for p in pts), max(p.y for p in pts), max(p.z for p in pts)))
    ground(lo, hi)
    center = (lo + hi) / 2
    radius = (hi - lo).length / 2
    fov = 2 * math.atan(18.0 / cam.data.lens)  # sensor 36 mm wide
    dist = radius / math.tan(fov * 0.75 / 2) * 0.75
    tiles = []
    for v in views:
        az = math.radians(AZ[v])
        el = math.radians(24.0)
        d = Vector((math.cos(az) * math.cos(el), math.sin(az) * math.cos(el), math.sin(el)))
        cam.location = center + d * dist
        cam.rotation_euler = (-d).to_track_quat("-Z", "Y").to_euler()
        path = out.with_name(f"_{out.stem}_{tag}_{v}.png")
        scene.render.filepath = str(path)
        bpy.ops.render.render(write_still=True)
        tiles.append(path)
    return tiles


rows = []
for n, f in enumerate(files):
    rows.append(render_row(f, f"{n}"))
    print(f"BEAUTY-ROW {f}", flush=True)

# stitch with Blender's image API (no PIL inside Blender): each GLB is a
# block of `cols` columns (2 -> a 2x2 grid for four views); blocks stack
import numpy as np  # noqa: E402
w, h = res, int(res * 0.75)
cols = min(2, len(views)) if len(files) == 1 else len(views)
vrows = -(-len(views) // cols)
R = vrows * len(rows)
sheet = np.zeros((h * R, w * cols, 4), dtype=np.float32)
for r, tiles in enumerate(rows):
    for c, t in enumerate(tiles):
        img = bpy.data.images.load(str(t))
        px = np.array(img.pixels[:], dtype=np.float32).reshape(h, w, 4)
        gr = r * vrows + c // cols          # grid row from the top
        y0 = (R - 1 - gr) * h               # Blender pixels start bottom-left
        sheet[y0:y0 + h, (c % cols) * w:(c % cols + 1) * w] = px
        bpy.data.images.remove(img)
        os.remove(t)
outimg = bpy.data.images.new("sheet", w * cols, h * R, alpha=False)
outimg.pixels = sheet.ravel()
outimg.filepath_raw = str(out)
outimg.file_format = "PNG"
outimg.save()
print(f"BEAUTY {out}", flush=True)
sys.stdout.flush()
os._exit(0)
