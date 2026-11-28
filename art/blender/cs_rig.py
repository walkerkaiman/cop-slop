"""Pawn rigging on THE ONE skeleton (design decision 8).

The skeleton is Quaternius' Universal Animation Library humanoid (CC0, 65
bones, T-pose): every free clip in that library then plays on a pawn with no
retargeting. UniRig supplies what a generated mesh lacks, joint positions and
skin weights; this module moves those onto the library skeleton:

  conform   pose the UniRig rig so each limb points the way the library rest
            pose does, and bake that into the mesh
  fit       slide the library joints onto the pawn's joints (lengths change,
            orientations and rolls stay, so library rotations still mean the same)
  bind      UniRig's weights, renamed to the library bones

Clips come from the library by name, or from the procedural poses at the
bottom for the game events the library has nothing for.
"""
import math
from pathlib import Path

import bpy
from mathutils import Matrix, Quaternion, Vector

import cs_common as cs

FPS = 30
# the joint each library bone points at; conform aligns these directions
AIM = {"pelvis": "spine_01", "spine_01": "spine_02", "spine_02": "spine_03", "spine_03": "neck_01",
       "neck_01": "Head"}
for _s in "lr":
    AIM.update({f"clavicle_{_s}": f"upperarm_{_s}", f"upperarm_{_s}": f"lowerarm_{_s}",
                f"lowerarm_{_s}": f"hand_{_s}", f"hand_{_s}": f"middle_01_{_s}",
                f"thigh_{_s}": f"calf_{_s}", f"calf_{_s}": f"foot_{_s}", f"foot_{_s}": f"ball_{_s}"})


def _set_active(obj) -> None:
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj


# ------------------------------------------------------------- library
def load_library(ual_dir: Path):
    """Import every library GLB into an EMPTY scene; keep one armature (all
    actions bind to it by bone name) and return it with the mannequin height
    the clips were authored at."""
    keep, height = None, None
    for glb in sorted(ual_dir.rglob("UAL*_Standard.glb")):
        for obj in cs.import_glb(glb):
            if obj.type == "ARMATURE" and keep is None:
                keep = obj
            elif obj.type == "MESH" and obj.vertex_groups and height is None:
                height = cs.bbox(obj)[1].z
    if keep is None or height is None:
        raise SystemExit(f"no UAL*_Standard.glb with a mannequin under {ual_dir} (run art/gen/fetch_ual.sh)")
    for obj in [o for o in bpy.data.objects if o is not keep]:
        bpy.data.objects.remove(obj)
    keep.name = "rig"
    for track in list(keep.animation_data.nla_tracks):
        keep.animation_data.nla_tracks.remove(track)
    keep.animation_data.action = None
    reset_pose(keep)
    return keep, height


# ------------------------------------------------------------- UniRig -> library names
def map_unirig(arm) -> dict[str, str]:
    """UniRig bones are unnamed (bone_N); name them from topology and side.
    The pawn faces -Y like the library mannequin, so +X is its left."""
    bones = arm.data.bones
    head = {b.name: arm.matrix_world @ b.head_local for b in bones}
    root = next(b for b in bones if b.parent is None)
    out = {root.name: "pelvis"}

    def chain(bone) -> list:
        run = [bone]
        while len(run[-1].children) == 1:
            run.append(run[-1].children[0])
        return run

    def side(bone) -> str:
        return "l" if head[bone.name].x > 0 else "r"

    span = max(h.z for h in head.values()) - min(h.z for h in head.values())
    off_centre = span * 0.02
    spine_start = min(root.children, key=lambda c: abs(head[c.name].x))
    for leg in [c for c in root.children if c is not spine_start]:
        for bone, name in zip(chain(leg), ("thigh", "calf", "foot", "ball")):
            out[bone.name] = f"{name}_{side(leg)}"
    spine = chain(spine_start)                    # ends at the bone that forks into neck + clavicles
    names = {1: ["spine_03"], 2: ["spine_01", "spine_03"]}.get(
        len(spine), ["spine_01"] + ["spine_02"] * (len(spine) - 2) + ["spine_03"])
    for bone, name in zip(spine, names):
        out[bone.name] = name
    for branch in spine[-1].children:
        if abs(head[branch.name].x) < off_centre:  # neck
            for bone, name in zip(chain(branch), ("neck_01", "Head")):
                out[bone.name] = name
            continue
        s = side(branch)
        arm_chain = chain(branch)                 # ends at the hand, which forks into fingers
        for bone, name in zip(arm_chain, ("clavicle", "upperarm", "lowerarm", "hand")):
            out[bone.name] = f"{name}_{s}"
        hand = arm_chain[min(3, len(arm_chain) - 1)]
        along = (head[hand.name] - head[hand.parent.name]).normalized()
        # the finger chain that carries on down the arm is the fingers; the one that peels off is the thumb
        fingers = sorted(hand.children, key=lambda f: (head[f.name] - head[hand.name]).normalized().dot(along))
        for finger, name in zip(fingers, ("thumb", "middle") if len(fingers) > 1 else ("middle",)):
            for i, bone in enumerate(chain(finger)[:3]):
                out[bone.name] = f"{name}_0{i + 1}_{s}"
    return out


# ------------------------------------------------------------- conform / fit / bind
def conform(arm, mesh, names: dict[str, str], library) -> dict[str, Vector]:
    """Pose the UniRig rig limb-for-limb into the library rest pose, bake the
    mesh there, and return the posed joint positions by library name."""
    lib_head = {b.name: library.matrix_world @ b.head_local for b in library.data.bones}
    by_lib = {lib: uni for uni, lib in names.items()}
    world, inv = arm.matrix_world.copy(), arm.matrix_world.inverted()
    for bone in arm.data.bones:                    # data.bones is parent-first
        lib = names.get(bone.name)
        aim = AIM.get(lib)
        if aim not in by_lib:
            continue
        pb, child = arm.pose.bones[bone.name], arm.pose.bones[by_lib[aim]]
        at = world @ pb.head
        current = (world @ child.head - at).normalized()
        wanted = (lib_head[aim] - lib_head[lib]).normalized()
        turn = Matrix.Translation(at) @ current.rotation_difference(wanted).to_matrix().to_4x4() @ Matrix.Translation(-at)
        pb.matrix = inv @ turn @ world @ pb.matrix
        bpy.context.view_layer.update()
    joints = {lib: (world @ arm.pose.bones[uni].head).copy() for uni, lib in names.items()}
    _set_active(mesh)
    for mod in [m for m in mesh.modifiers if m.type == "ARMATURE"]:
        bpy.ops.object.modifier_apply(modifier=mod.name)
    keep = mesh.matrix_world.copy()
    mesh.parent = None
    mesh.matrix_world = keep
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    return joints


def fit(library, joints: dict[str, Vector], scale: float) -> None:
    """Move library joints onto the pawn's. Bone directions and rolls are left
    alone: conform already pointed the limbs the library's way."""
    _set_active(library)
    bpy.ops.object.mode_set(mode="EDIT")
    ebones = library.data.edit_bones
    for eb in ebones:
        eb.use_connect = False
    old_head = {eb.name: eb.head.copy() for eb in ebones}
    inv = library.matrix_world.inverted()
    new_head = {}
    for eb in ebones:                               # parent-first
        direction, length = (eb.tail - eb.head).normalized(), eb.length
        if eb.name in joints:
            head = inv @ joints[eb.name]
        elif eb.parent is None:
            head = old_head[eb.name]
        else:
            head = new_head[eb.parent.name] + (old_head[eb.name] - old_head[eb.parent.name]) * scale
        aim = AIM.get(eb.name)
        if eb.name in joints and aim in joints:
            length *= (joints[aim] - joints[eb.name]).length / (old_head[aim] - old_head[eb.name]).length
        else:
            length *= scale
        new_head[eb.name] = head
        eb.head, eb.tail = head, head + direction * length
    bpy.ops.object.mode_set(mode="OBJECT")


def bind(mesh, library, names: dict[str, str]) -> None:
    for group in mesh.vertex_groups:
        if group.name in names:
            group.name = "__" + names[group.name]   # two-step so a new name cannot land on an old one
    for group in mesh.vertex_groups:
        if group.name.startswith("__"):
            group.name = group.name[2:]
    mesh.parent = library
    mesh.matrix_parent_inverse = library.matrix_world.inverted()
    mod = mesh.modifiers.new("rig", "ARMATURE")
    mod.object = library


# ------------------------------------------------------------- clips
def _fcurves(action):
    for layer in action.layers:
        for strip in layer.strips:
            for bag in strip.channelbags:
                yield from bag.fcurves


def library_clip(name: str, source: str, travel: float):
    """Copy a library action under the game's clip name. Pelvis travel is in
    mannequin metres, so scale it to the pawn's leg length or feet float/sink."""
    if source not in bpy.data.actions:
        raise SystemExit(f"library has no clip {source!r}")
    action = bpy.data.actions[source].copy()
    action.name = name
    for fc in _fcurves(action):
        if fc.data_path in ('pose.bones["pelvis"].location', 'pose.bones["root"].location'):
            for key in fc.keyframe_points:
                key.co.y *= travel
                key.handle_left.y *= travel
                key.handle_right.y *= travel
            fc.update()
    return action


def push(arm, action) -> None:
    track = arm.animation_data.nla_tracks.new()
    track.name = action.name
    track.strips.new(action.name, 0, action)


def reset_pose(arm) -> None:
    for pb in arm.pose.bones:
        pb.rotation_mode = "QUATERNION"
        pb.rotation_quaternion = Quaternion()
        pb.location = (0, 0, 0)
        pb.scale = (1, 1, 1)


def hold(arm, action, frame: float) -> None:
    """Show one frame of one clip (preview renders); the NLA stack is muted."""
    arm.animation_data.use_nla = False
    arm.animation_data.action = action
    if action.slots:
        arm.animation_data.action_slot = action.slots[0]
    bpy.context.scene.frame_set(int(frame), subframe=frame - int(frame))
    bpy.context.view_layer.update()


# Procedural poses, written for a pawn facing +Y with its right hand on +X and
# then turned to the library's -Y facing. Rotations are in armature space and
# compose down the chain as if the parent were at rest.
X, Y, Z = Vector((1, 0, 0)), Vector((0, 1, 0)), Vector((0, 0, 1))
TURN = Quaternion(Z, math.pi)
BONE = {"hips": "pelvis", "spine": "spine_01", "chest": "spine_03", "neck": "neck_01", "head": "Head"}
for _tag, _s in (("R", "r"), ("L", "l")):
    BONE.update({f"upper_arm.{_tag}": f"upperarm_{_s}", f"forearm.{_tag}": f"lowerarm_{_s}",
                 f"thigh.{_tag}": f"thigh_{_s}", f"shin.{_tag}": f"calf_{_s}", f"foot.{_tag}": f"foot_{_s}"})
ARMS_DOWN = 64.0


def _q(axis: Vector, deg: float) -> Quaternion:
    return Quaternion(axis, math.radians(deg))


def _arms(pose: dict, swing: float = 0.0, elbow: float = 12.0, down: float = ARMS_DOWN, tuck: float = 0.0) -> None:
    """swing = forward(+)/back(-) at the shoulder, elbow = curl, tuck = forearms
    folding in across the body (behind the back when the arm hangs)."""
    pose["upper_arm.R"] = _q(X, swing) @ _q(Y, down)
    pose["upper_arm.L"] = _q(X, swing) @ _q(Y, -down)
    pose["forearm.R"] = _q(Y, tuck) @ _q(Z, elbow)
    pose["forearm.L"] = _q(Y, -tuck) @ _q(Z, -elbow)


def _yank(t):
    pull = abs(math.sin(2 * math.pi * t)) * (1.0 - t)        # two pumps, dying out
    settle = min(1.0, t / 0.12) * (1.0 - max(0.0, (t - 0.85) / 0.15))
    # reach in low and lean on it, then haul back with the whole body
    pose = {"spine": _q(X, (-26 + 42 * pull) * settle), "hips": _q(X, 8 * pull * settle),
            "thigh.R": _q(X, 20 * settle), "thigh.L": _q(X, -14 * settle), "shin.L": _q(X, -14 * settle)}
    _arms(pose, swing=40 * settle, elbow=8 + 40 * pull * settle)
    for tag, s in (("R", 1), ("L", -1)):                      # both hands on one handle
        pose[f"upper_arm.{tag}"] = _q(Z, 14 * s * settle) @ pose[f"upper_arm.{tag}"]
    return pose, -0.015 * settle


def _dragged(t):
    """Dead weight hauled backward by the armpits: reclined, chin on chest,
    arms hanging plumb, heels trailing."""
    sway = math.sin(2 * math.pi * t)
    recline = 26 + 12 + 8                                     # hips + spine + chest
    pose = {"hips": _q(X, 26), "spine": _q(X, 12 + 2 * sway), "chest": _q(X, 8),
            "neck": _q(Z, 8 * sway) @ _q(X, -30), "head": _q(X, -(recline - 6)),
            "thigh.R": _q(X, 36 + 4 * sway), "thigh.L": _q(X, 30 - 4 * sway),
            "shin.R": _q(X, -4), "shin.L": _q(X, -8), "foot.R": _q(X, 20), "foot.L": _q(X, 20)}
    _arms(pose, swing=-(recline - 10), elbow=14, down=70)     # plumb arms swing back relative to a reclined torso
    return pose, -0.24


def _cuffed(t):
    breath = math.sin(2 * math.pi * t)
    pose = {"spine": _q(X, -14 + breath), "head": _q(X, -24)}
    _arms(pose, swing=-30, elbow=0, down=82, tuck=58)
    return pose, 0.0


PROCEDURAL = {"yank": (36, _yank), "dragged": (40, _dragged), "cuffed": (60, _cuffed)}


def procedural_clip(arm, name: str, source: str, height: float):
    if source not in PROCEDURAL:
        raise SystemExit(f"no procedural clip {source!r}")
    frames, fn = PROCEDURAL[source]
    action = bpy.data.actions.new(name)
    arm.animation_data.action = action
    pelvis = arm.pose.bones["pelvis"]
    up = pelvis.bone.matrix_local.to_3x3().inverted()         # armature-space offset -> pelvis rest frame
    for frame in range(0, frames + 1, 2):
        pose, lift = fn(frame / frames)
        by_bone = {BONE[k]: TURN @ q @ TURN.inverted() for k, q in pose.items()}
        for pb in arm.pose.bones:
            rest = pb.bone.matrix_local.to_quaternion()
            q = by_bone.get(pb.name)
            # armature-space rotation -> the bone's own rest frame
            pb.rotation_quaternion = (rest.inverted() @ q @ rest) if q else Quaternion()
            pb.keyframe_insert("rotation_quaternion", frame=frame)
        pelvis.location = up @ Vector((0, 0, lift * height))
        pelvis.keyframe_insert("location", frame=frame)
    arm.animation_data.action = None
    reset_pose(arm)
    return action
