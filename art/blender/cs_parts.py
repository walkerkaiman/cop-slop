"""Vehicle segmentation: split a painted one-piece vehicle into the parts the
game animates or knocks off. Works on the placed body (Blender frame: +Y front,
+X the vehicle's right, z=0 ground), every part parented to one root empty.

  wheels   four clean lathed wheels replace the fused ones (spin + steer)
  door     driver door on a front hinge (cops bail out; the bust rip-out)
  bumpers  front/rear slabs that can detach (condition damage)
  lightbar roof bar split left/right as self-lit lamps (flash by toggling)
  rotor    helicopter main rotor on its mast
"""
import math

import bmesh
import bpy
from mathutils import Vector

import cs_common as cs

DARK = (0.012, 0.012, 0.014)


def _godot(v) -> list[float]:
    """Blender (x, y front, z up) -> Godot (x, y up, z back)."""
    return [round(v[0], 3), round(v[2], 3), round(-v[1], 3)]


def _set_active(obj) -> None:
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj


def split_faces(body, name: str, keep, pivot=None):
    """Move every face for which keep(face) is true into a new object whose
    origin is `pivot` (default: the faces' bbox centre). None when nothing matched."""
    bm = bmesh.new()
    bm.from_mesh(body.data)
    bm.normal_update()
    picked = {f.index for f in bm.faces if keep(f)}
    bm.free()
    if not picked:
        return None
    part = body.copy()
    part.data = body.data.copy()
    part.name = part.data.name = name
    bpy.context.scene.collection.objects.link(part)
    for obj, doomed in ((part, lambda i: i not in picked), (body, lambda i: i in picked)):
        bm = bmesh.new()
        bm.from_mesh(obj.data)
        bmesh.ops.delete(bm, geom=[f for f in bm.faces if doomed(f.index)], context="FACES")
        bm.to_mesh(obj.data)
        bm.free()
    lo, hi = cs.bbox(part)
    origin = Vector(pivot) if pivot is not None else (lo + hi) / 2
    for v in part.data.vertices:
        v.co -= origin
    part.location = origin
    part.rotation_mode = "XYZ"      # glTF import leaves quaternion mode; parts get posed with eulers
    part.parent = body.parent
    return part


def score(body, planes) -> None:
    """Cut edges into the mesh along axis planes [(axis index, value), ...] so a
    following split_faces separates along straight lines, not a triangle zigzag."""
    bm = bmesh.new()
    bm.from_mesh(body.data)
    for axis, value in planes:
        co, no = Vector((0, 0, 0)), Vector((0, 0, 0))
        co[axis], no[axis] = value, 1.0
        bmesh.ops.bisect_plane(bm, geom=list(bm.verts) + list(bm.edges) + list(bm.faces),
                               plane_co=co, plane_no=no, dist=1e-5)
    bm.to_mesh(body.data)
    bm.free()


def _dark_box(name: str, lo, hi, parent):
    bpy.ops.mesh.primitive_cube_add(size=1)
    box = bpy.context.active_object
    box.name = box.data.name = name
    box.scale = (hi[0] - lo[0], hi[1] - lo[1], hi[2] - lo[2])
    box.location = ((lo[0] + hi[0]) / 2, (lo[1] + hi[1]) / 2, (lo[2] + hi[2]) / 2)
    box.data.materials.append(bpy.data.materials.get("underbody") or cs.flat_material("underbody", DARK, 0.95))
    _set_active(box)
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    box.parent = parent
    return box


def _dark_frustum(name: str, parent, z0: float, z1: float, bottom, top):
    """Dark tapered block; bottom/top = (half width, y rear, y front). A car
    body leans in toward the roof, so a straight box would poke through it."""
    bm = bmesh.new()
    rings = [[bm.verts.new(p) for p in ((-hw, yr, z), (hw, yr, z), (hw, yf, z), (-hw, yf, z))]
             for (hw, yr, yf), z in ((bottom, z0), (top, z1))]
    bm.faces.new(rings[0])
    bm.faces.new(rings[1])
    for i in range(4):
        bm.faces.new((rings[0][i], rings[0][(i + 1) % 4], rings[1][(i + 1) % 4], rings[1][i]))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    mesh = bpy.data.meshes.new(name)
    bm.to_mesh(mesh)
    bm.free()
    mesh.materials.append(bpy.data.materials.get("underbody") or cs.flat_material("underbody", DARK, 0.95))
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.scene.collection.objects.link(obj)
    obj.parent = parent
    return obj


# ------------------------------------------------------------------ wheels
def find_wheels(body, stretch: float) -> list[dict]:
    """Locate the four fused wheels from their ground contact patches.
    Radius comes from the chord the tyre cuts at a known height above ground
    (chord measured along the length, so undo the length stretch)."""
    height = cs.bbox(body)[1].z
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
            wheels.append({"sx": sx, "sy": sy, "x_out": x_out, "y": yc,
                           "r": (chord * chord + zs * zs) / (2 * zs)})
    radius = sum(sorted(w["r"] for w in wheels)[1:3]) / 2   # one tyre size; median pair is the robust read
    x_out = sum(w["x_out"] for w in wheels) / 4             # one track width, one y per axle
    for w in wheels:
        w["r"], w["x_out"] = radius, x_out
        w["y"] = sum(o["y"] for o in wheels if o["sy"] == w["sy"]) / 2
    return wheels


def build_wheels(body, root, stretch: float) -> tuple[dict, list[dict]]:
    wheels = find_wheels(body, stretch)
    r = wheels[0]["r"]
    width = r * 0.6
    bm = bmesh.new()
    bm.from_mesh(body.data)
    doomed = [f for f in bm.faces if any(
        all(v.co.x * w["sx"] > w["x_out"] - width * 1.25
            and math.hypot((v.co.y - w["y"]) / stretch, v.co.z - r) < r * 1.06 for v in f.verts)
        for w in wheels)]
    bmesh.ops.delete(bm, geom=doomed, context="FACES")
    bm.to_mesh(body.data)
    bm.free()
    # dark tub behind the open arches (and behind any bumper that comes off)
    x_in = wheels[0]["x_out"] - width * 0.9
    y_f = max(w["y"] for w in wheels) + r * 1.15 * stretch
    y_r = min(w["y"] for w in wheels) - r * 1.15 * stretch
    _dark_box("underbody", (-x_in, y_r, r * 0.8), (x_in, y_f, r * 2.25), root)
    mesh = cs.make_wheel(r, width)
    info = {"radius": round(r, 3), "width": round(width, 3), "nodes": {}}
    for w in wheels:
        name = f"wheel_{'f' if w['sy'] > 0 else 'r'}{'r' if w['sx'] > 0 else 'l'}"
        obj = bpy.data.objects.new(name, mesh)
        bpy.context.scene.collection.objects.link(obj)
        obj.location = (w["sx"] * (w["x_out"] - width / 2), w["y"], r)
        if w["sx"] < 0:
            obj.rotation_euler = (0, 0, math.pi)
        obj.parent = root
        info["nodes"][name] = _godot(obj.location)
    return info, wheels


# ------------------------------------------------------------------ door
DOOR_OPEN_DEG = -65.0   # about Godot +Y at the hinge: left door swings out to -X


def build_door(body, root, wheels: list[dict], stretch: float) -> dict | None:
    """Driver (left, -X) front door: the outward-facing side shell between the
    front arch and the B-pillar, from the sill up through the side glass."""
    lo, hi = cs.bbox(body)
    r = wheels[0]["r"]
    front_axle = max(w["y"] for w in wheels)
    wheelbase = front_axle - min(w["y"] for w in wheels)
    y_hinge = front_axle - r * 1.3 * stretch
    y_latch = y_hinge - wheelbase * 0.40
    sill = r * 1.05
    top = _roof(body)[0] - 0.04          # stop under the roof panel: rails and bars stay on the body

    score(body, [(1, y_hinge), (1, y_latch), (2, sill)])

    def faces_left(f) -> bool:
        c = f.calc_center_median()
        return (c.x < 0 and y_latch < c.y < y_hinge and sill < c.z < top
                and f.normal.x < -0.35 and f.normal.z < 0.75)

    # The body is a hollow skin with scraps inside it, and plenty of those also
    # face left. The door is only the outermost layer: per height band, within
    # SHELL of the furthest-out candidate (the side leans in toward the roof).
    band, shell = 0.05, 0.10
    bm = bmesh.new()
    bm.from_mesh(body.data)
    bm.normal_update()
    outer = {}
    for f in bm.faces:
        if faces_left(f):
            c = f.calc_center_median()
            key = int(c.z / band)
            outer[key] = min(outer.get(key, 0.0), c.x)
    bm.free()

    def is_door(f) -> bool:
        c = f.calc_center_median()
        return faces_left(f) and c.x < outer[int(c.z / band)] + shell

    bm = bmesh.new()
    bm.from_mesh(body.data)
    bm.normal_update()
    xs = [f.calc_center_median().x for f in bm.faces if is_door(f)]
    bm.free()
    if len(xs) < 20:
        return None
    hinge = (min(xs), y_hinge, (sill + hi.z) / 2)
    door = split_faces(body, "door_fl", is_door, pivot=hinge)
    _adopt_mirror(body, door, y_hinge, (sill + hi.z) / 2)
    # inner skin: the shell is single-sided and would vanish seen from the cabin
    bm = bmesh.new()
    bm.from_mesh(door.data)
    skin = bmesh.ops.duplicate(bm, geom=list(bm.faces))
    inner = [g for g in skin["geom"] if isinstance(g, bmesh.types.BMFace)]
    bmesh.ops.reverse_faces(bm, faces=inner)
    door.data.materials.append(bpy.data.materials.get("underbody") or cs.flat_material("underbody", DARK, 0.95))
    slot = len(door.data.materials) - 1
    for f in inner:
        f.material_index = slot
    for v in {v for f in inner for v in f.verts}:
        v.co.x += 0.03
    bm.to_mesh(door.data)
    bm.free()
    # dark cabin so the opening is not a view straight through the car
    half = -min(xs)
    _dark_frustum("cabin", root, z0=sill, z1=hi.z * 0.86,
                  bottom=(half * 0.85, y_latch - wheelbase * 0.35, y_hinge - 0.05),
                  top=(half * 0.5, y_latch - wheelbase * 0.35 + 0.3, y_hinge - 0.6))
    return {"node": "door_fl", "hinge": _godot(hinge), "axis": "y", "open_deg": DOOR_OPEN_DEG}


def _adopt_mirror(body, door, y_hinge: float, z_min: float, reach: float = 0.3, max_verts: int = 400) -> None:
    """The wing mirror hangs off the door's front corner, but its faces point
    every way, so the door cut leaves it behind as loose islands. Small islands
    outside the door skin, above mid-door and near the hinge line go with it."""
    lo = cs.bbox(door)[0]
    skin = lo.x + 0.08                                  # left door: outermost = most -x
    orphans = set()
    for island in cs.islands(body):
        if len(island) > max_verts:
            continue
        co = [body.data.vertices[i].co for i in island]
        if (sum(c.x for c in co) / len(co) < skin and min(c.z for c in co) > z_min
                and all(abs(c.y - y_hinge) < reach and c.x > lo.x - reach for c in co)):
            orphans.update(island)
    if not orphans:
        return
    bits = split_faces(body, door.name + "_mirror", lambda f: all(v.index in orphans for v in f.verts))
    if bits is None:
        return
    bpy.context.view_layer.update()     # join reads matrix_world; both origins were just set
    bpy.ops.object.select_all(action="DESELECT")
    bits.select_set(True)
    door.select_set(True)
    bpy.context.view_layer.objects.active = door
    bpy.ops.object.join()


# ------------------------------------------------------------------ bumpers
def build_bumpers(body, root) -> dict:
    lo, hi = cs.bbox(body)
    depth, top = 0.24, hi.z * 0.36
    score(body, [(1, hi.y - depth), (1, lo.y + depth), (2, top)])
    out = {}
    for name, test in (("bumper_front", lambda c: c.y > hi.y - depth), ("bumper_rear", lambda c: c.y < lo.y + depth)):
        part = split_faces(body, name, lambda f, t=test: t(f.calc_center_median()) and f.calc_center_median().z < top)
        if part is None:
            continue
        out[name] = _godot(part.location)
        # dark plate just behind it, so a knocked-off bumper leaves a hole with a back
        plo, phi = cs.bbox(part)
        y = (hi.y - depth - 0.03) if name == "bumper_front" else (lo.y + depth + 0.03)
        half = (phi.x - plo.x) / 2 * 0.72
        _dark_box(name + "_backing", (-half, y - 0.01, plo.z + (top - plo.z) * 0.5), (half, y + 0.01, top), root)
    return out


# ------------------------------------------------------------------ lightbar
def _roof(body, step: float = 0.015, roof_run: float = 0.9) -> tuple[float, float, float]:
    """(z, y rear, y front) of the roof panel: walking down from the top, the
    first slice whose faces run more than `roof_run` metres fore-aft (a bar or
    antenna is short along the car; the roof is not). Extents are read a little
    lower, where the slice spans the whole panel."""
    bm = bmesh.new()
    bm.from_mesh(body.data)
    centers = [f.calc_center_median() for f in bm.faces]
    bm.free()
    z = max(c.z for c in centers)
    while z > 0:
        ys = [c.y for c in centers if z - step < c.z <= z]
        if ys and max(ys) - min(ys) > roof_run:
            ys = [c.y for c in centers if z - 4 * step < c.z <= z]
            return z, min(ys), max(ys)
        z -= step
    raise RuntimeError("roof not found")


LAMPS = (("lamp_l", -1, (0.9, 0.03, 0.03)), ("lamp_r", 1, (0.03, 0.1, 0.9)))   # red left, blue right
BAR_MIN_SPAN = 0.6      # narrower than this above the roof is an antenna, not a bar


def build_lightbar(body, root) -> dict:
    """Roof bar as two self-lit lamps (code flashes them by toggling visibility
    or emission energy). A generated bar is split at the centreline and emits
    its own painted colours; a vehicle that came without one gets a plain bar."""
    roof, y_rear, y_front = _roof(body)
    bm = bmesh.new()
    bm.from_mesh(body.data)
    above = [f.calc_center_median() for f in bm.faces if f.calc_center_median().z > roof + 0.01]
    bm.free()
    out = {}
    if above and max(c.x for c in above) - min(c.x for c in above) > BAR_MIN_SPAN:
        widest = max(above, key=lambda c: abs(c.x))
        for name, side, _color in LAMPS:
            def is_lamp(f, s=side) -> bool:
                c = f.calc_center_median()
                return c.z > roof + 0.01 and c.x * s > 0 and abs(c.y - widest.y) < 0.3
            part = split_faces(body, name, is_lamp)
            if part is None:
                continue
            mat = part.data.materials[0].copy()
            mat.name = name
            bsdf = mat.node_tree.nodes["Principled BSDF"]
            mat.node_tree.links.new(bsdf.inputs["Base Color"].links[0].from_socket, bsdf.inputs["Emission Color"])
            bsdf.inputs["Emission Strength"].default_value = 1.0
            part.data.materials[0] = mat
            out[name] = _godot(part.location)
        return out
    y = y_front - (y_front - y_rear) * 0.3
    for name, side, color in LAMPS:
        bpy.ops.mesh.primitive_cube_add(size=1)
        lamp = bpy.context.active_object
        lamp.name = lamp.data.name = name
        lamp.scale = (0.5, 0.26, 0.09)
        lamp.location = (side * 0.26, y, roof + 0.045)
        mat = cs.flat_material(name, color, 0.3)
        bsdf = mat.node_tree.nodes["Principled BSDF"]
        bsdf.inputs["Emission Color"].default_value = (*color, 1)
        bsdf.inputs["Emission Strength"].default_value = 1.0
        lamp.data.materials.append(mat)
        lamp.parent = root
        out[name] = _godot(lamp.location)
    return out


# ------------------------------------------------------------------ rotor
def build_rotor(body, root) -> dict:
    """Main rotor = everything above the cabin roof, pivoting on the mast."""
    lo, hi = cs.bbox(body)
    disc = hi.z * 0.80
    bm = bmesh.new()
    bm.from_mesh(body.data)
    top = [f.calc_center_median() for f in bm.faces if f.calc_center_median().z > disc]
    bm.free()
    if not top:
        return {}
    # mast: the craft is symmetric, so x = 0; fore-aft, the hub is where the
    # blade faces crowd the centreline
    hub = [c.y for c in top if abs(c.x) < 0.3]
    cy = sum(hub) / len(hub) if hub else sum(c.y for c in top) / len(top)
    part = split_faces(body, "rotor_main", lambda f: f.calc_center_median().z > disc, pivot=(0.0, cy, disc))
    return {"rotor_main": {"pivot": _godot(part.location), "axis": "y"}}


def segment(body, root, parts: list[str], stretch: float) -> dict:
    """Run the requested splits in dependency order; returns manifest fields."""
    info, wheels = {}, None
    if "wheels" in parts:
        info["wheels"], wheels = build_wheels(body, root, stretch)
    if "door" in parts and wheels:
        door = build_door(body, root, wheels, stretch)
        if door:
            info["door"] = door
    if "bumpers" in parts:
        info["bumpers"] = build_bumpers(body, root)
    if "lightbar" in parts:
        info["lamps"] = build_lightbar(body, root)
    if "rotor" in parts:
        info.update(build_rotor(body, root))
    return info
