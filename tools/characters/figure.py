"""Skeleton, proportions, and skin weights.

Weights and most measures are written for the first character's body ("plain" space). A figure
stretches that space: heights through a curve, arms along x, hands and the head by a factor.
"""

import json
import os

import numpy as np

from core import smooth

HERE = os.path.dirname(os.path.abspath(__file__))
with open(os.path.join(HERE, "skeleton.json"), encoding="utf-8") as file:
    PLAIN = json.load(file)
CHIN = 1.352
SHOULDER = 1.274
ARM_Z = -0.025


class Figure:
    def __init__(self, leg=1.0, torso=1.0, neck=1.0, shoulder=0.0, arm=1.0, hand=1.0, head=1.0, stance=0.0):
        """leg, torso, neck, arm: length factors; shoulder: extra half width; hand, head: sizes."""
        self.leg, self.torso, self.arm, self.hand, self.head = leg, torso, arm, hand, head
        self.shoulder = shoulder
        hips, top, chin = 0.908, 1.300, CHIN
        self.heights = np.array([0.0, hips, top, chin, chin + 1.0])
        a = hips * leg
        b = a + (top - hips) * torso
        c = b + (chin - top) * neck
        self.real = np.array([0.0, a, b, c, c + 1.0])
        self.places = self._places()

    def y(self, height):
        return np.interp(height, self.heights, self.real)

    def x(self, across):
        """Along the left arm: plain x to real x."""
        s = np.sign(across)
        a = np.abs(across)
        wrist = 0.109 + self.shoulder + (0.543 - 0.109) * self.arm
        real = np.where(
            a < 0.109, a * (1 + self.shoulder / 0.109),
            np.where(a < 0.543, 0.109 + self.shoulder + (a - 0.109) * self.arm, wrist + (a - 0.543) * self.hand),
        )
        return s * real

    @property
    def shoulder_y(self):
        return float(self.y(SHOULDER))

    def hand_point(self, p):
        """Plain points of a hand to real ones; x may be negative."""
        p = np.asarray(p, float)
        out = p.copy()
        out[..., 0] = self.x(p[..., 0])
        out[..., 1] = self.shoulder_y + (p[..., 1] - SHOULDER) * self.hand
        out[..., 2] = ARM_Z + (p[..., 2] - ARM_Z) * self.hand
        return out

    def head_point(self, p):
        """Head space (chin at zero) to the character."""
        p = np.asarray(p, float) * self.head
        return p + np.array([0.0, float(self.y(CHIN)), 0.0])

    def _places(self):
        out = {}
        for name, (parent, at, turn) in PLAIN.items():
            p = np.array(at, float)
            is_leg = any(k in name for k in ("Leg", "Foot", "Toe"))
            if is_leg:
                q = p * self.leg
            elif any(k in name for k in ("Hand", "Index", "Middle", "Ring", "Little", "Thumb")) or name == "Weapon":
                q = self.hand_point(p)
            elif any(k in name for k in ("Arm", "Elbow", "Shoulder")):
                q = np.array([float(self.x(p[0])), float(self.y(p[1])), p[2]])
                if name.startswith("J_Bip") and name.endswith("Shoulder"):
                    q[0] = p[0]
            elif "Eye" in name:
                q = self.head_point(p - np.array([0, CHIN, 0]))
            elif name.endswith("_Head"):
                q = np.array([p[0], float(self.y(CHIN)) + (p[1] - CHIN) * self.head, p[2]])
            else:
                q = np.array([p[0], float(self.y(p[1])), p[2] * (self.leg if "Hips" in name else 1.0)])
            out[name] = q
        return out

    def bones(self, extra=()):
        """extra: (name, parent, place) of hair and cloth bones."""
        rows = [[name, PLAIN[name][0], self.places[name].tolist(), PLAIN[name][2]] for name in PLAIN]
        return rows + [[name, parent, list(map(float, at)), [0, 0, 0, 1]] for name, parent, at in extra]


def _chain(x, names, joints, widths):
    """Weights along a chain: joints[i] lies between names[i] and names[i + 1]."""
    x = np.asarray(x, float)
    steps = [np.ones_like(x)] + [smooth(j - w, j + w, x) for j, w in zip(joints, widths)] + [np.zeros_like(x)]
    return {name: steps[i] - steps[i + 1] for i, name in enumerate(names)}


def torso(x, y, z=None):
    """x across, y height, in plain space; from the pelvis to the neck, with the shoulders."""
    x, y = np.broadcast_arrays(np.asarray(x, float), np.asarray(y, float))
    w = _chain(y, ["J_Bip_C_Hips", "J_Bip_C_Spine", "J_Bip_C_Chest", "J_Bip_C_UpperChest", "J_Bip_C_Neck", "J_Bip_C_Head"],
               [0.975, 1.075, 1.180, 1.330, 1.392], [0.050, 0.055, 0.055, 0.030, 0.020])
    out = smooth(0.050, 0.115, np.abs(x)) * smooth(1.150, 1.265, y)
    arm = smooth(0.098, 0.160, np.abs(x)) * smooth(1.12, 1.24, y) * 0.75
    left = x > 0
    result = {k: v * (1 - out) for k, v in w.items()}
    for side, mask in (("L", left), ("R", ~left)):
        result["J_Bip_%s_Shoulder" % side] = out * (1 - arm) * mask
        result["J_Aim_%s_Shoulder" % side] = out * arm * mask
    return result


def arm(x):
    """Weights along an arm from its plain x."""
    x = np.asarray(x, float)
    side = "L" if x.mean() > 0 else "R"
    names = ["J_Bip_%s_Shoulder", "J_Aim_%s_Shoulder", "J_Roll_%s_UpperArm", "J_Bip_%s_UpperArm", "J_Bip_%s_LowerArm",
             "J_Roll_%s_LowerArm", "J_Roll_%s_Hand", "J_Bip_%s_Hand"]
    return _chain(np.abs(x), [n % side for n in names], [0.104, 0.178, 0.262, 0.330, 0.405, 0.480, 0.532],
                  [0.034, 0.045, 0.045, 0.030, 0.045, 0.040, 0.018])


def leg(y, side, hips=0.0):
    """Weights down a leg from its plain y; hips: share that stays with the pelvis."""
    y = np.asarray(y, float)
    names = ["J_Aim_%s_UpperLeg", "J_Roll_%s_UpperLeg", "J_Bip_%s_UpperLeg", "J_Bip_%s_LowerLeg", "J_Bip_%s_Foot"]
    w = _chain(-y, [n % side for n in names], [-0.76, -0.63, -0.512, -0.105], [0.06, 0.06, 0.042, 0.030])
    hips = np.asarray(hips, float)
    w = {k: v * (1 - hips) for k, v in w.items()}
    w["J_Bip_C_Hips"] = np.broadcast_to(hips, y.shape).copy()
    return w


def pelvis(x, y):
    """From the belt over the crotch into both thighs."""
    x, y = np.broadcast_arrays(np.asarray(x, float), np.asarray(y, float))
    down = smooth(0.945, 0.790, y)
    apart = smooth(-0.030, 0.030, x)
    keep = 1 - down
    up = torso(x * 0, y)
    result = {k: v * keep for k, v in up.items()}
    for side, share in (("L", apart), ("R", 1 - apart)):
        for name, v in leg(y, side).items():
            result[name] = result.get(name, 0) + v * down * share
    return result
