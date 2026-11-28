"""THE ONE skeleton (design decision 8): a T-pose biped rig fitted to any pawn
mesh by measurement, plus clips keyed in armature space. Both pawns get the
same bone names so the bust setpiece drives either with one AnimationPlayer.

Mesh contract: T-pose, feet on z=0, facing Blender +Y (Godot -Z).
"""
import math

import bpy
from mathutils import Quaternion, Vector

FPS = 30
X, Y, Z = Vector((1, 0, 0)), Vector((0, 1, 0)), Vector((0, 0, 1))
SIDES = (("R", 1), ("L", -1))   # facing +Y, the pawn's right hand is +X


def _q(axis: Vector, deg: float) -> Quaternion:
    return Quaternion(axis, math.radians(deg))


def _measure(mesh) -> dict:
    co = [v.co for v in mesh.data.vertices]
    h = max(c.z for c in co)
    arm = [c for c in co if abs(c.x) > 0.28 * h]
    feet = [c for c in co if c.z < 0.08 * h]
    torso = [c for c in co if 0.5 * h < c.z < 0.7 * h and abs(c.x) < 0.1 * h]
    return {"h": h, "arm_z": sum(c.z for c in arm) / len(arm), "tip": max(abs(c.x) for c in co),
            "leg_x": sum(abs(c.x) for c in feet) / len(feet),
            "y0": sum(c.y for c in torso) / len(torso), "foot_y": sum(c.y for c in feet) / len(feet)}


def _build_armature(m: dict):
    h, y0, az = m["h"], m["y0"], m["arm_z"]
    sh = 0.105 * h
    reach = m["tip"] - sh
    data = bpy.data.armatures.new("rig")
    arm = bpy.data.objects.new("rig", data)
    bpy.context.scene.collection.objects.link(arm)
    bpy.ops.object.select_all(action="DESELECT")
    arm.select_set(True)
    bpy.context.view_layer.objects.active = arm
    bpy.ops.object.mode_set(mode="EDIT")

    def bone(name, head, tail, parent=None):
        b = data.edit_bones.new(name)
        b.head, b.tail = Vector(head), Vector(tail)
        if parent:
            b.parent = data.edit_bones[parent]
        return b

    chest_top = max(az + 0.01 * h, 0.76 * h)
    bone("root", (0, y0, 0), (0, y0 + 0.15 * h, 0))
    bone("hips", (0, y0, 0.52 * h), (0, y0, 0.60 * h), "root")
    bone("spine", (0, y0, 0.60 * h), (0, y0, 0.70 * h), "hips")
    bone("chest", (0, y0, 0.70 * h), (0, y0, chest_top), "spine")
    bone("neck", (0, y0, chest_top), (0, y0, chest_top + 0.05 * h), "chest")
    bone("head", (0, y0, chest_top + 0.05 * h), (0, y0, h), "neck")
    for tag, s in SIDES:
        bone(f"upper_arm.{tag}", (s * sh, y0, az), (s * (sh + 0.42 * reach), y0, az), "chest")
        bone(f"forearm.{tag}", (s * (sh + 0.42 * reach), y0, az), (s * (sh + 0.80 * reach), y0, az), f"upper_arm.{tag}")
        bone(f"hand.{tag}", (s * (sh + 0.80 * reach), y0, az), (s * m["tip"], y0, az), f"forearm.{tag}")
        lx, fy = s * m["leg_x"], m["foot_y"]
        bone(f"thigh.{tag}", (lx, y0, 0.50 * h), (lx, y0, 0.27 * h), "hips")
        bone(f"shin.{tag}", (lx, y0, 0.27 * h), (lx, y0, 0.05 * h), f"thigh.{tag}")
        bone(f"foot.{tag}", (lx, y0, 0.05 * h), (lx, fy + 0.07 * h, 0.01 * h), f"shin.{tag}")
    bpy.ops.object.mode_set(mode="OBJECT")
    return arm


def _skin(mesh, arm, m: dict, falloff: float = 4.0) -> None:
    """Region-gated distance skin. Each vertex blends its two nearest bone
    segments, but only bones allowed in its body region: a T-pose puts the
    ribs right under the arm bones and the thighs side by side, and ungated
    weights (bone heat included, on these meshes) web the armpits and crotch."""
    h, sh, az = m["h"], 0.105 * m["h"], m["arm_z"]
    bones = [b for b in arm.data.bones if b.name != "root"]
    groups = {b.name: mesh.vertex_groups.new(name=b.name) for b in bones}

    def allowed(bone_name: str, co) -> bool:
        base, _, tag = bone_name.partition(".")
        side = {"R": 1, "L": -1}.get(tag, 0)
        if base in ("upper_arm", "forearm", "hand"):
            # next to the torso only the sleeve itself follows the arm; the
            # flank below it stays on the chest or the armpit webs
            near_torso = side * co.x < sh * 1.6
            return side * co.x > sh * 0.9 and co.z > az - (0.045 if near_torso else 0.12) * h
        if base in ("thigh", "shin", "foot"):
            return side * co.x > -0.01 * h and co.z < 0.56 * h
        return abs(co.x) < sh * 1.35

    for v in mesh.data.vertices:
        dists = []
        for b in bones:
            if not allowed(b.name, v.co):
                continue
            a, c = b.head_local, b.tail_local
            t = max(0.0, min(1.0, (v.co - a).dot(c - a) / (c - a).length_squared))
            dists.append(((v.co - (a + (c - a) * t)).length, b.name))
        raw = [(max(d, 1e-4) ** -falloff, name) for d, name in sorted(dists)[:2]]
        total = sum(w for w, _ in raw)
        for w, name in raw:
            groups[name].add([v.index], w / total, "REPLACE")
    mod = mesh.modifiers.new("rig", "ARMATURE")
    mod.object = arm
    mesh.parent = arm


# ---------------------------------------------------------------- clips
# Each clip: length in frames, fn(t in 0..1) -> ({bone: armature-space
# quaternion}, hips lift as a fraction of height). Rotations compose down the
# chain, written as if the parent were at rest.
ARMS_DOWN = 64.0


def _arms(pose: dict, swing_r: float = 0.0, swing_l: float = 0.0, elbow: float = 12.0,
          down: float = ARMS_DOWN, tuck: float = 0.0) -> None:
    """swing = forward(+)/back(-) at the shoulder, elbow = curl, tuck = forearms
    folding in across the body (behind the back when the arm hangs)."""
    pose["upper_arm.R"] = _q(X, swing_r) @ _q(Y, down)
    pose["upper_arm.L"] = _q(X, swing_l) @ _q(Y, -down)
    pose["forearm.R"] = _q(Y, tuck) @ _q(Z, elbow)
    pose["forearm.L"] = _q(Y, -tuck) @ _q(Z, -elbow)


def _idle(t):
    pose = {"spine": _q(X, 1.5 * math.sin(2 * math.pi * t)), "head": _q(X, -2.0 * math.sin(2 * math.pi * t))}
    _arms(pose)
    return pose, 0.0


def _walk(t):
    p = 2 * math.pi * t
    s = math.sin(p)
    pose = {"thigh.R": _q(X, 32 * s), "thigh.L": _q(X, -32 * s),
            "shin.R": _q(X, -(6 + 36 * max(0.0, math.cos(p)))),
            "shin.L": _q(X, -(6 + 36 * max(0.0, -math.cos(p)))),
            "spine": _q(X, -4.0), "chest": _q(Z, 5 * s)}
    _arms(pose, swing_r=-24 * s, swing_l=24 * s, elbow=18)
    return pose, 0.012 * abs(math.cos(p))


def _yank(t):
    pull = abs(math.sin(2 * math.pi * t)) * (1.0 - t)        # two pumps, dying out
    settle = min(1.0, t / 0.12) * (1.0 - max(0.0, (t - 0.85) / 0.15))
    # reach in low and lean on it, then haul back with the whole body
    pose = {"spine": _q(X, (-26 + 42 * pull) * settle), "hips": _q(X, 8 * pull * settle),
            "thigh.R": _q(X, 20 * settle), "thigh.L": _q(X, -14 * settle), "shin.L": _q(X, -14 * settle)}
    _arms(pose, swing_r=40 * settle, swing_l=40 * settle, elbow=8 + 40 * pull * settle)
    for tag, s in SIDES:                                      # both hands on one handle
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
    hang = -(recline - 10)          # torso leans back, so plumb arms swing back relative to it
    _arms(pose, swing_r=hang, swing_l=hang, elbow=14, down=70)
    return pose, -0.24


def _cuffed(t):
    breath = math.sin(2 * math.pi * t)
    pose = {"spine": _q(X, -14 + breath), "head": _q(X, -24)}
    _arms(pose, swing_r=-30, swing_l=-30, elbow=0, down=82, tuck=58)
    return pose, 0.0


CLIPS = {"idle": (60, _idle), "walk": (30, _walk), "yank": (36, _yank),
         "dragged": (40, _dragged), "cuffed": (60, _cuffed)}


def _bake_clip(arm, name: str, height: float) -> None:
    frames, fn = CLIPS[name]
    action = bpy.data.actions.new(name)
    arm.animation_data.action = action
    rest = {b.name: b.matrix_local.to_quaternion() for b in arm.data.bones}
    for frame in range(0, frames + 1, 2):
        pose, lift = fn(frame / frames)
        for pb in arm.pose.bones:
            q = pose.get(pb.name)
            # armature-space rotation -> the bone's own rest frame
            pb.rotation_quaternion = (rest[pb.name].inverted() @ q @ rest[pb.name]) if q else Quaternion()
            pb.keyframe_insert("rotation_quaternion", frame=frame)
        hips = arm.pose.bones["hips"]
        hips.location = (0, lift * height, 0)   # hips bone points up: local Y is world up
        hips.keyframe_insert("location", frame=frame)
    track = arm.animation_data.nla_tracks.new()
    track.name = name
    track.strips.new(name, 0, action)
    arm.animation_data.action = None
    for pb in arm.pose.bones:
        pb.rotation_quaternion = Quaternion()
        pb.location = (0, 0, 0)


def rig(mesh, clips: list[str]):
    m = _measure(mesh)
    arm = _build_armature(m)
    _skin(mesh, arm, m)
    bpy.context.scene.render.fps = FPS
    arm.animation_data_create()
    for name in clips:
        _bake_clip(arm, name, m["h"])
    print(f"RIG {mesh.name} measure={ {k: round(v, 3) for k, v in m.items()} }")
    return arm


def pose_at(arm, clip: str, t: float) -> None:
    """Hold one clip pose (preview renders)."""
    pose, _lift = CLIPS[clip][1](t)
    rest = {b.name: b.matrix_local.to_quaternion() for b in arm.data.bones}
    for pb in arm.pose.bones:
        q = pose.get(pb.name)
        pb.rotation_quaternion = (rest[pb.name].inverted() @ q @ rest[pb.name]) if q else Quaternion()
    bpy.context.view_layer.update()
