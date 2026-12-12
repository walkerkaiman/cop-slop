"""Make the Flight @ 88 folding airframe. Run: bash art/blender/run.sh flight_kit.py"""

import sys
from pathlib import Path
import bpy
import bmesh

sys.path.insert(0, str(Path(__file__).parent))
import cs_common as cs

cs.reset_scene()
mesh = bpy.data.meshes.new("Gulf Racer")
obj = bpy.data.objects.new("Airframe", mesh)
bpy.context.collection.objects.link(obj)
for name, rgb, metal in [
    ("Porcelain", (0.92, 0.87, 0.73), 0.23),
    ("Tangerine", (0.98, 0.103, 0.015), 0.24),
    ("Graphite", (0.022, 0.035, 0.055), 0.55),
    ("Alloy", (0.28, 0.38, 0.48), 0.8),
    ("Navigation", (0.04, 0.75, 1), 0.1),
]:
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    n = m.node_tree.nodes.get("Principled BSDF")
    n.inputs["Base Color"].default_value = (*rgb, 1)
    n.inputs["Roughness"].default_value = 0.34
    n.inputs["Metallic"].default_value = metal
    if name == "Navigation":
        n.inputs["Emission Color"].default_value = (*rgb, 1)
        n.inputs["Emission Strength"].default_value = 3
    mesh.materials.append(m)
bm = bmesh.new()


# Coordinates in the car frame: (nose, starboard, up). Separate closed shells
# share the material palette, and export as one non-colliding accessory.
def prism(a, b, color):
    va, vb = ([bm.verts.new((x, -z, y)) for x, z, y in section] for section in (a, b))
    for vs in [va, vb] + [[va[i - 1], va[i], vb[i], vb[i - 1]] for i in range(len(va))]:
        bm.faces.new(vs).material_index = color


for sign in (-1, 1):

    def section(z, u0, u1):
        f = (z - 0.63) / 3.49
        chord = 2.04 - 1.31 * f
        lead = 1.1 - 1.72 * f
        top = 0.12 + 0.24 * f
        depth = 0.175 - 0.104 * f
        return [
            (lead - u * chord, z * sign, top - h * depth)
            for u, h in [(u0, 0), (u1, 0), (u1, 1), (u0, 1)]
        ]

    # Swept main wing with painted stripes, contrasting slats and flaps.
    for a, b, c in [
        (0.63, 1.18, 2),
        (1.18, 1.35, 1),
        (1.35, 2.85, 0),
        (2.85, 3.16, 1),
        (3.16, 3.34, 0),
        (3.34, 3.89, 1),
        (3.89, 4.12, 2),
    ]:
        for u, v, ink in [
            (0, 0.079, 3),
            (0.079, 0.80, c),
            (0.80, 0.823, 2),
            (0.823, 1, c if a > 3 else 3),
        ]:
            prism(section(a, u, v), section(b, u, v), ink)

    def upright(z, base, x0, x1, h, sweep):
        return [
            (x0, z * sign, base),
            (x1, z * sign, base),
            (x1 - sweep, z * sign, base + h),
            (x0 - 0.09, z * sign, base + h),
        ]

    prism(
        upright(4.01, 0.32, -1.35, -0.66, 0.49, 0.42),
        upright(4.11, 0.32, -1.35, -0.66, 0.49, 0.42),
        1,
    )
    prism(
        upright(4.0, 0.73, -1.46, -1.02, 0.09, 0.09),
        upright(4.12, 0.73, -1.46, -1.02, 0.09, 0.09),
        4,
    )
    # Twin tail fins and horizontal stabilizers on the rear deck.
    prism(
        upright(0.67, 0.10, -2.36, -1.24, 0.96, 0.76),
        upright(0.79, 0.10, -2.36, -1.24, 0.96, 0.76),
        2,
    )
    prism(
        upright(0.66, 0.84, -2.44, -1.82, 0.2, 0.18),
        upright(0.8, 0.84, -2.44, -1.82, 0.2, 0.18),
        1,
    )

    def tail(z, dx):
        return [
            (x + dx, z * sign, h)
            for x, h in [(-1.48, 0.44), (-2.32, 0.44), (-2.32, 0.33), (-1.48, 0.33)]
        ]

    prism(tail(0.25, 0), tail(1.7, -0.27), 0)
    prism(tail(1.7, -0.27), tail(1.93, -0.34), 1)
bmesh.ops.recalc_face_normals(bm, faces=list(bm.faces))
bm.to_mesh(mesh)
bm.free()
mod = obj.modifiers.new("Rounded leading edges", "BEVEL")
mod.width = 0.009
mod.segments = 2
cs.export_glb(
    Path(__file__).resolve().parents[2] / "assets/models/procedural/flight_kit.glb",
    [obj],
)
