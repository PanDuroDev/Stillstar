"""Reads the animator-made source clips and turns them into editable motion on our skeleton.

A Motion holds, for every 1/60 s frame, each bone's rotation away from the T-pose in model
space, the hip position, and where the ankles belong. Space: Y up, facing +Z, left is +X.
"""

import os

import bpy
import numpy as np

import rig

CACHE = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", ".asset_cache", "character")
FIRST = os.path.join(CACHE, "AnimationLibrary_Godot_Standard.gltf")
SECOND = os.path.join(CACHE, "UAL2_Standard_RM.glb")
TO_RIG = np.array(((1, 0, 0), (0, 0, 1), (0, -1, 0)), float)

BODY = ["Hips", "Spine", "Chest", "UpperChest", "Neck", "Head"]
LIMBS = ["Shoulder", "UpperArm", "LowerArm", "Hand", "UpperLeg", "LowerLeg", "Foot", "ToeBase"]
FIRST_NAMES = dict(zip(BODY, ["DEF-hips", "DEF-spine.001", "DEF-spine.002", "DEF-spine.003", "DEF-neck", "DEF-head"]))
SECOND_NAMES = dict(zip(BODY, ["pelvis", "spine_01", "spine_02", "spine_03", "neck_01", "Head"]))
for _side in "LR":
    for _name, _a, _b in zip(
        LIMBS, ["shoulder", "upper_arm", "forearm", "hand", "thigh", "shin", "foot", "toe"],
        ["clavicle", "upperarm", "lowerarm", "hand", "thigh", "calf", "foot", "ball"],
    ):
        FIRST_NAMES["%s.%s" % (_name, _side)] = "DEF-%s.%s" % (_a, _side)
        SECOND_NAMES["%s.%s" % (_name, _side)] = "%s_%s" % (_b, _side.lower())
    for _finger in rig.FINGERS:
        for _joint in (1, 2, 3):
            _first = {"Thumb": "thumb", "Little": "f_pinky"}.get(_finger, "f_" + _finger.lower())
            _second = "pinky" if _finger == "Little" else _finger.lower()
            FIRST_NAMES["%s%d.%s" % (_finger, _joint, _side)] = "DEF-%s.%02d.%s" % (_first, _joint, _side)
            SECOND_NAMES["%s%d.%s" % (_finger, _joint, _side)] = "%s_%02d_%s" % (_second, _joint, _side.lower())
BONES = list(FIRST_NAMES)
PARENT = {"Spine": "Hips", "Chest": "Spine", "UpperChest": "Chest", "Neck": "UpperChest", "Head": "Neck", "Hips": None}
for _side in "LR":
    for _name, _above in (("Shoulder", "UpperChest"), ("UpperArm", "Shoulder"), ("LowerArm", "UpperArm"), ("Hand", "LowerArm"),
                          ("UpperLeg", "Hips"), ("LowerLeg", "UpperLeg"), ("Foot", "LowerLeg"), ("ToeBase", "Foot")):
        PARENT["%s.%s" % (_name, _side)] = _above if _above in BODY else "%s.%s" % (_above, _side)
    for _finger in rig.FINGERS:
        for _joint in (1, 2, 3):
            PARENT["%s%d.%s" % (_finger, _joint, _side)] = ("Hand.%s" if _joint == 1 else _finger + str(_joint - 1) + ".%s") % _side
ORDER = sorted(BONES, key=lambda name: (lambda f, n: f(f, n))(lambda f, n: 0 if PARENT[n] is None else 1 + f(f, PARENT[n]), name))
REST = {name: np.array(place) for name, (_, place) in ((n, rig.skeleton()[rig.bone_name(n)]) for n in BONES)}


# --- Quaternions as arrays (..., 4), w first ---------------------------------


def mul(a, b):
    aw, ax, ay, az = np.moveaxis(a, -1, 0)
    bw, bx, by, bz = np.moveaxis(b, -1, 0)
    return np.stack((aw * bw - ax * bx - ay * by - az * bz, aw * bx + ax * bw + ay * bz - az * by,
                     aw * by - ax * bz + ay * bw + az * bx, aw * bz + ax * by - ay * bx + az * bw), -1)


def inv(q):
    return q * np.array((1, -1, -1, -1.0))


def rotate(q, v):
    v = np.broadcast_to(v, q.shape[:-1] + (3,))
    t = 2 * np.cross(q[..., 1:], v)
    return v + q[..., :1] * t + np.cross(q[..., 1:], t)


def unit(v):
    return v / np.maximum(np.linalg.norm(v, axis=-1, keepdims=True), 1e-9)


def steady(q):
    """Keeps neighbouring frames in the same hemisphere."""
    q = np.array(q, float)
    signs = np.where((q[1:] * q[:-1]).sum(-1) < 0, -1.0, 1.0)
    q[1:] *= np.cumprod(signs)[:, None]
    return q


def slerp(a, b, t):
    t = np.asarray(t, float)[..., None] if np.ndim(t) else float(t)
    dot = (a * b).sum(-1, keepdims=True)
    b = np.where(dot < 0, -b, b)
    angle = np.arccos(np.clip(np.abs(dot), 0, 1))
    sine = np.sin(angle)
    near = sine < 1e-5
    sine = np.where(near, 1, sine)
    first = np.where(near, 1 - t, np.sin((1 - t) * angle) / sine)
    second = np.where(near, t, np.sin(t * angle) / sine)
    return unit(first * a + second * b)


def turn(axis, degrees):
    half = np.radians(np.asarray(degrees, float)) / 2
    return np.concatenate((np.cos(half)[..., None], np.sin(half)[..., None] * np.asarray(axis, float)), -1)


def from_matrix(m):
    out = np.empty(m.shape[:-2] + (4,))
    out[..., 0] = np.sqrt(np.maximum(0, 1 + m[..., 0, 0] + m[..., 1, 1] + m[..., 2, 2])) / 2
    trace = np.stack((m[..., 0, 0], m[..., 1, 1], m[..., 2, 2]), -1)
    flat = m.reshape(-1, 3, 3)
    result = out.reshape(-1, 4)
    for n, (a, t) in enumerate(zip(flat, trace.reshape(-1, 3))):
        if result[n, 0] > 0.1:
            w = result[n, 0]
            result[n, 1:] = (a[2, 1] - a[1, 2]) / (4 * w), (a[0, 2] - a[2, 0]) / (4 * w), (a[1, 0] - a[0, 1]) / (4 * w)
        else:
            i = int(np.argmax(t))
            j, k = (i + 1) % 3, (i + 2) % 3
            s = np.sqrt(max(1e-12, 1 + a[i, i] - a[j, j] - a[k, k])) * 2
            result[n, 0] = (a[k, j] - a[j, k]) / s
            result[n, 1 + i], result[n, 1 + j], result[n, 1 + k] = s / 4, (a[j, i] + a[i, j]) / s, (a[k, i] + a[i, k]) / s
    return unit(result.reshape(out.shape))


def frames(first, second):
    """Rotation arrays whose X axis follows first and whose Y axis leans to second."""
    x = unit(first)
    y = unit(second - x * (second * x).sum(-1, keepdims=True))
    return from_matrix(np.stack((x, y, np.cross(x, y)), -1))


def resample(values, times, cubic=True):
    """Smooth curve through the animator's keys, as his own f-curves would run."""
    count = len(values)
    index = np.clip(np.floor(times).astype(int), 0, count - 2)
    u = (times - index)[:, None]
    get = lambda i: values[np.clip(i, 0, count - 1)]
    a, b = get(index), get(index + 1)
    if not cubic:
        return a + (b - a) * u
    before = np.where((index > 0)[:, None], get(index - 1), a)
    after = np.where((index + 2 < count)[:, None], get(index + 2), b)
    first, second = (b - before) / 2, (after - a) / 2
    # Keep held poses held: no slope where the motion reverses or stops.
    flat = lambda s, p, q: np.where(np.sign(p) * np.sign(q) <= 0, 0, np.sign(s) * np.minimum(np.abs(s), 3 * np.minimum(np.abs(p), np.abs(q))))
    first, second = flat(first, a - before, b - a), flat(second, b - a, after - b)
    return ((1 + 2 * u) * (1 - u) ** 2 * a + u * (1 - u) ** 2 * first + u * u * (3 - 2 * u) * b + u * u * (u - 1) * second)


class Motion:
    def __init__(self, rot, hips, feet):
        self.rot, self.hips, self.feet = rot, hips, feet

    def __len__(self):
        return len(self.hips)

    def copy(self):
        return Motion({k: v.copy() for k, v in self.rot.items()}, self.hips.copy(), {k: v.copy() for k, v in self.feet.items()})

    def at(self, times):
        """New motion read at fractional frame numbers: trims, holds, and retimes."""
        times = np.clip(np.asarray(times, float), 0, len(self) - 1)
        return Motion({k: unit(resample(steady(v), times)) for k, v in self.rot.items()},
                      resample(self.hips, times), {k: resample(v, times) for k, v in self.feet.items()})

    def places(self):
        """Joint positions on our skeleton."""
        found = {}
        for name in ORDER:
            above = PARENT[name]
            found[name] = self.hips if above is None else found[above] + rotate(self.rot[above], REST[name] - REST[above])
        return found


def read(path, names, rate):
    """All clips of one library, retargeted. Cached beside the source."""
    store = path + ".motion.npz"
    if os.path.exists(store) and os.path.getmtime(store) > max(os.path.getmtime(path), os.path.getmtime(__file__)):
        data, found = np.load(store), {}
        for key in data.files:
            clip, part = key.split("|")
            found.setdefault(clip, {})[part] = data[key].astype(float)
        return {clip: Motion({b: parts[b] for b in BONES}, parts["hips"], {s: parts["foot" + s] for s in "LR"}) for clip, parts in found.items()}

    old_objects, old_actions = set(bpy.data.objects), set(bpy.data.actions)
    scene = bpy.context.scene
    old_rate, scene.render.fps = scene.render.fps, rate
    bpy.ops.import_scene.gltf(filepath=path)
    fresh = set(bpy.data.objects) - old_objects
    body = next(o for o in fresh if o.type == "ARMATURE")
    for item in fresh:
        if item.type == "MESH":
            item.hide_viewport = True
    actions = {a.name.removesuffix("_" + body.name): a for a in set(bpy.data.actions) - old_actions}
    root = next((b for b in ("root", "Root") if b in body.pose.bones), None)

    def sample(action):
        body.animation_data_create()
        body.animation_data.action = action
        body.animation_data.action_slot = action.slots[0]
        low, high = (int(round(v)) for v in action.frame_range)
        turns, points = [], []
        for number in range(low, high + 1):
            scene.frame_set(number)
            matrices = [np.array(body.matrix_world @ body.pose.bones[names[b]].matrix) for b in BONES]
            turns.append([TO_RIG @ (m[:3, :3] / np.linalg.norm(m[:3, :3], axis=0)) @ TO_RIG.T for m in matrices])
            points.append([TO_RIG @ m[:3, 3] for m in matrices])
        return np.array(turns), np.array(points)

    pose_name = next(n for n in actions if "TPose" in n)
    turns, points = sample(actions[pose_name])
    base, still = turns[0], points[0]
    spot = {b: i for i, b in enumerate(BONES)}
    scale = REST["UpperLeg.L"][1] / still[spot["UpperLeg.L"]][1]
    print("Library", os.path.basename(path), "scale %.3f" % scale, "root", root)
    result = {}
    for clip, action in actions.items():
        turns, points = sample(action)
        times = np.arange(int(round((len(turns) - 1) * 60 / rate)) + 1) * rate / 60
        rot = {}
        for bone, i in spot.items():
            offset = np.einsum("nij,kj->nik", turns[:, i], base[i])
            rot[bone] = unit(resample(steady(from_matrix(offset)), times))
        hips = (points[:, spot["Hips"]] - still[spot["Hips"]]) * scale + REST["Hips"]
        feet = {}
        for side in "LR":
            i = spot["Foot." + side]
            feet[side] = resample((points[:, i] - still[i]) * scale + REST["Foot." + side], times)
        result[clip] = Motion(rot, resample(hips, times), feet)
    np.savez_compressed(store, **{"%s|%s" % (clip, part): value.astype(np.float32) for clip, m in result.items()
                                  for part, value in {**m.rot, "hips": m.hips, "footL": m.feet["L"], "footR": m.feet["R"]}.items()})
    for item in fresh:
        bpy.data.objects.remove(item)
    for action in actions.values():
        bpy.data.actions.remove(action)
    scene.render.fps = old_rate
    return result


def load():
    for path in (FIRST, SECOND):
        if not os.path.exists(path):
            raise SystemExit("Missing %s; see the hand-made animations section of docs/player_controller.md" % os.path.basename(path))
    clips = read(FIRST, FIRST_NAMES, 24)
    for name, clip in read(SECOND, SECOND_NAMES, 30).items():
        clips.setdefault(name, clip)
    return {name.removesuffix("_Loop"): clip for name, clip in clips.items()}
