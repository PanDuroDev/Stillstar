"""The player character's measurements, and the curve used for retiming.

Space: Y up, the character faces +Z, and its left is +X.
"""

import math

from mathutils import Vector

FRAME_RATE = 60

# Joint positions in the T-pose, in metres. Side joints are given for the left.
CENTER = {
    "Hips": (0, 0.908, 0.004), "Spine": (0, 0.96, 0.016), "Chest": (0, 1.073, 0.019),
    "UpperChest": (0, 1.181, 0.004), "Neck": (0, 1.313, -0.034), "Head": (0, 1.386, -0.025),
}
SIDE = {
    "Shoulder": (0.022, 1.286, -0.025), "UpperArm": (0.109, 1.274, -0.025),
    "LowerArm": (0.328, 1.274, -0.025), "Hand": (0.543, 1.274, -0.026),
    "UpperLeg": (0.077, 0.868, 0.0), "LowerLeg": (0.077, 0.515, -0.007),
    "Foot": (0.077, 0.101, -0.032), "ToeBase": (0.077, 0.038, 0.078),
}
FINGERS = {
    "Index": ((0.609, 1.281, -0.006), (0.642, 1.281, -0.007), (0.662, 1.281, -0.008)),
    "Middle": ((0.609, 1.282, -0.024), (0.647, 1.282, -0.024), (0.669, 1.282, -0.024)),
    "Ring": ((0.609, 1.282, -0.039), (0.643, 1.282, -0.040), (0.663, 1.282, -0.040)),
    "Little": ((0.604, 1.282, -0.055), (0.636, 1.282, -0.055), (0.654, 1.282, -0.055)),
    "Thumb": ((0.547, 1.264, -0.010), (0.582, 1.261, 0.020), (0.605, 1.260, 0.037)),
}
# Where a handle's middle lies in the hand: just short of the knuckles, against the palm.
PALM = 0.056
PALM_DEPTH = 0.027
GUN_GRIP = {"pistol": (-0.020, 0.032), "rifle": (-0.022, 0.030)}  # Back and front of the grip.
SECOND_GRIP = {
    "greatsword": Vector((0, -0.17, 0)), "spear": Vector((0, 0.46, 0)),
    "rifle": Vector((0, 0.21, 0.041)), "pistol": Vector((-0.019, 0.014, -0.018)),
}
# Where a fist holds a seated magazine, and which way it slides in, in the weapon's space.
MAGAZINE = {"pistol": (Vector((0, -0.026, -0.098)), Vector((0, 0.22, 1))), "rifle": (Vector((0, 0.128, -0.066)), Vector((0, -0.18, 1)))}
GUNS = ("pistol", "rifle")
WEAPON_BONE = "Weapon"


def rest(name, side=None):
    if side is None:
        return Vector(CENTER[name])
    point = Vector(SIDE[name])
    return point if side == "L" else Vector((-point.x, point.y, point.z))


class Curve:
    """Cubic through sparse keys that never overshoots, like Blender's Auto Clamped handles."""

    def __init__(self, keys, length, loop):
        self.keys, self.length, self.loop = keys, length, loop
        padded = keys
        if loop and len(keys) > 1:
            keys = [k for k in keys if k[0] < length]
            padded = [(t - length, v) for t, v in keys[-2:]] + keys + [(t + length, v) for t, v in keys[:2]]
        self.padded, self.slopes = padded, []
        for index, (time, value) in enumerate(padded):
            slope = 0.0
            if 0 < index < len(padded) - 1:
                before, after = padded[index - 1], padded[index + 1]
                left = (value - before[1]) / (time - before[0])
                right = (after[1] - value) / (after[0] - time)
                if left * right > 0:
                    slope = (after[1] - before[1]) / (after[0] - before[0])
                    slope = math.copysign(min(abs(slope), 3 * abs(left), 3 * abs(right)), slope)
            self.slopes.append(slope)

    def at(self, time):
        keys = self.padded
        if time <= keys[0][0]:
            return keys[0][1]
        for index in range(len(keys) - 1):
            (t0, v0), (t1, v1) = keys[index], keys[index + 1]
            if time <= t1:
                span = t1 - t0
                u = (time - t0) / span
                return (
                    (1 + 2 * u) * (1 - u) ** 2 * v0 + u * (1 - u) ** 2 * span * self.slopes[index]
                    + u * u * (3 - 2 * u) * v1 + u * u * (u - 1) * span * self.slopes[index + 1]
                )
        return keys[-1][1]


def bone_name(name):
    if "." in name:
        name, side = name.split(".")
        return "J_Bip_%s_%s" % (side, name)
    return "J_Bip_C_" + name


def skeleton():
    """Bone name -> (parent name, T-pose position), parents first."""
    bones, above = {}, None
    for name in CENTER:
        bones[bone_name(name)] = (above, rest(name))
        above = bone_name(name)
    for side in "LR":
        chain = [
            ("Shoulder", "UpperChest"), ("UpperArm", "Shoulder"), ("LowerArm", "UpperArm"), ("Hand", "LowerArm"),
            ("UpperLeg", "Hips"), ("LowerLeg", "UpperLeg"), ("Foot", "LowerLeg"), ("ToeBase", "Foot"),
        ]
        for name, parent in chain:
            parent = bone_name(parent if parent in CENTER else "%s.%s" % (parent, side))
            bones[bone_name("%s.%s" % (name, side))] = (parent, rest(name, side))
        for finger, joints in FINGERS.items():
            parent = bone_name("Hand." + side)
            for number, joint in enumerate(joints, 1):
                name = bone_name("%s%d.%s" % (finger, number, side))
                bones[name] = (parent, Vector((joint[0] * (1 if side == "L" else -1), joint[1], joint[2])))
                parent = name
    # The weapon hangs from the right palm: blade or barrel along +Y, edge or gun top along +Z.
    bones[WEAPON_BONE] = (bone_name("Hand.R"), rest("Hand", "R") + Vector((-PALM, -PALM_DEPTH, 0)))
    return bones
