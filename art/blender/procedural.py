"""Assets image-to-3D handles badly (flat, thin, see-through), built directly.

  run.sh procedural.py <gen_out_dir> <models_dir>
"""
import json
import math
import re
import sys
from pathlib import Path

import bmesh
import bpy

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import cs_common as cs  # noqa: E402

args = cs.script_args()
gen_out, models = Path(args[0]), Path(args[1])
repo = HERE.parent.parent


def gd_number(script: str, pattern: str) -> float:
    """Pull a number out of a game script so sizes have one owner (the game)."""
    found = re.search(pattern, (repo / "scripts" / script).read_text(), re.M)
    if not found:
        raise SystemExit(f"{script}: no match for {pattern!r}")
    return float(found.group(1))


def new_object(name: str, bm) -> bpy.types.Object:
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    mesh = bpy.data.meshes.new(name)
    bm.to_mesh(mesh)
    bm.free()
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.scene.collection.objects.link(obj)
    return obj


def box(bm, lo, hi, mat: int = 0) -> None:
    made = bmesh.ops.create_cube(bm, size=1.0)
    for v in made["verts"]:
        v.co.x = lo[0] + (v.co.x + 0.5) * (hi[0] - lo[0])
        v.co.y = lo[1] + (v.co.y + 0.5) * (hi[1] - lo[1])
        v.co.z = lo[2] + (v.co.z + 0.5) * (hi[2] - lo[2])
    for f in {f for v in made["verts"] for f in v.link_faces}:
        f.material_index = mat


def spike_strip():
    """Accordion strip across the road (x), spikes up. Width = tuning.strip_width.
    Chunkier than a real strip: it has to read from a chase cam at speed."""
    width, depth = gd_number("tuning.gd", r"^@export var strip_width := ([\d.]+)"), 0.9
    bm = bmesh.new()
    links = int(width / 0.45)
    step = width / links
    for i in range(links):          # scissor links: alternating diagonal bars
        x0 = -width / 2 + i * step
        made = bmesh.ops.create_cube(bm, size=1.0)
        lean = (i % 2 * 2 - 1) * math.atan2(step, depth)
        for v in made["verts"]:
            x, y = v.co.x * 0.09, v.co.y * math.hypot(step, depth)
            v.co.x = x0 + step / 2 + x * math.cos(lean) + y * math.sin(lean)
            v.co.y = -x * math.sin(lean) + y * math.cos(lean)
            v.co.z = 0.01 + (v.co.z + 0.5) * 0.04
    spikes = int(width / 0.15)
    for i in range(spikes):         # hollow steel spikes, two staggered rows
        x = -width / 2 + (i + 0.5) * width / spikes
        y = (i % 2 * 2 - 1) * depth * 0.22
        cone = bmesh.ops.create_cone(bm, cap_ends=True, segments=5, radius1=0.022, radius2=0.002, depth=0.11)
        for v in cone["verts"]:
            v.co.x += x
            v.co.y += y
            v.co.z += 0.105
        for f in {f for v in cone["verts"] for f in v.link_faces}:
            f.material_index = 1
    for sy in (-1, 1):              # edge rails tie the links together
        box(bm, (-width / 2, sy * depth / 2 - 0.04, 0.0), (width / 2, sy * depth / 2 + 0.04, 0.05))
    obj = new_object("spike_strip", bm)
    obj.data.materials.append(cs.flat_material("strip_steel", (0.05, 0.05, 0.055), 0.6, 0.8))
    obj.data.materials.append(cs.flat_material("strip_spike", (0.55, 0.56, 0.58), 0.3, 1.0))
    return [obj], {"note": "x spans the road; tuning.strip_width wide"}


def wheel():
    """Stand-alone wheel at the AUTHORED size (radius 0.42, width 0.34).
    main.gd expects the 0.42 disc and scales it down to the VehicleWheel3D
    radius (0.35) at attach time — rebuilding this GLB at main.gd's radius
    would double-scale the visual. Keep 0.42 here.
    """
    radius = 0.42
    width = 0.34
    obj = bpy.data.objects.new("wheel", cs.make_wheel(radius, width))
    bpy.context.scene.collection.objects.link(obj)
    obj.location = (0, 0, radius)
    return [obj], {"note": f"axle along x, outer face +x; radius {radius} width {width} (main.gd)"}


def chainlink_texture(size: int = 256):
    import numpy as np
    img = bpy.data.images.new("chainlink", size, size, alpha=True)
    yy, xx = np.mgrid[0:size, 0:size].astype(np.float32) / size
    cells = 4
    u, v = (xx + yy) * cells % 1.0, (xx - yy) * cells % 1.0
    wire = (np.minimum(u, 1 - u) < 0.06) | (np.minimum(v, 1 - v) < 0.06)
    px = np.zeros((size, size, 4), dtype=np.float32)
    px[..., :3] = 0.62
    px[..., 3] = wire.astype(np.float32)
    img.pixels = px.ravel()
    img.pack()
    return img


def chainlink_panel():
    """3 m x 1.8 m rooftop fence bay: tube frame + alpha-masked diamond mesh."""
    w, h, t = 3.0, 1.8, 0.03
    bm = bmesh.new()
    box(bm, (-w / 2, -t, 0), (-w / 2 + 2 * t, t, h))
    box(bm, (w / 2 - 2 * t, -t, 0), (w / 2, t, h))
    box(bm, (-w / 2, -t, h - 2 * t), (w / 2, t, h))
    box(bm, (-w / 2, -t, 0.05), (w / 2, t, 0.05 + 2 * t))
    uv = bm.loops.layers.uv.new("UVMap")
    quad = bm.faces.new([bm.verts.new(p) for p in ((-w / 2, 0, 0.05), (w / 2, 0, 0.05), (w / 2, 0, h), (-w / 2, 0, h))])
    quad.material_index = 1
    for loop, st in zip(quad.loops, ((0, 0), (w * 2.5, 0), (w * 2.5, h * 2.5), (0, h * 2.5))):
        loop[uv].uv = st
    obj = new_object("chainlink_panel", bm)
    obj.data.materials.append(cs.flat_material("fence_post", (0.5, 0.51, 0.53), 0.5, 0.9))
    mat = cs.flat_material("fence_mesh", (0.62, 0.62, 0.62), 0.5, 0.9)
    nodes, links = mat.node_tree.nodes, mat.node_tree.links
    tex = nodes.new("ShaderNodeTexImage")
    tex.image = chainlink_texture()
    bsdf = nodes["Principled BSDF"]
    links.new(tex.outputs["Color"], bsdf.inputs["Base Color"])
    clip = nodes.new("ShaderNodeMath")          # alpha > 0.5 -> glTF alphaMode MASK
    clip.operation = "GREATER_THAN"
    clip.inputs[1].default_value = 0.5
    links.new(tex.outputs["Alpha"], clip.inputs[0])
    links.new(clip.outputs[0], bsdf.inputs["Alpha"])
    mat.use_backface_culling = False
    obj.data.materials.append(mat)
    return [obj], {"note": "x spans the bay; mesh material is alpha-masked, double-sided"}


def detached_bumper():
    """Trailing-bumper damage prop: a shallow curved bar, grey plastic."""
    bm = bmesh.new()
    width, seg = 1.8, 12
    rings = []
    for i in range(seg + 1):
        x = -width / 2 + width * i / seg
        y = -0.18 * (2 * x / width) ** 2            # ends sweep back around the corners
        rings.append([bm.verts.new((x, y + dy, 0.02 + dz)) for dy, dz in
                      ((0.06, 0.0), (0.09, 0.07), (0.07, 0.2), (0.0, 0.22), (-0.02, 0.1), (0.0, 0.0))])
    for a, b in zip(rings, rings[1:]):
        for k in range(len(a)):
            f = bm.faces.new((a[k], a[(k + 1) % len(a)], b[(k + 1) % len(a)], b[k]))
            f.smooth = True
    bm.faces.new(rings[0])
    bm.faces.new(list(reversed(rings[-1])))
    obj = new_object("detached_bumper", bm)
    obj.data.materials.append(cs.flat_material("bumper_plastic", (0.1, 0.1, 0.11), 0.7))
    return [obj], {"note": "player-car damage visual (condition thresholds); +y is the outer face"}


def roof_vent():
    """Turbine ventilator: fluted dome (the vanes) on a short round duct."""
    seg, r, duct_r, duct_h = 32, 0.3, 0.2, 0.22
    profile = [(duct_r, 0.0, 0), (duct_r, duct_h, 0), (r * 0.72, duct_h + 0.02, 1)]
    profile += [(r * math.sin(a), duct_h + 0.02 + r * 0.95 * (1 - math.cos(a)), 1)
                for a in (math.radians(d) for d in (55, 75, 95, 115, 135, 152))]
    bm = bmesh.new()
    rings = []
    for rad, z, fluted in profile:
        rings.append([bm.verts.new(((rad * (0.84 if fluted and i % 2 else 1.0)) * math.cos(2 * math.pi * i / seg),
                                    (rad * (0.84 if fluted and i % 2 else 1.0)) * math.sin(2 * math.pi * i / seg), z))
                      for i in range(seg)])
    for k, (a, b) in enumerate(zip(rings, rings[1:])):
        for i in range(seg):
            j = (i + 1) % seg
            face = bm.faces.new((a[i], a[j], b[j], b[i]))
            face.material_index = 0 if k == 0 else 1
            face.smooth = k == 0
    bm.faces.new(rings[-1]).material_index = 1          # cap plate
    obj = new_object("roof_vent", bm)
    obj.data.materials.append(cs.flat_material("vent_duct", (0.45, 0.46, 0.47), 0.55, 0.9))
    obj.data.materials.append(cs.flat_material("vent_turbine", (0.72, 0.73, 0.75), 0.3, 1.0))
    return [obj], {"note": "rooftop scatter; turbine is material slot 1 (spin it in a shader or leave static)"}


def beer_can():
    """Collectible beer can: 355 ml proportions (66 mm dia, 122 mm tall).
    Origin at ground centre (repo convention). Materials: 0 = aluminum
    (top/bottom), 1 = label band (no brand — plain red)."""
    seg = 24
    r, h = 0.033, 0.122
    bm = bmesh.new()
    # profile: bottom rim -> wall (slight neck taper at the top)
    profile = [(r * 0.94, 0.002), (r, 0.006), (r, h * 0.88), (r * 0.94, h * 0.92), (r * 0.9, h)]
    rings = []
    for rad, z in profile:
        rings.append([bm.verts.new((rad * math.cos(2 * math.pi * i / seg),
                                   rad * math.sin(2 * math.pi * i / seg), z))
                      for i in range(seg)])
    for (a, b), band_metal in zip(zip(rings, rings[1:]), [True, False, False, True]):
        for i in range(seg):
            j = (i + 1) % seg
            f = bm.faces.new((a[i], a[j], b[j], b[i]))
            f.smooth = True
            f.material_index = 0 if band_metal else 1
    # caps
    bottom = bm.faces.new(rings[0])
    bottom.material_index = 0
    top = bm.faces.new(list(reversed(rings[-1])))
    top.material_index = 0
    # pull tab: small flat box on the top
    box(bm, (-0.014, -0.006, h + 0.001), (0.008, 0.006, h + 0.003), 0)
    obj = new_object("beer_can", bm)
    obj.data.materials.append(cs.flat_material("can_alu", (0.78, 0.79, 0.8), 0.25, 0.95))
    obj.data.materials.append(cs.flat_material("can_label", (0.72, 0.08, 0.06), 0.6, 0.5))
    return [obj], {"note": "collectible pickup; origin ground-centre; label slot 1"}


def ramp():
    """Skate-style kicker/launch ramp for the trick system: concave wedge
    (quarter-pipe-lite), wood tones. Blender Z-up conventions: width X,
    deck extends toward +Y (exports to Godot -Z, the car's forward), height Z.
    In-game the trick system attaches this GLB and bakes a trimesh collider."""
    seg = 16
    # exit slope is 1.2*h/length rad = 6.4 deg: at 150 mph the launch is
    # ~9 m/s vertical (about 1 s of air) instead of the old 22-deg lip,
    # which the chassis couldn't track at speed and slammed into
    w, length, h = 3.5, 14.0, 1.3
    bm = bmesh.new()
    left, right = [], []
    for i in range(seg + 1):
        t = i / seg
        zz = h * pow(t, 1.2)      # gentle: high-speed cars can TRACK the deck
        yy = length * t
        left.append(bm.verts.new((-w / 2.0, yy, zz)))
        right.append(bm.verts.new((w / 2.0, yy, zz)))
    # deck: curve strip (planar quads, front faces UP (+z))
    for i in range(seg):
        f = bm.faces.new((left[i], right[i], right[i + 1], left[i + 1]))
        f.material_index = 0
        f.smooth = True
    # back wall at the tall end (+y), faces +y
    bl = bm.verts.new((-w / 2.0, length, 0.0))
    br = bm.verts.new((w / 2.0, length, 0.0))
    f = bm.faces.new((left[seg], bl, br, right[seg]))
    f.material_index = 1
    # side walls: curve outline closed down to the base line
    for is_left, pts in ((True, left), (False, right)):
        base = [bm.verts.new((p.co.x, p.co.y, 0.0)) for p in pts]
        for i in range(seg):
            if is_left:
                made = bm.faces.new((base[i], base[i + 1], pts[i + 1], pts[i]))
            else:
                made = bm.faces.new((base[i + 1], base[i], pts[i], pts[i + 1]))
            made.material_index = 1
    obj = new_object("ramp", bm)
    obj.data.materials.append(cs.flat_material("ramp_deck", (0.62, 0.44, 0.24), 0.7))
    obj.data.materials.append(cs.flat_material("ramp_side", (0.45, 0.3, 0.16), 0.8))
    return [obj], {"note": "trick-system launch ramp; origin ground-centre, deck slopes up toward Godot -z (car forward); slot 0 deck slot 1 sides/back"}


BUILDERS = {"roof_vent": roof_vent, "spike_strip": spike_strip, "wheel": wheel, "chainlink_panel": chainlink_panel,
            "detached_bumper": detached_bumper, "beer_can": beer_can, "ramp": ramp}
listed = {a["id"] for a in json.loads((HERE.parent / "gen" / "assets.json").read_text())["procedural"]}
if listed != set(BUILDERS):
    raise SystemExit(f"assets.json procedural list and builders disagree: {listed ^ set(BUILDERS)}")

manifest_path = models / "manifest.json"
manifest = json.loads(manifest_path.read_text())
for name, build in BUILDERS.items():
    cs.reset_scene()
    objs, extra = build()
    bpy.context.view_layer.update()     # object transforms set by builders -> matrix_world
    los, his = zip(*(cs.bbox(o) for o in objs))
    entry = {"group": "procedural", "file": f"procedural/{name}.glb",
             "size": [round(max(h.x for h in his) - min(l.x for l in los), 3), round(max(h.z for h in his), 3),
                      round(max(h.y for h in his) - min(l.y for l in los), 3)],
             "tris": sum(cs.tri_count(o) for o in objs), **extra}
    cs.export_glb(models / "procedural" / f"{name}.glb", objs)
    manifest["assets"][name] = entry
    manifest_path.write_text(json.dumps(manifest, indent=1) + "\n")
    print(f"PROC {name} {entry}")
    (gen_out / name).mkdir(parents=True, exist_ok=True)
    cs.render_views(objs, str(gen_out / name / "final_preview.png"))
