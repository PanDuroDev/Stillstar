"""Pose solver for the player character's hand-made animations.

Space: Y up, the character faces +Z, and its left is +X. Angles are in degrees.
A clip gives sparse keys for a few channels; this module fills in everything between
them, plants the feet, keeps both hands on the weapon, and returns bone rotations.
"""

import math

from mathutils import Matrix, Quaternion, Vector

X, Y, Z = Vector((1, 0, 0)), Vector((0, 1, 0)), Vector((0, 0, 1))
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
PALM = 0.078  # From the wrist to the middle of a closed fist.
PALM_DEPTH = 0.026

DEFAULTS = {
    # Hips: offset from standing, then turn, lean, and tilt.
    "hx": 0, "hy": -0.02, "hz": 0, "hyaw": 0, "hpitch": 0, "hroll": 0,
    # Upper chest and head, in absolute angles.
    "cyaw": 0, "cpitch": 0, "croll": 0, "nyaw": 0, "npitch": 0, "nroll": 0,
    # Swing: tilt of its plane, angle of the grip and of the blade, reach, and blade lift.
    "t": 90, "a": -50, "r": 0.4, "b": -20, "e": 0, "px": 0, "py": 0, "pz": 0,
    # Gun: grip from the chest, then where the barrel points.
    "gx": -0.1, "gy": -0.1, "gz": 0.3, "gyaw": 0, "gpitch": 0, "groll": 0,
    # Free hands from their shoulder: outwards, up, forwards. on2 puts the left on the weapon.
    "lx": 0.1, "ly": -0.4, "lz": 0.04, "rx": 0.1, "ry": -0.4, "rz": 0.04, "on2": 0,
    # Elbow swivel outwards, and how closed the fists are.
    "le": 0, "re": 0, "lf": 0.25, "rf": 0.25,
    # Extra heel lift, knee turn, and grip slide along the weapon.
    "lh": 0, "rh": 0, "lk": 0, "rk": 0, "slide": 0,
    # Free foot offsets for kicks; a leap that lifts the body, with feet tucked up under it;
    # a turn of the whole body; and travel forwards.
    "rfx": 0, "rfy": 0, "rfz": 0, "rfp": 0, "leap": 0, "tuck": 0, "spin": 0, "mz": 0,
}


def rest(name, side=None):
    if side is None:
        return Vector(CENTER[name])
    point = Vector(SIDE[name])
    return point if side == "L" else Vector((-point.x, point.y, point.z))


def turn(axis, degrees):
    return Quaternion(axis, math.radians(degrees))


def body(yaw, pitch, roll):
    return turn(Y, yaw) @ turn(X, pitch) @ turn(Z, roll)


def clamp(value, low, high):
    return max(low, min(high, value))


def smooth(value):
    value = clamp(value, 0.0, 1.0)
    return value * value * (3 - 2 * value)


def frame(first, second):
    """Rotation matrix whose axes follow two directions, exactly along the first."""
    first = first.normalized()
    second = (second - first * second.dot(first)).normalized()
    return Matrix((first, second, first.cross(second))).transposed()


def align(from_first, from_second, to_first, to_second):
    return (frame(to_first, to_second) @ frame(from_first, from_second).transposed()).to_quaternion()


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


class Clip:
    """keys: (frame, {channel: value}). left/right: foot steps (start, end, x, z, yaw[, lift]);
    the first entry is the starting place. feet: a function of time that replaces the steps."""

    def __init__(self, name, frames, keys=(), left=None, right=None, weapon=None, loop=False, feet=None,
                 channels=None, note="", hip_feet=False, base=None):
        self.name, self.frames, self.loop, self.weapon = name, frames, loop, weapon
        self.left = left or [(0, 0, 0.09, 0.0, 6)]
        self.right = right or [(0, 0, -0.09, 0.0, -6)]
        self.feet, self.channels, self.note, self.hip_feet = feet, channels, note, hip_feet
        tracks = {}
        for time, values in keys:
            for channel, value in values.items():
                if channel not in DEFAULTS:
                    raise KeyError(channel)
                tracks.setdefault(channel, []).append((time, value))
        self.base = dict(DEFAULTS, **(base or {}))
        self.curves = {name: Curve(keys, frames, loop) for name, keys in tracks.items()}

    def sample(self, time):
        pose = dict(self.base)
        pose.update({name: curve.at(time) for name, curve in self.curves.items()})
        if self.channels:
            for name, value in self.channels(time / self.frames).items():
                pose[name] += value
        return pose

    def foot(self, side, time):
        """Ankle x, height, z, yaw, and heel lift."""
        if self.feet:
            return self.feet(side, time / self.frames)
        steps = self.left if side == "L" else self.right
        _, _, x, z, yaw = steps[0][:5]
        height = 0.0
        heel = 0.0
        for step in steps[1:]:
            start, end, to_x, to_z, to_yaw = step[:5]
            if time >= end:
                x, z, yaw = to_x, to_z, to_yaw
            elif time > start:
                u = (time - start) / (end - start)
                far = math.hypot(to_x - x, to_z - z)
                lift = step[5] if len(step) > 5 else min(0.03 + far * 0.2, 0.14)
                height = math.sin(math.pi * u) * lift
                heel = 38 * math.sin(math.pi * min(u * 1.5, 1.0)) * min(far * 2.5, 1.0)
                blend = smooth(u)
                x, z, yaw = x + (to_x - x) * blend, z + (to_z - z) * blend, yaw + (to_yaw - yaw) * blend
                break
        return x, height, z, yaw, heel


def swing_direction(tilt, angle, lift=0.0):
    a, e = math.radians(angle), math.radians(lift)
    flat = Vector((math.sin(a) * math.cos(e), math.sin(e), math.cos(a) * math.cos(e)))
    return turn(Z, tilt) @ flat


def two_bones(start, target, first, second, pole):
    """Middle joint and end of a limb that reaches for a target and bends towards the pole."""
    to = target - start
    length = clamp(to.length, abs(first - second) + 0.02, (first + second) * 0.999)
    along = to.normalized()
    side = (pole - along * pole.dot(along)).normalized()
    cosine = (first * first + length * length - second * second) / (2 * first * length)
    middle = start + along * first * cosine + side * first * math.sqrt(max(0.0, 1 - cosine * cosine))
    return middle, start + along * length, side


# Second grip in weapon space (blade or barrel along +Y, edge or gun top along +Z).
SECOND_GRIP = {
    "greatsword": Vector((0, -0.17, 0)), "spear": Vector((0, 0.46, 0)),
    "rifle": Vector((0, 0.29, 0.045)), "pistol": Vector((-0.026, 0.02, -0.024)),
}
GUNS = ("pistol", "rifle")
SHAFT = {"spear": (0.1, 0.75)}  # Where the left hand may slide.
ARM_REACH = 0.42
WEAPON_BONE = "Weapon"


class Solver:
    def __init__(self):
        self.misses = {}

    def solve(self, clip, time):
        """Global rotations by bone name, the hip position, and the weapon's transform."""
        p = clip.sample(time)
        rotations, places = {}, {}
        hips = body(p["hyaw"], p["hpitch"], p["hroll"])
        chest = body(p["cyaw"], p["cpitch"], p["croll"])
        head = body(p["nyaw"], p["npitch"], p["nroll"])
        rotations["Hips"] = hips
        rotations["Spine"] = hips.slerp(chest, 0.3)
        rotations["Chest"] = hips.slerp(chest, 0.65)
        rotations["UpperChest"] = chest
        rotations["Neck"] = chest.slerp(head, 0.45)
        rotations["Head"] = head
        places["Hips"] = rest("Hips") + Vector((p["hx"], p["hy"] + p["leap"], p["hz"]))
        order = list(CENTER)
        for above, name in zip(order, order[1:]):
            places[name] = places[above] + rotations[above] @ (rest(name) - rest(above))

        for side in "LR":
            self._leg(clip, time, p, side, hips, places, rotations)

        weapon = self._weapon_goal(clip, p, places, chest)
        if clip.weapon in SHAFT:
            weapon = self._slide_grip(clip, p, places, chest, weapon)
        weapon = self._arm(clip, p, "R", chest, places, rotations, weapon)
        self._arm(clip, p, "L", chest, places, rotations, weapon)
        for side in "LR":
            self._fingers(clip, p, side, rotations)
        whole = turn(Y, p["spin"])
        rotations = {name: whole @ rotation for name, rotation in rotations.items()}
        if weapon is not None:
            weapon = tuple(whole @ part for part in weapon)
            weapon[0].z += p["mz"]
        return rotations, whole @ places["Hips"] + Vector((0, 0, p["mz"])), weapon

    def _leg(self, clip, time, p, side, hips, places, rotations):
        mirror = 1 if side == "L" else -1
        joint = places["Hips"] + hips @ (rest("UpperLeg", side) - rest("Hips"))
        thigh = (rest("UpperLeg", side) - rest("LowerLeg", side)).length
        shin = (rest("LowerLeg", side) - rest("Foot", side)).length
        x, height, z, yaw, heel = clip.foot(side, time)
        if side == "R":
            x, height, z, heel = x + p["rfx"], height + p["rfy"], z + p["rfz"], heel + p["rfp"]
        height += p["leap"] + p["tuck"]
        heel += min(p["leap"] * 160 + p["tuck"] * 60, 45)
        heel += p["lh" if side == "L" else "rh"]
        to_ball = rest("ToeBase", side) - rest("Foot", side)
        facing = turn(Y, yaw)
        ankle_rest = rest("Foot", side)
        if clip.hip_feet:
            # Swimming and jumping: x, height, and z hang from the hip joint.
            goal = joint + hips @ Vector((x, height, z))
            foot = hips @ turn(Y, yaw) @ turn(X, heel)
        else:
            flat = Vector((x, ankle_rest.y + height, z))
            ball = flat + facing @ to_ball
            # The heel rises when the leg cannot reach a planted foot.
            for extra in range(0, 60, 2):
                pitch = heel + extra
                foot = facing @ turn(X, pitch)
                goal = ball - foot @ to_ball
                if pitch < 0:  # On the heel, toes up.
                    goal.y = ankle_rest.y + height + math.sin(math.radians(-pitch)) * 0.03
                if (goal - joint).length <= (thigh + shin) * 0.995:
                    break
            heel = pitch
        knee_turn = p["lk" if side == "L" else "rk"] * mirror
        if clip.hip_feet:
            pole = hips @ turn(Y, knee_turn) @ Z
        else:
            pole = turn(Y, yaw * 0.7 + p["hyaw"] * 0.3 + knee_turn) @ (Z + Y * 0.15)
        knee, ankle, bend = two_bones(joint, goal, thigh, shin, pole)
        self._limb(rotations, "UpperLeg", "LowerLeg", "Foot", side, joint, knee, ankle, bend, -Z)
        rotations["Foot." + side] = foot
        planted = 1 - smooth(height / 0.08) if not clip.hip_feet else 0.0
        toe = turn(Y, yaw) if not clip.hip_feet else foot
        rotations["ToeBase." + side] = (foot @ turn(X, -8)).slerp(toe, planted if heel > 0 else 0)

    def _limb(self, rotations, upper, lower, end, side, start, middle, stop, pole, bend_rest):
        """Both bones share the bend plane, so the elbow or knee works as a hinge."""
        for name, a, b, low, high in (
            (upper, start, middle, upper, lower), (lower, middle, stop, lower, end),
        ):
            direction = rest(high, side) - rest(low, side)
            axis_rest = direction.cross(bend_rest)
            axis = (stop - start).cross(-pole)
            rotations["%s.%s" % (name, side)] = align(direction, axis_rest, b - a, axis)

    def _weapon_goal(self, clip, p, places, chest):
        if clip.weapon is None:
            return None
        center = places["UpperChest"] + chest @ Vector((0, 0.07, 0))
        shift = Vector((p["px"], p["py"], p["pz"]))
        if clip.weapon in GUNS:
            barrel = turn(Y, p["gyaw"]) @ turn(X, -p["gpitch"])
            up = barrel @ turn(Z, p["groll"]) @ Y
            return center + Vector((p["gx"], p["gy"], p["gz"])), barrel @ Z, up
        grip = center + shift + swing_direction(p["t"], p["a"]) * p["r"]
        blade = swing_direction(p["t"], p["b"], p["e"])
        edge = swing_direction(p["t"], p["b"] + 90)
        return grip, blade, edge

    def _slide_grip(self, clip, p, places, chest, weapon):
        """The left hand slides along the shaft to stay in reach; the weapon yields the rest."""
        grip, along, other = weapon
        joint = places["UpperChest"] + chest @ (rest("UpperArm", "L") - rest("UpperChest") + Vector((-0.02, 0, 0.03)))
        base = SECOND_GRIP[clip.weapon].y
        low, high = SHAFT[clip.weapon]
        wanted = clamp(base + p["slide"], low, high)
        nearest = (joint - grip).dot(along)
        gap = (joint - grip - along * nearest).length
        half = math.sqrt(max(0.0, ARM_REACH ** 2 - gap * gap))
        place = clamp(clamp(wanted, nearest - half, nearest + half), low, high)
        hold = smooth(p["on2"])
        p["slide"] = place - base
        away = joint - (grip + along * place)
        if away.length > ARM_REACH:
            grip = grip + away.normalized() * (away.length - ARM_REACH) * hold
        return grip, along, other

    def _hand(self, side, forearm, along, other, is_gun):
        """Rotation of a hand that holds a handle without breaking the wrist."""
        fingers = X if side == "L" else -X
        if is_gun:
            return align(fingers, Z, along, other)
        handle = along
        angle = math.degrees(forearm.angle(handle, 0.0))
        axis = forearm.cross(handle)
        if axis.length > 0.01:
            # A long handle lies slantwise across the palm as the arm extends.
            handle = turn(axis.normalized(), clamp(95 - angle, -35, 42)) @ handle
        reach = forearm - handle * forearm.dot(handle)
        edge = other - handle * other.dot(handle)
        if edge.dot(reach) < 0:
            edge = -edge
        knuckles = reach.normalized() * 0.75 + edge.normalized() * 0.25 if reach.length > 0.05 else edge
        return align(Z, fingers, handle, knuckles)

    def _arm(self, clip, p, side, chest, places, rotations, weapon):
        mirror = 1 if side == "L" else -1
        low = side.lower()
        grips = weapon is not None and (side == "R" or p["on2"] > 0.001)
        shoulder_rest = rest("Shoulder", side)
        clavicle = places["UpperChest"] + chest @ (shoulder_rest - rest("UpperChest"))
        upper = (rest("LowerArm", side) - rest("UpperArm", side)).length
        lower = (rest("Hand", side) - rest("LowerArm", side)).length
        free = chest @ Vector((p[low + "x"] * mirror, p[low + "y"], p[low + "z"]))
        base_joint = clavicle + chest @ (rest("UpperArm", side) - shoulder_rest)
        fingers_rest = X * mirror
        palm = fingers_rest * PALM - Y * PALM_DEPTH
        hold = p["on2"] if side == "L" else 1.0

        grip = along = other = None
        if grips:
            grip, along, other = weapon
            if side == "L":
                second = SECOND_GRIP[clip.weapon]
                across = along.cross(other).normalized()
                grip = grip + across * second.x + along * (second.y + p["slide"]) + other * second.z
        elbow_out = p[low + "e"]
        pole = chest @ (turn(Z, elbow_out * mirror) @ Vector((0.35 * mirror, -0.75, -0.55)))
        goal = base_joint + free
        hand = None
        # The wrist depends on the hand's rotation and the reverse, so settle them together.
        for _ in range(6 if grips else 2):
            raise_by = (goal - base_joint)
            local = chest.inverted() @ raise_by
            elevation = math.degrees(math.atan2(local.y, math.hypot(local.x, local.z)))
            lift = clamp((elevation + 35) * 0.2, 0, 20)
            forward = clamp(local.z / 0.42, -0.6, 1) * 13
            cross_body = clamp(-local.x * mirror / 0.3, 0, 1) * 10
            shoulder = chest @ turn(Y, -(forward + cross_body) * mirror) @ turn(Z, lift * mirror)
            joint = clavicle + shoulder @ (rest("UpperArm", side) - shoulder_rest)
            wrist_free = joint + free
            if grips:
                forearm = rotations.get("_forearm" + side) or (grip - joint).normalized()
                if clip.weapon == "rifle" and side == "L":
                    hand = self._hand(side, forearm, along, along.cross(other) * -1, False)
                elif clip.weapon in GUNS:
                    hand = self._hand(side, forearm, along if side == "R" else (along + forearm * 0.5).normalized(), other, True)
                else:
                    hand = self._hand(side, forearm, along, other, False)
                goal = grip - hand @ palm
                excess = (goal - joint).length - (upper + lower) * 0.985
                if excess > 0 and side == "R":
                    # Out of reach: the weapon gives way, never the arm.
                    move = (joint - goal).normalized() * excess
                    grip = grip + move
                    goal = goal + move
                goal = wrist_free.lerp(goal, smooth(hold))
            else:
                goal = wrist_free
            elbow, wrist, bend = two_bones(joint, goal, upper, lower, pole)
            rotations["_forearm" + side] = (wrist - elbow).normalized()
        forearm = rotations.pop("_forearm" + side)
        if hand is None or hold < 0.999:
            vertical = abs(forearm.y)
            thumb = (chest @ Z) * vertical + Y * (1 - vertical) + (chest @ Z) * 0.2
            loose = align(fingers_rest, Z, forearm + (chest @ Z) * 0.05, thumb)
            hand = loose if hand is None else loose.slerp(hand, smooth(hold))
        rotations["Shoulder." + side] = shoulder
        self._limb(rotations, "UpperArm", "LowerArm", "Hand", side, joint, elbow, wrist, bend, Z)
        rotations["Hand." + side] = hand
        if grips and side == "L" and hold > 0.99:
            miss = (wrist + hand @ palm - grip).length
            self.misses[clip.name] = max(self.misses.get(clip.name, 0.0), miss)
        if side == "R" and grips:
            return wrist + hand @ palm, along, other
        return weapon

    def _fingers(self, clip, p, side, rotations):
        mirror = 1 if side == "L" else -1
        hand = rotations["Hand." + side]
        closed = p[side.lower() + "f"]
        if clip.weapon and (side == "R" or p["on2"] > 0.5):
            closed = 0.86
        for finger, joints in FINGERS.items():
            curl = closed
            if finger == "Index" and side == "R" and clip.weapon in GUNS:
                curl = 0.45
            if finger == "Thumb":
                bends = (22, 26, 34)
            else:
                spread = {"Index": 0.92, "Middle": 1.0, "Ring": 1.05, "Little": 1.1}[finger]
                bends = (72 * spread, 88 * spread, 52 * spread)
            total = 0.0
            for number, bend in enumerate(bends, 1):
                total += bend * curl
                if finger == "Thumb":
                    local = turn(Y, 24 * curl * mirror) @ turn(X, total)
                else:
                    local = turn(Z, -total * mirror)
                rotations["%s%d.%s" % (finger, number, side)] = hand @ local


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
