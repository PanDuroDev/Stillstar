"""Models and paints the project's own animals in Blender: pets, birds, and fish.

Run: blender --background --factory-startup --python tools/build_animals.py [-- name ...]
Then import the project and run tools/build_animal_assets.gd, which adds the materials.

Birds and fish have no skeleton: the shaders bend them, led by the second UV channel. In birds
X is the place along a wing (0 at the shoulder, 1 at the tip) or -1 on the legs, and Y is the
share of the head's movement. In fish X is the place along a side fin.
"""

import math
import sys
from pathlib import Path

import bpy
import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parent))
from animal_shapes import (  # noqa: E402
    Body, Paint, Part, bake, build_mesh, chain, chain_bones, color, ellipsoid, face_patch, join, melt, noise,
    outline_distance, curve_points, plate, positions, save_picture, set_second_uv, smooth, turn, unit, unwrap, vec,
)

ROOT = Path(__file__).resolve().parents[1]
MODELS = ROOT / "assets" / "models" / "animals"


def flip(distance):
    """The same shape on the other side."""
    return lambda p: distance(p * vec(-1, 1, 1))


def both(name, distance, bones, melt=0.02):
    """A part on the right side and its mirror image; bones end in R and L."""
    if isinstance(bones, str):
        left = bones[:-1] + "L" if bones.endswith("R") else bones
    else:
        left = lambda p: {key[:-1] + "L": value for key, value in bones(p * vec(-1, 1, 1)).items()}
    return [Part(name, distance, bones, melt), Part(name, flip(distance), left, melt)]


def squashed(distance, scale):
    scale = vec(*scale)
    return lambda p: distance(p / scale) * scale.min()


def side_of(points):
    """Points with both sides laid on the right one."""
    return np.abs(points[:, 0]), points[:, 1], points[:, 2]


# --- Pets ---------------------------------------------------------------------


class Pet:
    """Joints and parts shared by every four-legged animal."""

    triangles = 5200
    cell = 0.0055
    size = 1024

    ## The head is drawn in one place and then set lower and larger, which shortens the neck.
    head_shift, head_scale = (0, 0, 0), 1.0

    def drawn_place(self, points):
        """Where each point of the finished animal lies in the drawing."""
        head, chest, way = vec(*self.head), vec(*self.chest), vec(0, 0.8, 0.6)
        goal = head + vec(*self.head_shift)
        share = smooth(0.15, 0.95, ((points - chest) @ way) / ((goal - chest) @ way))[:, None]
        return points * (1 - share) + (head + (points - goal) / self.head_scale) * share

    def finished(self, place):
        """Where a point of the drawn head ends up."""
        return tuple(vec(*self.head) + vec(*self.head_shift) + (vec(*place) - vec(*self.head)) * self.head_scale)

    def bones(self):
        """Name -> start, end, parent."""
        found = {
            "Hips": (self.hips, self.waist, None), "Chest": (self.waist, self.chest, "Hips"),
            "Head": (tuple(vec(*self.neck) + vec(*self.head_shift) * 0.6), self.finished(self.head), "Chest"),
        }
        for index in range(len(self.tail) - 1):
            found[f"Tail{index + 1}"] = (self.tail[index], self.tail[index + 1], f"Tail{index}" if index else "Hips")
        for side, sign in (("R", 1), ("L", -1)):
            at = lambda p: (p[0] * sign, p[1], p[2])
            found["Ear" + side] = (at(self.finished(self.ear[0])), at(self.finished(self.ear[1])), "Head")
            for leg, points, parent in (("Front", self.front, "Chest"), ("Hind", self.hind, "Hips")):
                for index, part in enumerate(("Upper", "Lower", "Foot")):
                    start, end = at(points[index]), at(points[index + 1])
                    found[leg + part + side] = (start, end, leg + ("Upper", "Lower")[index - 1] + side if index else parent)
        return found

    def face_place(self, patch):
        return {**patch, "center": self.finished(patch["center"]), "width": patch["width"] * self.head_scale,
                "height": patch["height"] * self.head_scale}

    def limbs(self):
        found = both("front", chain(self.front, self.front_radii), chain_bones(self.front, ["FrontUpperR", "FrontLowerR", "FrontFootR"], 0.22), 0.03)
        found += both("hind", chain(self.hind, self.hind_radii), chain_bones(self.hind, ["HindUpperR", "HindLowerR", "HindFootR"], 0.22), 0.035)
        found += both("paw", ellipsoid(*self.front_paw), "FrontFootR", 0.012)
        found += both("paw", ellipsoid(*self.hind_paw), "HindFootR", 0.012)
        return found

    def torso(self):
        along = chain_bones([self.hips, self.waist, self.chest], ["Hips", "Chest"], 0.45)
        return Part("torso", squashed(chain([np.array(p) / vec(*self.torso_scale) for p in self.spine], self.spine_radii), self.torso_scale), along, 0.02)

    def tail_part(self, bend=None):
        names = [f"Tail{i + 1}" for i in range(len(self.tail) - 1)]
        path = [tuple(p) for p in curve_points(self.tail, 4)]
        radii = np.interp(np.linspace(0, len(self.tail_radii) - 1, len(path)), np.arange(len(self.tail_radii)), self.tail_radii)
        return Part("tail", chain(path, list(radii)), chain_bones(self.tail, names, 0.35), 0.025)

    def ear_plate(self, outline, thickness, cup, melt=0.012):
        base, tip = np.array(self.ear[0]), np.array(self.ear[1])
        up = unit(tip - base)
        forward = unit(self.ear_forward)
        self.ear_side = unit(np.cross(forward, up))
        self.ear_up, self.ear_outline = up, curve_points(outline, closed=True)
        return both("ear", plate(self.ear[0], self.ear_side, up, outline, thickness, cup=cup), "EarR", melt)

    def ear_mask(self, paint, margin):
        """Negative on the inside of the ears, away from their rims."""
        q = paint.p * vec(1, 1, 1)
        q[:, 0] = np.abs(q[:, 0])
        n = paint.n.copy()
        n[:, 0] *= np.sign(paint.p[:, 0])
        q = q - vec(*self.ear[0])
        rim = outline_distance(self.ear_outline, q @ self.ear_side, q @ self.ear_up)
        front = np.cross(self.ear_up, self.ear_side)
        front = front * np.sign(front @ unit(self.ear_forward))
        return np.maximum.reduce([rim + margin, (0.25 - n @ front) * 0.02, paint.near["ear"] - 0.004, 0.012 - q @ self.ear_up])

    def toes(self, paint, code):
        """Short lines that part the toes."""
        x, y, z = side_of(paint.p)
        for center, radii in (self.front_paw, self.hind_paw):
            for offset in (-0.32, 0.32):
                line = np.abs(x - center[0] - offset * radii[0]) - 0.0013
                paint.lay(code, np.maximum.reduce([line, center[1] + radii[1] * 0.55 - y, z - center[2] - radii[2] * 0.35]), 0.0007)

    def pads(self, paint, code):
        paint.lay(code, np.maximum(paint.p[:, 2] - 0.004, (paint.n[:, 2] + 0.75) * 0.02))


class Cat(Pet):
    hips, waist, chest = (0, -0.15, 0.25), (0, -0.01, 0.25), (0, 0.13, 0.27)
    neck, head = (0, 0.185, 0.335), (0, 0.26, 0.42)
    head_shift, head_scale = (0, -0.035, -0.032), 1.1
    spine = [(0, -0.155, 0.245), (0, -0.02, 0.245), (0, 0.105, 0.255)]
    spine_radii, torso_scale = [0.083, 0.082, 0.088], (0.98, 1, 1.04)
    front = [(0.05, 0.12, 0.225), (0.052, 0.098, 0.14), (0.052, 0.115, 0.055), (0.052, 0.15, 0.03)]
    front_radii, front_paw = [0.046, 0.035, 0.029, 0.026], ((0.052, 0.14, 0.027), (0.035, 0.044, 0.028))
    hind = [(0.055, -0.14, 0.225), (0.066, -0.082, 0.14), (0.062, -0.17, 0.078), (0.06, -0.125, 0.03)]
    hind_radii, hind_paw = [0.066, 0.05, 0.029, 0.026], ((0.06, -0.128, 0.027), (0.035, 0.05, 0.028))
    tail = [(0, -0.22, 0.285), (0, -0.30, 0.325), (0, -0.355, 0.405), (0, -0.365, 0.495), (0, -0.325, 0.565)]
    tail_radii = [0.03, 0.028, 0.027, 0.027, 0.025]
    ear, ear_forward = ((0.076, 0.245, 0.482), (0.104, 0.232, 0.588)), (0.32, 0.95, 0.0)
    eyes = dict(center=(0.058, 0.35, 0.414), direction=(0.45, 0.9, 0.05), width=0.07, height=0.074, tilt=-4)
    mouth = dict(center=(0, 0.37, 0.366), direction=(0, 1, -0.12), width=0.058, height=0.036)
    nose = (0, 0.372, 0.3865)
    bounds = ((-0.19, -0.43, -0.02), (0.19, 0.42, 0.63))

    def body(self):
        ear = [(-0.048, -0.02), (-0.041, 0.03), (-0.018, 0.082), (0.004, 0.108), (0.022, 0.082), (0.044, 0.028), (0.05, -0.02)]
        cheek = [(-0.02, 0.016), (0.02, 0.009), (0.044, -0.008), (0.016, -0.012), (0.03, -0.028), (-0.004, -0.026), (-0.026, -0.01)]
        parts = [
            self.torso(),
            Part("neck", chain([(0, 0.12, 0.29), (0, 0.215, 0.375)], [0.078, 0.07]), "Chest", 0.035),
            Part("head", ellipsoid(self.head, (0.132, 0.112, 0.106)), "Head", 0.022),
            Part("chest", ellipsoid((0, 0.165, 0.27), (0.058, 0.045, 0.062)), "Chest", 0.03),
        ] + both("head", ellipsoid((0.062, 0.29, 0.378), (0.068, 0.062, 0.05)), "Head", 0.03)
        parts += both("muzzle", ellipsoid((0.016, 0.35, 0.369), (0.026, 0.023, 0.019)), "Head", 0.014)
        parts += both("head", plate((0.122, 0.262, 0.385), (1, -0.25, 0.05), (0, 0, 1), cheek, 0.011, 0.004), "Head", 0.014)
        parts += self.limbs() + [self.tail_part()] + self.ear_plate(ear, 0.013, -0.5)
        parts.append(Part("nose", ellipsoid(self.nose, (0.0095, 0.006, 0.0062)), "Head", 0.003))
        return Body(parts)

    def tabby(self, paint, code, belly):
        """Stripes that wrap the back, thin towards the belly."""
        x, y, z = side_of(paint.p)
        wave = (noise(paint.p, 0.05, 3) - 0.5) * 0.03
        torso = np.minimum.reduce([paint.near["torso"], paint.near["hind"], paint.near["front"]])
        stripe = np.abs((y * 1.0 + wave + z * 0.12 + 5) % 0.062 - 0.031) - 0.010 * smooth(0.2, 0.31, z)
        paint.lay(code, np.maximum.reduce([stripe, torso - 0.014, 0.19 - z, y - 0.12]))
        legs = np.abs((z + wave * 0.6 + 5) % 0.045 - 0.022) - 0.0065
        paint.lay(code, np.maximum.reduce([legs, np.minimum(paint.near["front"], paint.near["hind"]) - 0.006, 0.07 - z, z - 0.17, 0.036 - np.abs(x)]))
        travel = np.hypot(y + 0.20, z - 0.27)
        paint.lay(code, np.maximum(np.abs((travel + 0.01) % 0.066 - 0.033) - 0.011, paint.near["tail"] - 0.004))
        # Three strokes on the brow and two on each cheek.
        brow = np.maximum.reduce([np.abs(x) - 0.0065, 0.475 - z, y - 0.4, 0.17 - y])
        side = np.maximum.reduce([np.abs(x - 0.034 + (z - 0.5) * 0.12) - 0.0055, 0.482 - z, 0.17 - y])
        paint.lay(code, np.maximum(np.minimum(brow, side), paint.near["head"] - 0.004))
        for level in (0.405, 0.378):
            stroke = np.abs(z - level - (x - 0.12) * 0.25) - 0.0055 * smooth(0.098, 0.12, x)
            paint.lay(code, np.maximum.reduce([stroke, 0.1 - x, 0.19 - y, paint.near["head"] - 0.004]))

    def paint(self, coat):
        def run(points, normals, body):
            base, light, dark, ear, nose = {
                "orange": ("f2a04e", "fff3e0", "d9742c", "f7b9a6", "ee8f86"), "calico": ("fdf6ec", "fffaf2", "4a4048", "f8bcb2", "f0918c"),
                "tuxedo": ("3c3b4c", "fbf8f4", "3c3b4c", "e8a7a8", "5a4a58"), "grey": ("9fabbd", "f6f5f3", "6c7891", "f3b8b4", "e58f92"),
                "cream": ("fbeeda", "fffaf0", "8a6a5c", "eeb6a6", "a87568"),
            }[coat]
            paint = Paint(points, normals, body, base)
            points = paint.p
            x, y, z = side_of(points)
            head = paint.near["head"]
            wobble = (noise(points, 0.045, 8) - 0.5) * 0.03
            under = np.maximum.reduce([z - 0.215 - wobble * 0.6 - smooth(0.05, 0.16, y) * 0.09, (normals[:, 2] - 0.1) * 0.03, x - 0.06])
            muzzle = np.minimum(ellipsoid((0.02, 0.352, 0.36), (0.042, 0.05, 0.034))(np.stack([x, y, z], 1)), np.maximum.reduce([x - 0.05 + (z - 0.3) * 0.2, z - 0.352, 0.2 - y, head - 0.02]))
            socks = np.maximum(z - 0.06 - wobble * 0.5, np.minimum(paint.near["paw"], np.minimum(paint.near["front"], paint.near["hind"])) - 0.01)
            tip = np.maximum(z - 1.0, ((points - vec(*self.tail[-1])) ** 2).sum(1) ** 0.5 - 0.058 - wobble * 0.4)
            if coat in ("orange", "grey"):
                paint.lay(light, under).lay(light, muzzle).lay(light, socks)
                self.tabby(paint, dark, light)
                paint.lay(light, tip)
            elif coat == "tuxedo":
                blaze = np.maximum(x - 0.012 - smooth(0.46, 0.38, z) * 0.02, np.maximum(z - 0.462, 0.3 - y))
                bib = np.maximum.reduce([x - 0.055 - wobble + (z - 0.27) * 0.12, 0.12 - y, z - 0.36])
                paint.lay(light, under).lay(light, muzzle).lay(light, blaze).lay(light, socks).lay(light, bib).lay(light, tip)
            elif coat == "calico":
                patches = noise(points * vec(1, 1, 0.7), 0.105, 5) - 0.1 * smooth(0.22, 0.12, z)
                shown = np.maximum.reduce([0.13 - z, paint.near["muzzle"] * -1 + 0.012])
                paint.lay("f0964a", np.maximum((0.56 - patches) * 0.12, shown))
                blacks = noise(points * vec(1, 1, 0.7), 0.1, 31)
                paint.lay(dark, np.maximum((0.61 - blacks) * 0.12, shown))
                # One orange ear, one black, and a white blaze between.
                cap = np.maximum.reduce([0.452 - z + (0.05 - x) * 0.55, head - 0.05, 0.2 - y, 0.014 - x])
                paint.lay("f0964a", np.maximum(cap, -points[:, 0])).lay(dark, np.maximum(cap, points[:, 0]))
                paint.lay(dark, np.maximum(paint.near["tail"] - 0.004, np.abs(z - 0.42) - 0.045))
            else:
                mask = ellipsoid((0, 0.36, 0.395), (0.066, 0.07, 0.062))(points) + wobble * 0.3
                paint.lay("d9b9a0", mask - 0.012).lay(dark, mask)
                paint.lay(dark, paint.near["ear"] - 0.002).lay(dark, socks - 0.012)
                paint.lay("d9b9a0", np.maximum(0.33 - z, paint.near["tail"] - 0.004)).lay(dark, np.maximum(0.375 - z, paint.near["tail"] - 0.004))
            paint.lay(ear, self.ear_mask(paint, 0.0125))
            if coat != "tuxedo":
                paint.lay("f9b8ad" if coat != "cream" else "b98474", ellipsoid((0.094, 0.335, 0.378), (0.018, 0.04, 0.0095))(np.stack([x, y, z], 1)))
            paint.lay(nose, paint.near["nose"] - 0.0012, 0.0008)
            self.toes(paint, "c9a59c" if coat != "cream" else "5f463e")
            self.pads(paint, "ee9f9b")
            return paint.rgb
        return run

    coats = ["orange", "calico", "tuxedo", "grey", "cream"]


class Dog(Pet):
    hips, waist, chest = (0, -0.18, 0.345), (0, -0.01, 0.35), (0, 0.17, 0.375)
    neck, head = (0, 0.235, 0.46), (0, 0.30, 0.57)
    head_shift, head_scale = (0, -0.055, -0.058), 1.14
    spine = [(0, -0.17, 0.34), (0, 0.0, 0.34), (0, 0.13, 0.352)]
    spine_radii, torso_scale = [0.104, 0.104, 0.12], (1, 1, 1.04)
    front = [(0.066, 0.145, 0.31), (0.068, 0.118, 0.19), (0.068, 0.137, 0.075), (0.068, 0.18, 0.036)]
    front_radii, front_paw = [0.058, 0.043, 0.036, 0.031], ((0.068, 0.165, 0.032), (0.043, 0.053, 0.033))
    hind = [(0.068, -0.165, 0.30), (0.082, -0.095, 0.185), (0.078, -0.205, 0.105), (0.075, -0.15, 0.036)]
    hind_radii, hind_paw = [0.082, 0.057, 0.036, 0.031], ((0.075, -0.155, 0.032), (0.043, 0.058, 0.033))
    tail = [(0, -0.255, 0.41), (0, -0.315, 0.47), (0, -0.305, 0.545), (0, -0.235, 0.57), (0, -0.185, 0.52)]
    tail_radii = [0.044, 0.054, 0.06, 0.056, 0.034]
    ear, ear_forward = ((0.088, 0.275, 0.652), (0.112, 0.27, 0.752)), (0.25, 0.97, 0.05)
    eyes = dict(center=(0.068, 0.4, 0.583), direction=(0.42, 0.92, 0.05), width=0.06, height=0.066, tilt=-6)
    mouth = dict(center=(0, 0.45, 0.51), direction=(0, 1, -0.45), width=0.06, height=0.04, lift=0.0016, steps=14)
    nose = (0, 0.472, 0.553)
    bounds = ((-0.22, -0.40, -0.02), (0.22, 0.52, 0.80))
    triangles, cell = 5800, 0.0065

    def body(self):
        ear = [(-0.044, -0.03), (-0.043, 0.02), (-0.024, 0.07), (0.0, 0.1), (0.022, 0.072), (0.042, 0.02), (0.044, -0.03)]
        cheek = [(-0.03, 0.03), (0.022, 0.022), (0.05, -0.002), (0.024, -0.008), (0.042, -0.034), (0.008, -0.03), (0.012, -0.056), (-0.03, -0.034)]
        parts = [
            self.torso(),
            Part("neck", chain([(0, 0.16, 0.40), (0, 0.25, 0.51)], [0.108, 0.098]), "Chest", 0.04),
            Part("head", ellipsoid(self.head, (0.138, 0.118, 0.114)), "Head", 0.025),
            Part("chest", ellipsoid((0, 0.21, 0.375), (0.085, 0.072, 0.095)), "Chest", 0.04),
        ] + both("head", ellipsoid((0.07, 0.315, 0.522), (0.074, 0.075, 0.062)), "Head", 0.03)
        parts += both("head", plate((0.122, 0.292, 0.53), (1, -0.3, 0), (0, 0, 1), cheek, 0.015, 0.005), "Head", 0.02)
        parts += [Part("muzzle", chain([(0, 0.36, 0.524), (0, 0.437, 0.522)], [0.056, 0.036]), "Head", 0.03)]
        parts += self.limbs() + [self.tail_part()] + self.ear_plate(ear, 0.018, -0.45, 0.016)
        parts.append(Part("nose", ellipsoid(self.nose, (0.0175, 0.012, 0.0125)), "Head", 0.004))
        return Body(parts)

    def paint(self, coat):
        def run(points, normals, body):
            base, light, ear = {
                "red": ("e8964a", "fff4e2", "f3b59b"), "black": ("45404a", "fdf0dc", "c98f80"), "cream": ("f6dfb8", "fffaf0", "f3bda6"),
            }[coat]
            paint = Paint(points, normals, body, base)
            points = paint.p
            x, y, z = side_of(points)
            right = np.stack([x, y, z], 1)
            wobble = (noise(points, 0.05, 4) - 0.5) * 0.03
            under = np.maximum.reduce([z - 0.29 - wobble - smooth(0.04, 0.2, y) * 0.17, (normals[:, 2] - 0.05) * 0.03, x - 0.085, y - 0.31])
            inner = np.maximum.reduce([z - 0.27, x - 0.064, np.minimum(paint.near["front"], paint.near["hind"]) - 0.01])
            socks = np.maximum(z - 0.115 - wobble, np.minimum(paint.near["paw"], np.minimum(paint.near["front"], paint.near["hind"])) - 0.012)
            cheeks = np.minimum(ellipsoid((0.066, 0.385, 0.512), (0.07, 0.115, 0.047))(right), ellipsoid((0.0, 0.42, 0.51), (0.05, 0.11, 0.05))(right))
            brows = ellipsoid((0.047, 0.41, 0.635), (0.0165, 0.06, 0.011))(right)
            curl = np.maximum(paint.near["tail"] - 0.004, np.hypot(y + 0.245, z - 0.51) - 0.062 + wobble * 0.4)
            if coat == "black":
                tan = "e09a55"
                paint.lay(tan, under - 0.018).lay(tan, socks - 0.03).lay(tan, cheeks - 0.014)
                brows = brows - 0.002
            paint.lay(light, under).lay(light, inner).lay(light, socks).lay(light, cheeks).lay(light, brows).lay(light, curl)
            paint.lay(ear, self.ear_mask(paint, 0.0135))
            if coat != "black":
                paint.lay("f8b39c", ellipsoid((0.104, 0.372, 0.535), (0.02, 0.06, 0.0105))(right))
            paint.lay("3a2f36", paint.near["nose"] - 0.0012, 0.0008)
            paint.lay("8d7f88", ellipsoid((0.0, 0.482, 0.5605), (0.007, 0.01, 0.0026))(points), 0.0008)
            self.toes(paint, "c8a592")
            self.pads(paint, "5a4750")
            return paint.rgb
        return run

    coats = ["red", "black", "cream"]


class Rabbit(Pet):
    hips, waist, chest = (0, -0.09, 0.135), (0, 0.0, 0.14), (0, 0.075, 0.14)
    neck, head = (0, 0.10, 0.185), (0, 0.15, 0.245)
    spine = [(0, -0.085, 0.125), (0, -0.01, 0.13), (0, 0.06, 0.12)]
    spine_radii, torso_scale = [0.104, 0.099, 0.077], (0.94, 1, 1)
    front = [(0.036, 0.085, 0.11), (0.037, 0.072, 0.072), (0.037, 0.083, 0.034), (0.037, 0.112, 0.018)]
    front_radii, front_paw = [0.034, 0.024, 0.02, 0.018], ((0.037, 0.106, 0.017), (0.022, 0.033, 0.0175))
    hind = [(0.054, -0.105, 0.115), (0.071, -0.035, 0.078), (0.069, -0.115, 0.034), (0.068, -0.035, 0.019)]
    hind_radii, hind_paw = [0.069, 0.044, 0.022, 0.02], ((0.068, -0.048, 0.018), (0.025, 0.054, 0.0185))
    tail = [(0, -0.175, 0.14), (0, -0.20, 0.155), (0, -0.215, 0.165)]
    tail_radii = [0.022, 0.034, 0.03]
    ear, ear_forward = ((0.033, 0.125, 0.315), (0.048, 0.085, 0.45)), (0.22, 0.93, 0.25)
    eyes = dict(center=(0.066, 0.205, 0.252), direction=(0.78, 0.62, 0.05), width=0.05, height=0.055, tilt=0)
    mouth = dict(center=(0, 0.23, 0.215), direction=(0, 1, -0.2), width=0.036, height=0.023)
    nose = (0, 0.2335, 0.2315)
    bounds = ((-0.15, -0.26, -0.02), (0.15, 0.27, 0.50))
    triangles, cell = 4400, 0.0043

    def body(self):
        ear = [(-0.019, -0.03), (-0.026, 0.04), (-0.029, 0.09), (-0.02, 0.14), (0.0, 0.16), (0.02, 0.14), (0.029, 0.09), (0.026, 0.04), (0.019, -0.03)]
        parts = [
            self.torso(),
            Part("neck", chain([(0, 0.07, 0.155), (0, 0.13, 0.215)], [0.066, 0.058]), "Chest", 0.03),
            Part("head", ellipsoid(self.head, (0.081, 0.087, 0.078)), "Head", 0.02),
            Part("chest", ellipsoid((0, 0.102, 0.142), (0.05, 0.036, 0.042)), "Chest", 0.025),
        ] + both("head", ellipsoid((0.035, 0.185, 0.215), (0.047, 0.045, 0.036)), "Head", 0.025)
        parts += both("muzzle", ellipsoid((0.0115, 0.216, 0.217), (0.0185, 0.017, 0.0145)), "Head", 0.01)
        parts += self.limbs() + [self.tail_part()] + self.ear_plate(ear, 0.0095, -0.5, 0.012)
        parts.append(Part("nose", ellipsoid(self.nose, (0.0068, 0.0045, 0.0046)), "Head", 0.003))
        return Body(parts)

    def paint(self, coat):
        def run(points, normals, body):
            base, light = {"brown": ("b98a63", "fdf1df"), "white": ("fdf9f4", "ffffff"), "dutch": ("7d8596", "fbf9f6")}[coat]
            paint = Paint(points, normals, body, base)
            points = paint.p
            x, y, z = side_of(points)
            right = np.stack([x, y, z], 1)
            wobble = (noise(points, 0.03, 6) - 0.5) * 0.02
            under = np.maximum.reduce([z - 0.085 - wobble - smooth(0.02, 0.11, y) * 0.05, (normals[:, 2] - 0.1) * 0.02])
            tail = np.maximum(paint.near["tail"] - 0.004, -0.18 - y * -1 - 0.36)
            muzzle = ellipsoid((0.0, 0.225, 0.21), (0.042, 0.04, 0.03))(points)
            if coat == "dutch":
                # A white collar and blaze, and dark ears, cheeks, and rump.
                collar = np.maximum(np.abs(y - 0.055 + (z - 0.13) * 0.25) - 0.05 - wobble, paint.near["head"] * -1 + 0.012)
                blaze = np.maximum(x - 0.012 - smooth(0.29, 0.21, z) * 0.026, 0.17 - y)
                paint.lay(light, collar).lay(light, blaze).lay(light, np.maximum(z - 0.045, x * 0 - 1))
            else:
                paint.lay(light, under).lay(light, ellipsoid((0.064, 0.205, 0.25), (0.036, 0.036, 0.036))(right) if coat == "brown" else muzzle)
            paint.lay(light, muzzle).lay(light, np.maximum(paint.near["tail"] - 0.004, y + 0.168))
            paint.lay("f6b7ae", self.ear_mask(paint, 0.0085))
            paint.lay("f9bcb2", ellipsoid((0.052, 0.21, 0.216), (0.013, 0.03, 0.0065))(right))
            paint.lay("ee8f8f", paint.near["nose"] - 0.001, 0.0008)
            self.toes(paint, "d0b3a8")
            return paint.rgb
        return run

    coats = ["brown", "white", "dutch"]


def armature_for(name, pet):
    data = bpy.data.armatures.new(name + "Rig")
    rig = bpy.data.objects.new(name + "Rig", data)
    bpy.context.collection.objects.link(rig)
    bpy.context.view_layer.objects.active = rig
    bpy.ops.object.mode_set(mode="EDIT")
    for bone_name, (start, end, parent) in pet.bones().items():
        bone = data.edit_bones.new(bone_name)
        bone.head, bone.tail = start, end
        if parent:
            bone.parent = data.edit_bones[parent]
    bpy.ops.object.mode_set(mode="OBJECT")
    return rig


def skin(obj, rig, weights, names):
    for index, bone in enumerate(names):
        group = obj.vertex_groups.new(name=bone)
        for vertex in np.nonzero(weights[:, index] > 0)[0]:
            group.add([int(vertex)], float(weights[vertex, index]), "REPLACE")
    obj.parent = rig
    obj.modifiers.new("Armature", "ARMATURE").object = rig


def build_pet(name, pet):
    body = pet.body()
    body.warp = pet.drawn_place
    rig = armature_for(name, pet)
    names = list(pet.bones())
    obj = build_mesh(name, body, *pet.bounds, pet.cell, pet.triangles)
    unwrap(obj)
    points = positions(obj)
    for coat, picture in zip(pet.coats, bake(obj, body, [pet.paint(coat) for coat in pet.coats], pet.size)):
        save_picture(MODELS / f"{name}_{coat}.png", picture)
    obj.data.normals_split_custom_set_from_vertices(body.gradient(points).tolist())
    obj.data.materials.append(bpy.data.materials.new("Coat"))
    skin(obj, rig, body.bone_weights(points, names, 0.006), names)
    head_only = Body([part for part in body.parts if part.name in ("head", "muzzle", "neck")])
    head_only.warp = pet.drawn_place
    patches = []
    for side in (1, -1):
        eye = pet.face_place(pet.eyes)
        for key in ("center", "direction"):
            eye[key] = (eye[key][0] * side, *eye[key][1:])
        tilt = eye.pop("tilt") * side
        patches.append(face_patch("eye", head_only, mirror=side < 0, tilt=tilt, **eye))
        set_second_uv(patches[-1], [(0, 0)] * len(patches[-1].data.vertices))
    patches.append(face_patch("mouth", head_only, **pet.face_place(pet.mouth)))
    set_second_uv(patches[-1], [(1, 0)] * len(patches[-1].data.vertices))
    face = join(patches, name + "_face")
    face.data.normals_split_custom_set_from_vertices(head_only.gradient(positions(face)).tolist())
    face.data.materials.append(bpy.data.materials.new("Face"))
    weights = np.zeros((len(face.data.vertices), 1))
    weights[:] = 1
    skin(face, rig, weights, ["Head"])
    export(name, [rig, obj, face], True)


# --- Faces --------------------------------------------------------------------

FACE_CELL = 192


def face_cell(draw):
    """One transparent picture; draw gets x and y from -1 to 1 and returns layers of (colour, mask, opacity)."""
    n = FACE_CELL * 3
    axis = (np.arange(n) + 0.5) / n * 2 - 1
    x, y = np.meshgrid(axis, axis)
    rgb, alpha = np.zeros((n, n, 3), dtype=np.float32), np.zeros((n, n), dtype=np.float32)
    first = True
    for code, mask, strength in draw(x.astype(np.float32), y.astype(np.float32)):
        share = (1 - smooth(-0.008, 0.008, mask)) * strength
        rgb = np.tile(color(code), (n, n, 1)) if first else rgb * (1 - share[..., None]) + color(code) * share[..., None]
        alpha = np.maximum(alpha, share)
        first = False
    picture = np.concatenate([rgb, alpha[..., None]], axis=2)
    return picture.reshape(FACE_CELL, 3, FACE_CELL, 3, 4).mean(axis=(1, 3))


def oval(x, y, cx, cy, rx, ry, power=2.0):
    return ((np.abs((x - cx) / rx) ** power + np.abs((y - cy) / ry) ** power) ** (1 / power) - 1) * min(rx, ry)


def open_eye(dark, middle, light, line, pupil, white):
    """Outer corner towards +x: a heavy upper lid, a banded iris, and two highlights."""
    def draw(x, y):
        shape = oval(x, y, 0, -0.04, 0.72, 0.82, 2.3)
        lid = np.maximum(oval(x, y, 0.02, -0.02, 0.86, 0.94, 2.3), -oval(x, y, -0.02, -0.17, 0.74, 0.84, 2.2))
        lash = oval(*[x * 0.8 + y * 0.6, y * 0.8 - x * 0.6], 0.90, -0.06, 0.2, 0.075)
        inner = np.maximum(shape + 0.05, 0)
        yield line, np.minimum(np.minimum(shape, np.maximum(lid, -0.15 - y)), lash), 1.0
        if white:
            yield "fffdf8", shape + 0.055, 1.0
        iris = np.maximum(oval(x, y, -0.03, -0.05, 0.60, 0.76), shape + 0.055) if white else shape + 0.07
        yield dark, iris, 1.0
        yield middle, np.maximum(iris + 0.05, y - 0.22 + x * x * 0.3), 1.0
        yield light, np.maximum(iris + 0.09, oval(x, y, -0.02, -0.62, 0.55, 0.36)), 1.0
        yield "2a2230", oval(x, y, -0.03, -0.02, pupil[0], pupil[1]), 1.0
        yield "ffffff", oval(x, y, -0.26, 0.34, 0.19, 0.23), 1.0
        yield "ffffff", oval(x, y, 0.26, -0.38, 0.10, 0.12), 1.0
    return draw


def lid_line(line, bend, thick):
    """A shut eye: bend below zero sleeps, above zero smiles."""
    def draw(x, y):
        arc = np.abs(y + 0.12 - bend * (0.5 - x * x)) - thick * (1.05 - 0.5 * x * x)
        lash = np.abs(y + 0.12 + bend * 0.35 + (x - 0.8) * 0.7) - 0.05
        yield line, np.minimum(np.maximum(arc, np.abs(x) - 0.78), np.maximum(lash, np.abs(x - 0.82) - 0.13)), 1.0
    return draw


def mouth_lines(line, width, open_mouth):
    """A soft w under a short line from the nose, with a tongue for a panting dog."""
    def draw(x, y):
        a = np.abs(np.hypot((np.abs(x) - width) / width, (y - 0.12) / 0.62) - 1) * 0.42 - 0.085
        curve = np.maximum(a, y - 0.16)
        stem = np.maximum(np.abs(x) - 0.05, np.maximum(0.05 - y, y - 0.72))
        yield line, np.minimum(curve, stem), 1.0
        if open_mouth:
            gape = np.maximum(oval(x, y, 0, -0.3, 0.33, 0.52), y + 0.16 + np.abs(x) * 0.5)
            yield "7a3f48", gape, 1.0
            yield "f58f8c", np.maximum(oval(x, y, 0, -0.52, 0.22, 0.26), gape + 0.07), 1.0
    return draw


## Rows of the picture, from the top: the animal's file and its iris from dark to light.
FACES = [
    ("cat_green", dict(dark="2f7d5b", middle="57b87a", light="b8ec9a", pupil=(0.17, 0.46))),
    ("cat_amber", dict(dark="b8641c", middle="eda032", light="ffe07a", pupil=(0.17, 0.46))),
    ("cat_blue", dict(dark="2c68b0", middle="4fa6e6", light="b5ecff", pupil=(0.17, 0.46))),
    ("dog", dict(dark="4a2c22", middle="7c4a2e", light="c98a4e", pupil=(0.26, 0.36))),
    ("rabbit", dict(dark="4b2a35", middle="8a4650", light="d98a86", pupil=(0.28, 0.40))),
]


def build_faces():
    rows = []
    for name, eye in FACES:
        line = "3b2a33"
        is_cat = name.startswith("cat")
        cells = [
            open_eye(line=line, white=False, **eye), lid_line(line, -0.34, 0.085), lid_line(line, 0.55, 0.095),
            mouth_lines("6b4650", 0.4, name == "dog"),
        ]
        rows.append(np.concatenate([face_cell(cell) for cell in cells], axis=1))
    save_picture(MODELS / "faces.png", np.concatenate(rows[::-1], axis=0))


# --- Birds --------------------------------------------------------------------


def feather_fan(length, spread, tip, scallops):
    """A tail: narrow at its root, with rounded feather ends. Runs along -v."""
    points = [(-tip * 0.35, 0.02), (-tip * 0.5, -length * 0.4)]
    for index in range(scallops):
        a, b = -tip + 2 * tip * index / scallops, -tip + 2 * tip * (index + 1) / scallops
        middle = (a + b) / 2
        reach = -length * (1 + spread * (1 - abs(middle) / tip))
        points += [(a * 0.96 + middle * 0.04, reach * 0.95), (middle, reach)]
    points += [(tip * 0.96, -length * 0.95), (tip * 0.5, -length * 0.4), (tip * 0.35, 0.02)]
    return points


def wing_outline(span, chord, fingers, taper):
    """From the shoulder out along u: a smooth front edge and rounded feathers behind."""
    front = [(0, chord * 0.42), (span * 0.25, chord * 0.52), (span * 0.55, chord * 0.5), (span * 0.85, chord * 0.28), (span, chord * 0.02)]
    back = []
    for index in range(fingers):
        t = 1 - (index + 0.5) / fingers
        width = chord * (0.58 - taper * t * t)
        back.append((span * t + span * 0.25 / fingers, -width * 0.93))
        back.append((span * t, -width))
        back.append((span * t - span * 0.42 / fingers, -width * 0.80))
    return front + back + [(-chord * 0.12, -chord * 0.35), (-chord * 0.12, chord * 0.2)]


class Bird:
    """Modelled in flight: the body lies along +Y, and the wings are spread along X."""

    triangles, wing_triangles = 1500, 560
    cell = 0.0036
    # An eye needs some thirty pixels to stay round.
    size = 1024
    neck_blend = (0.0, 0.03)
    webbed = False
    # A swimmer is only seen from above the water, so it goes without legs.
    swims = False
    # Degrees from straight ahead, and up.
    eye_turn = (55, 6)

    def parts(self):
        length, tail_v = self.tail_length, vec(0, 1, self.tail_drop)
        found = [
            Part("body", ellipsoid(self.body_at, self.body_radii), "", 0.02),
            Part("breast", ellipsoid(self.breast_at, self.breast_radii), "", 0.03),
            Part("neck", chain(self.neck_path, self.neck_radii), "", 0.02),
            Part("head", ellipsoid(self.head_at, self.head_radii), "", 0.02),
            Part("rump", chain([self.body_at, self.tail_at], [self.body_radii[2] * 0.6, self.body_radii[2] * 0.3]), "", 0.03),
            Part("tail", plate(self.tail_at, (1, 0, 0), tail_v, feather_fan(length, self.tail_round, self.tail_width, 5), 0.0055, 0.0032, cup=-0.35), "", 0.012),
            Part("beak", self.beak(), "", 0.004),
        ]
        if self.swims:
            return found
        hx, hy, hz = self.hip_at
        r = self.leg_radius
        found += both("thigh", ellipsoid((hx, hy, hz), (r * 2.6, r * 3.0, r * 3.2)), "", 0.012)
        foot = hz - self.leg_length
        found += both("leg", chain([(hx, hy, hz), (hx, hy - r, hz - self.leg_length * 0.5), (hx, hy, foot)], [r * 1.1, r, r]), "", 0.003)
        for angle in (-32, 0, 32, 180):
            s, c = math.sin(math.radians(angle)), math.cos(math.radians(angle))
            reach = self.toe * (0.7 if angle == 180 else 1)
            found += both("leg", chain([(hx, hy, foot), (hx + s * reach, hy + c * reach, foot)], [r, r * 0.85]), "", 0.003)
        if self.webbed:
            fan = [(0, 0), (-0.6 * self.toe, 0.85 * self.toe), (0, self.toe), (0.6 * self.toe, 0.85 * self.toe)]
            found += both("leg", plate((hx, hy, foot), (1, 0, 0), (0, 1, 0), fan, r * 0.6, r * 0.6), "", 0.003)
        return found

    def beak(self):
        x, y, z = self.beak_at
        w = self.beak_width
        path = [(0, y - 0.01, z), (0, y + self.beak_length * 0.5, z + 0.001), (0, y + self.beak_length, z - self.beak_hook)]
        return squashed(chain([np.array(p) / vec(1, 1, 0.8) for p in path], [w, w * 0.72, w * 0.22]), (1, 1, 0.8))

    def wing(self):
        outline = wing_outline(self.wing_span, self.wing_chord, self.fingers, self.wing_taper)
        x, y, z = self.shoulder_at
        self.wing_rim = curve_points(outline, closed=True)
        return Body([Part("wing", plate((x, y, z), (1, 0, 0), (0, 1, 0), outline, 0.0062, 0.0028, cup=-0.10), "", 0.01)])

    def lay_eye(self, paint, iris, ring=None):
        """A dark eye with an iris crescent and a highlight, drawn flat on the skin where it sits.

        Drawn from the side instead, it would smear towards the beak, where the head curves away."""
        look, place = self.eye_place()
        ahead = vec(-look[1], look[0], 0) / math.hypot(look[0], look[1])
        above = np.cross(look, ahead)
        away = np.stack(side_of(paint.p), axis=1) - place
        u, v = away @ ahead, away @ above * 0.92
        r = self.eye_size * 0.5
        other = np.maximum(np.abs(away @ look) - r, 0) * 12

        def disc(du, dv, size):
            return np.hypot(u - r * du, v - r * dv) - r * size + other

        if ring:
            paint.lay(ring, disc(0, 0, 1.2), 0.0005)
        paint.lay("2b2430", disc(0, 0, 1), 0.0004)
        paint.lay(iris, np.maximum(disc(0, -0.16, 0.7), v + r * 0.1), 0.0004)
        paint.lay("ffffff", disc(0.26, 0.36, 0.31), 0.0003)
        paint.lay("ffffff", disc(-0.3, -0.42, 0.14), 0.0003)

    def eye_place(self):
        """The way the right eye looks, and where that meets the head."""
        turn, lift = map(math.radians, self.eye_turn)
        way = vec(math.sin(turn) * math.cos(lift), math.cos(turn) * math.cos(lift), math.sin(lift))
        radii = vec(*self.head_radii)
        place = way / np.linalg.norm(way / radii)
        look = place / radii ** 2
        return look / np.linalg.norm(look), place + vec(*self.head_at)

    def wing_paint(self, base, tips, bar, cover, lines=0.0011):
        """Darker long feathers, a light bar, and a patch of short feathers in front."""
        def run(points, normals, body):
            paint = Paint(points, normals, body, base)
            points = paint.p
            u = np.abs(points[:, 0]) - self.shoulder_at[0]
            v = points[:, 1] - self.shoulder_at[1]
            chord, span = self.wing_chord, self.wing_span
            paint.lay(tips, v + chord * 0.04 - u * 0.12)
            if lines:
                step = span / self.fingers
                fan = np.abs((u - (v + chord * 0.1) * 0.28 + step * 0.05) % step - step / 2) - lines
                darker = "%02x%02x%02x" % tuple(int(c * 255 * 0.82) for c in color(tips))
                paint.lay(darker, np.maximum(fan, v + chord * 0.10 - u * 0.12))
            if bar:
                paint.lay(bar, np.maximum(np.abs(v - u * 0.12 + chord * 0.05) - chord * 0.055, u - span * 0.72))
            if cover:
                paint.lay(cover, chord * 0.2 + u * 0.10 - v)
            return paint.rgb
        return run


class Sparrow(Bird):
    body_at, body_radii = (0, -0.005, -0.004), (0.056, 0.078, 0.055)
    breast_at, breast_radii = (0, 0.03, -0.006), (0.051, 0.052, 0.05)
    neck_path, neck_radii = [(0, 0.035, 0.012), (0, 0.062, 0.03)], [0.048, 0.046]
    head_at, head_radii = (0, 0.078, 0.036), (0.053, 0.051, 0.048)
    tail_at, tail_length, tail_width, tail_round, tail_drop = (0, -0.07, 0.006), 0.075, 0.021, 0.05, -0.04
    beak_at, beak_length, beak_width, beak_hook = (0, 0.124, 0.028), 0.019, 0.0105, 0.003
    hip_at, leg_length, leg_radius, toe = (0.021, -0.008, -0.045), 0.042, 0.0034, 0.022
    eye_turn, eye_size = (47, 5), 0.026
    shoulder_at, wing_span, wing_chord, fingers, wing_taper = (0.036, 0.018, 0.02), 0.125, 0.082, 6, 0.24
    neck_blend = (0.035, 0.075)
    bounds = ((-0.075, -0.17, -0.105), (0.075, 0.16, 0.10))
    coats = ["russet", "dusky"]

    def colors(self, coat):
        return {"russet": dict(cap="b5653a", back="c98d58", light="fdf0de", cheek="fff8ec", bib="4a3a3c", streak="7d4d34", tips="8a5a3c", bar="fff1dc"),
                "dusky": dict(cap="8d8174", back="ad9a82", light="f6ece0", cheek="fbf4ea", bib="57504f", streak="6d5f54", tips="75685c", bar="f3e6d4")}[coat]

    def paint(self, coat):
        c = self.colors(coat)

        def run(points, normals, body):
            paint = Paint(points, normals, body, c["back"])
            x, y, z = side_of(points)
            paint.lay(c["light"], z - 0.002 - np.clip(y, 0, 0.1) * 0.05)
            streaks = np.maximum.reduce([np.abs((x + 0.0045) % 0.018 - 0.009) - 0.0028, 0.03 - z, y - 0.03, -0.075 - y])
            paint.lay(c["streak"], streaks)
            paint.lay(c["cheek"], np.maximum(ellipsoid((0.045, 0.078, 0.022), (0.04, 0.036, 0.024))(np.stack([x, y, z], 1)), z - 0.052))
            paint.lay(c["cap"], np.maximum(0.052 - z - np.clip(0.07 - y, 0, 0.03) * 0.6, 0.034 - y))
            paint.lay(c["light"], ellipsoid((0, 0.118, 0.012), (0.036, 0.034, 0.017))(points))
            paint.lay(c["bib"], ellipsoid((0, 0.108, -0.004), (0.0125, 0.03, 0.0125))(points))
            paint.lay(c["bib"], ellipsoid((0.049, 0.062, 0.024), (0.012, 0.0095, 0.0085))(np.stack([x, y, z], 1)))
            paint.lay(c["tips"], paint.near["tail"] - 0.003)
            paint.lay(c["streak"], np.maximum(paint.near["tail"] - 0.003, np.abs((x + 0.0) % 0.0085 - 0.00425) - 0.0007))
            paint.lay("85736c", paint.near["beak"] - 0.0012).lay("e29a72", paint.near["leg"] - 0.0016)
            self.lay_eye(paint, "8a5a3a")
            return paint.rgb
        return run

    def paint_wing(self, coat):
        c = self.colors(coat)
        return self.wing_paint(c["cap"], c["tips"], c["bar"], None)


class Bluebird(Sparrow):
    head_at, head_radii = (0, 0.077, 0.037), (0.052, 0.05, 0.048)
    tail_length, tail_width, tail_round = 0.092, 0.024, -0.12
    beak_width, beak_length = 0.0085, 0.021
    coats = ["azure", "teal"]

    def colors(self, coat):
        return {"azure": dict(top="3f8fe0", deep="2a5fb8", breast="f39a63", light="fff6ea", bar="8cc9ff"),
                "teal": dict(top="35b3b0", deep="1f7488", breast="ffd27a", light="fffaf0", bar="a5efe2")}[coat]

    def paint(self, coat):
        c = self.colors(coat)

        def run(points, normals, body):
            paint = Paint(points, normals, body, c["top"])
            x, y, z = side_of(points)
            paint.lay(c["breast"], z - 0.012 - np.clip(y, 0, 0.1) * 0.02)
            paint.lay(c["light"], np.maximum(z - 0.02, y + 0.012 + (z + 0.03) * 0.7))
            paint.lay(c["top"], np.maximum(ellipsoid((0, 0.08, 0.042), (0.07, 0.06, 0.034))(points), z * -1 + 0.018))
            paint.lay(c["deep"], np.maximum(ellipsoid((0.045, 0.106, 0.036), (0.03, 0.034, 0.0075))(np.stack([x, y, z], 1)), 0.05 - y))
            paint.lay(c["bar"], np.maximum(0.076 - z, 0.03 - y))
            paint.lay(c["deep"], paint.near["tail"] - 0.003)
            paint.lay(c["top"], np.maximum(paint.near["tail"] - 0.003, np.abs(x) - 0.007))
            paint.lay("3d3a4c", paint.near["beak"] - 0.0015).lay("6a5560", paint.near["leg"] - 0.0016)
            self.lay_eye(paint, "4a6a9c")
            return paint.rgb
        return run

    def paint_wing(self, coat):
        c = self.colors(coat)
        return self.wing_paint(c["top"], c["deep"], c["bar"], None)


class Dove(Bird):
    body_at, body_radii = (0, -0.015, -0.004), (0.070, 0.112, 0.068)
    breast_at, breast_radii = (0, 0.045, 0.0), (0.066, 0.068, 0.066)
    neck_path, neck_radii = [(0, 0.06, 0.02), (0, 0.102, 0.062)], [0.056, 0.042]
    head_at, head_radii = (0, 0.116, 0.079), (0.048, 0.049, 0.046)
    tail_at, tail_length, tail_width, tail_round, tail_drop = (0, -0.105, 0.004), 0.125, 0.04, 0.12, -0.03
    beak_at, beak_length, beak_width, beak_hook = (0, 0.160, 0.071), 0.022, 0.0085, 0.005
    hip_at, leg_length, leg_radius, toe = (0.028, -0.012, -0.056), 0.047, 0.0046, 0.028
    eye_turn, eye_size = (48, 5), 0.0245
    shoulder_at, wing_span, wing_chord, fingers, wing_taper = (0.045, 0.03, 0.026), 0.21, 0.118, 7, 0.28
    neck_blend = (0.05, 0.105)
    bounds = ((-0.095, -0.26, -0.13), (0.095, 0.2, 0.15))
    triangles, cell = 1600, 0.0045
    coats = ["white", "grey", "mauve"]

    def colors(self, coat):
        return {"white": dict(top="fbf8f5", low="ffffff", head="fdfbf8", neck="f0e4e6", tips="dcdce8", bar=None, tail="e8e8f0"),
                "grey": dict(top="a9b4c8", low="c3cbd9", head="7f8cab", neck="6fb09e", tips="66728f", bar="4f5872", tail="5f6a88"),
                "mauve": dict(top="cfae9c", low="f2d9cd", head="d9b8ae", neck="55465a", tips="9b7568", bar="5a4652", tail="a9857a")}[coat]

    def paint(self, coat):
        c = self.colors(coat)

        def run(points, normals, body):
            paint = Paint(points, normals, body, c["top"])
            x, y, z = side_of(points)
            paint.lay(c["low"], z + 0.012 - np.clip(y, 0, 0.1) * 0.2)
            along = y * 0.7 + z * 0.72
            paint.lay(c["head"], 0.105 - along)
            if coat == "mauve":
                paint.lay("fff4ee", np.maximum.reduce([np.abs(along - 0.092) - 0.0085, 0.03 - y, (0.2 - np.abs(normals[:, 0])) * 0.02]))
                paint.lay(c["neck"], np.maximum.reduce([np.abs(along - 0.092) - 0.0052, 0.03 - y, (0.3 - np.abs(normals[:, 0])) * 0.02]))
            else:
                paint.lay(c["neck"], np.abs(along - 0.092) - 0.016)
                if coat == "grey":
                    paint.lay("a58fc9", np.abs(along - 0.078) - 0.006)
            paint.lay(c["tail"], paint.near["tail"] - 0.003)
            if coat != "white":
                paint.lay("fdf6f2", np.maximum(paint.near["tail"] - 0.003, y + 0.212))
            paint.lay("f0a09a" if coat != "grey" else "4c4a5c", paint.near["beak"] - 0.0015).lay("ea8584", paint.near["leg"] - 0.002)
            paint.lay("ffffff", np.maximum(paint.near["beak"] - 0.0018, ellipsoid((0, 0.158, 0.081), (0.01, 0.0085, 0.0055))(points)))
            self.lay_eye(paint, "e0703c", "ffe9e2" if coat != "white" else "f7cfcb")
            return paint.rgb
        return run

    def paint_wing(self, coat):
        c = self.colors(coat)
        return self.wing_paint(c["top"], c["tips"], c["bar"], None, 0.0014)


class Gull(Bird):
    body_at, body_radii = (0, -0.02, 0.0), (0.078, 0.145, 0.072)
    breast_at, breast_radii = (0, 0.055, 0.004), (0.074, 0.08, 0.072)
    neck_path, neck_radii = [(0, 0.08, 0.02), (0, 0.138, 0.076)], [0.06, 0.047]
    head_at, head_radii = (0, 0.156, 0.095), (0.055, 0.06, 0.053)
    tail_at, tail_length, tail_width, tail_round, tail_drop = (0, -0.14, 0.004), 0.105, 0.045, 0.02, -0.02
    beak_at, beak_length, beak_width, beak_hook = (0, 0.208, 0.085), 0.05, 0.0125, 0.007
    hip_at, leg_length, leg_radius, toe = (0.032, -0.012, -0.062), 0.082, 0.0055, 0.038
    eye_turn, eye_size = (48, 7), 0.0265
    shoulder_at, wing_span, wing_chord, fingers, wing_taper = (0.05, 0.045, 0.03), 0.40, 0.125, 8, 0.36
    neck_blend = (0.075, 0.14)
    webbed = True
    bounds = ((-0.105, -0.28, -0.17), (0.105, 0.29, 0.17))
    triangles, wing_triangles, cell = 1700, 620, 0.005
    coats = ["white", "speckled"]

    def paint(self, coat):
        def run(points, normals, body):
            young = coat == "speckled"
            paint = Paint(points, normals, body, "fdfbf8" if not young else "e8dccb")
            x, y, z = side_of(points)
            back = np.maximum.reduce([0.03 - z - np.clip(0.02 - y, 0, 0.1) * 0.12, y - 0.07, -0.15 - y])
            paint.lay("a9bbd3" if not young else "b9a48d", back)
            if young:
                paint.lay("9d8670", np.maximum((0.66 - noise(points, 0.014, 2)) * 0.02, y - 0.2))
            paint.lay("fdfbf8" if not young else "8b7664", paint.near["tail"] - 0.003)
            paint.lay("f7b531" if not young else "5a4c4a", paint.near["beak"] - 0.0018)
            if not young:
                paint.lay("e4572e", np.maximum(paint.near["beak"] - 0.002, ellipsoid((0, 0.243, 0.073), (0.02, 0.0065, 0.0075))(points)))
            paint.lay("f7a62f" if not young else "d8a58c", paint.near["leg"] - 0.0022)
            self.lay_eye(paint, "d9a53a", "f0813c" if not young else None)
            return paint.rgb
        return run

    def paint_wing(self, coat):
        young = coat == "speckled"
        inner = self.wing_paint("a9bbd3" if not young else "b9a48d", "a9bbd3" if not young else "8b7664", None, None, 0.0016)

        def run(points, normals, body):
            rgb = inner(points, normals, body)
            u, v = np.abs(points[:, 0]) - self.shoulder_at[0], points[:, 1] - self.shoulder_at[1]
            paint = Paint(points, normals, body, "ffffff")
            paint.rgb = rgb
            if not young:
                rim = outline_distance(self.wing_rim, u, v)
                paint.lay("fdfbf8", np.maximum(-rim - 0.0125, v))
            paint.lay("3d3e52", 0.315 - u - v * 0.35)
            for place in (0.352, 0.38):
                paint.lay("ffffff", np.hypot(u - place, v + 0.016) - 0.0085)
            return paint.rgb
        return run


class Duck(Bird):
    body_at, body_radii = (0, -0.03, 0.0), (0.108, 0.175, 0.088)
    breast_at, breast_radii = (0, 0.07, -0.002), (0.095, 0.092, 0.082)
    neck_path, neck_radii = [(0, 0.10, 0.03), (0, 0.128, 0.10), (0, 0.14, 0.155)], [0.065, 0.049, 0.05]
    head_at, head_radii = (0, 0.152, 0.183), (0.064, 0.07, 0.061)
    tail_at, tail_length, tail_width, tail_round, tail_drop = (0, -0.175, 0.03), 0.085, 0.045, 0.3, -0.45
    beak_at, beak_length, beak_width, beak_hook = (0, 0.212, 0.168), 0.066, 0.02, 0.002
    hip_at, leg_length, leg_radius, toe = (0.045, -0.015, -0.07), 0.062, 0.0075, 0.05
    eye_turn, eye_size = (48, 9), 0.0315
    shoulder_at, wing_span, wing_chord, fingers, wing_taper = (0.072, 0.045, 0.034), 0.27, 0.15, 7, 0.32
    neck_blend = (0.075, 0.15)
    swims = True
    bounds = ((-0.14, -0.31, -0.17), (0.14, 0.31, 0.27))
    triangles, wing_triangles, cell = 2000, 620, 0.0058
    coats = ["drake", "hen", "white"]

    def beak(self):
        x, y, z = self.beak_at
        bill = [(-0.014, -0.012), (-0.017, 0.022), (-0.025, 0.05), (-0.016, 0.066), (0.0, 0.069), (0.016, 0.066), (0.025, 0.05), (0.017, 0.022), (0.014, -0.012)]
        flat = plate((0, y, z - 0.006), (1, 0, 0), (0, 1, -0.06), bill, 0.012, 0.0055, cup=-0.5, bow=0.12)
        root = ellipsoid((0, y - 0.004, z + 0.002), (0.022, 0.024, 0.017))
        return lambda p: melt(flat(p), root(p), 0.014)

    def paint(self, coat):
        def run(points, normals, body):
            paint = Paint(points, normals, body, {"drake": "e9e6e4", "hen": "c99a6a", "white": "fffdf8"}[coat])
            x, y, z = side_of(points)
            neck = z * 0.95 + y * 0.12
            if coat == "drake":
                paint.lay("b9a596", np.maximum(0.045 - z, y - 0.07))
                paint.lay("9a5a44", 0.045 - y + (z - 0.02) * 0.45)
                paint.lay("4b4654", y + 0.165 + z * 0.2)
                paint.lay("ffffff", np.maximum(0.088 - neck, 0.04 - y)).lay("1f8a6b", np.maximum(0.107 - neck, 0.04 - y))
                paint.lay("37b08a", np.maximum(ellipsoid((0.05, 0.14, 0.215), (0.03, 0.05, 0.018))(np.stack([x, y, z], 1)), 0.04 - y))
            elif coat == "hen":
                paint.lay("f0d3aa", z + 0.02 - np.clip(y, 0, 0.2) * 0.35)
                scale = (noise(points * vec(1.2, 0.8, 1.2), 0.02, 9) - 0.6) * -0.03
                paint.lay("8f6242", np.maximum.reduce([scale, y - 0.11, 0.0 - z]))
                paint.lay("8f6242", np.maximum(0.216 - z, 0.09 - y))
                paint.lay("8f6242", np.maximum(np.abs(z - 0.194 - (y - 0.17) * 0.1) - 0.0055, paint.near["head"] - 0.004))
                paint.lay("f7e2c2", np.maximum(np.abs(z - 0.211 - (y - 0.17) * 0.05) - 0.0045, paint.near["head"] - 0.004))
            paint.lay({"drake": "fbf8f4", "hen": "a87850", "white": "f3f0ec"}[coat], paint.near["tail"] - 0.004)
            paint.lay({"drake": "f5c23c", "hen": "e8974c", "white": "f9ad35"}[coat], paint.near["beak"] - 0.0025)
            paint.lay("5a4632", np.maximum(paint.near["beak"] - 0.003, np.hypot(y - 0.238, z - 0.178) - 0.0034))
            if coat == "white":
                paint.lay("fbc4b4", ellipsoid((0.055, 0.186, 0.166), (0.02, 0.0135, 0.008))(np.stack([x, y, z], 1)))
            self.lay_eye(paint, {"drake": "5fa58c", "hen": "9a6a44", "white": "5a8fc0"}[coat])
            return paint.rgb
        return run

    def paint_wing(self, coat):
        return {"drake": self.wing_paint("b5a79f", "8a7c80", "4a6fd0", None, 0.002),
                "hen": self.wing_paint("b98556", "8f6242", "4a6fd0", None, 0.002),
                "white": self.wing_paint("fffdf8", "ece8e6", None, None, 0.002)}[coat]


def build_bird(name, bird):
    body = Body(bird.parts())
    obj = build_mesh(name, body, *bird.bounds, bird.cell, bird.triangles)
    unwrap(obj, 0.012, (0, 0, 0.7, 1))
    points = positions(obj)
    obj.data.normals_split_custom_set_from_vertices(body.gradient(points).tolist())
    near = body.distances(points)
    along = points[:, 1] * 0.6 + points[:, 2] * 0.8
    start, end = (vec(*bird.neck_path[0]), vec(*bird.head_at))
    line = (end - start) / np.linalg.norm(end - start)
    share = smooth(0.0, 0.8, (points - start) @ line / np.linalg.norm(end - start))
    # Decimation leaves the vertices a little off the leg, so ask which part is nearest.
    is_leg = np.zeros(len(points), dtype=bool)
    if not bird.swims:
        others = np.minimum.reduce([near[part] for part in ("body", "breast", "rump", "tail", "thigh")])
        is_leg = (near["leg"] < others) & (points[:, 2] < bird.hip_at[2] + 0.004)
    set_second_uv(obj, np.stack([np.where(is_leg, -1.0, 0.0), np.where(is_leg, 0, share)], axis=1))

    wing = bird.wing()
    x, y, z = bird.shoulder_at
    low = (x - bird.wing_chord * 0.25, y - bird.wing_chord * 0.75, z - 0.04)
    high = (x + bird.wing_span + 0.01, y + bird.wing_chord * 0.65, z + 0.02)
    right = build_mesh(name + "_wing", wing, low, high, 0.0032, bird.wing_triangles, False)
    unwrap(right, 0.02, (0.7, 0, 1, 1), 80)
    wing_points = positions(right)
    normals = wing.gradient(wing_points)
    sheets = bake(obj, body, [bird.paint(coat) for coat in bird.coats], bird.size)
    cut = round(bird.size * 0.7)
    for sheet, wings in zip(sheets, bake(right, wing, [bird.paint_wing(coat) for coat in bird.coats], bird.size)):
        sheet[:, cut:] = wings[:, cut:]
    save_picture(MODELS / f"{name}.png", np.concatenate(sheets, axis=1))
    # A thin plate looks flat with its true edge normals, so both faces keep a calm one.
    normals[:, :2] *= 0.4
    normals /= np.linalg.norm(normals, axis=1, keepdims=True)
    right.data.normals_split_custom_set_from_vertices(normals.tolist())
    span = np.clip((wing_points[:, 0] - x) / bird.wing_span, 0.001, 1)
    set_second_uv(right, np.stack([span, np.zeros_like(span)], axis=1))
    left = right.copy()
    left.data = right.data.copy()
    bpy.context.collection.objects.link(left)
    mirrored = wing_points * vec(-1, 1, 1)
    left.data.vertices.foreach_set("co", mirrored.ravel())
    left.data.flip_normals()
    left.data.normals_split_custom_set_from_vertices((normals * vec(-1, 1, 1)).tolist())
    whole = join([obj, right, left], name)
    whole.data.materials.append(bpy.data.materials.new("Coat"))
    # The joints that the shader turns the wings, head, and legs about, as Godot sees them.
    for key, (x, y, z) in {"shoulder": bird.shoulder_at, "neck": bird.neck_path[0], "hip": bird.hip_at}.items():
        whole[key] = [x, z, -y]
    # The flank as it came out, a little fuller than the drawn body where parts melted together.
    middle = np.abs(points[:, 1] - bird.body_at[1]) < bird.body_radii[1] * 0.35
    top = points[middle, 2].max()
    low = bird.body_at[2] - bird.body_radii[2]
    whole["flank_center"] = [0.0, float(top + low) / 2, -bird.body_at[1]]
    whole["flank_radii"] = [float(points[middle, 0].max()), float(top - low) / 2 * 1.04, bird.body_radii[1] * 1.12]
    whole["leg_length"], whole["coats"] = bird.leg_length + bird.leg_radius, len(bird.coats)
    export(name, [whole])


# --- Fish ---------------------------------------------------------------------


class Fish:
    triangles, cell, size = 1500, 0.0055, 512

    def side_fins(self):
        """Weights for the fins that paddle: 0 at the root, 1 at the tip."""
        return lambda points, near: np.where(near["paddle"] < 0.001, np.clip((np.abs(points[:, 0]) - self.paddle_root) / self.paddle_reach, 0, 1), 0)

    def lay_eye(self, paint, white, iris):
        x, y, z = side_of(paint.p)
        ex, ey, ez = self.eye_at
        r = self.eye_size
        near = np.maximum(paint.near["eye"] - 0.003, 0) * 12
        away = np.hypot(y - ey, z - ez)
        paint.lay(white, away - r + near, 0.0012).lay(iris, away - r * 0.8 + near, 0.0012).lay("2a2434", away - r * 0.62 + near, 0.0012)
        paint.lay("ffffff", np.hypot(y - ey - r * 0.2, z - ez - r * 0.24) - r * 0.25 + near, 0.001)

    def rays(self, paint, root, code, count, far, near_part="fin"):
        """Lines that fan out over a fin from its root."""
        y, z = paint.p[:, 1] - root[0], paint.p[:, 2] - root[1]
        angle = np.arctan2(z, y)
        away = np.hypot(y, z)
        step = math.pi / count
        line = np.abs((angle + 10) % step - step / 2) * away - 0.0016
        paint.lay(code, np.maximum.reduce([line, paint.near[near_part] - 0.0015, 0.004 - paint.near["trunk"], away - far]))


class Koi(Fish):
    """0.72 m long, broad across the back, seen mostly from above."""

    eye_at, eye_size = (0.052, 0.272, 0.022), 0.0195
    paddle_root, paddle_reach = 0.05, 0.12
    bounds = ((-0.21, -0.42, -0.16), (0.21, 0.37, 0.18))
    coats = ["kohaku", "sanke", "gold", "ink"]
    triangles, cell, size = 2400, 0.0055, 640

    def body(self):
        path = [(0, 0.315, 0.0), (0, 0.24, 0.005), (0, 0.12, 0.008), (0, -0.02, 0.006), (0, -0.15, 0.004), (0, -0.235, 0.004)]
        trunk = squashed(chain([np.array(p) / vec(0.84, 1, 1) for p in path], [0.034, 0.068, 0.09, 0.083, 0.05, 0.03]), (0.84, 1, 1))
        tail = [(0.03, 0.0), (0.0, 0.03), (-0.07, 0.075), (-0.155, 0.125), (-0.175, 0.105), (-0.14, 0.045), (-0.118, 0.0), (-0.14, -0.045), (-0.175, -0.105), (-0.155, -0.125), (-0.07, -0.075), (0.0, -0.03)]
        back = [(0.10, -0.02), (0.075, 0.03), (0.035, 0.066), (-0.02, 0.06), (-0.08, 0.042), (-0.135, 0.03), (-0.13, -0.02)]
        belly = [(0.035, 0.015), (0.01, -0.03), (-0.035, -0.06), (-0.062, -0.052), (-0.045, 0.015)]
        paddle = [(-0.02, 0.022), (0.03, 0.042), (0.085, 0.046), (0.128, 0.016), (0.122, -0.026), (0.075, -0.045), (0.02, -0.03), (-0.02, -0.016)]
        small = [(c * 0.62, d * 0.62) for c, d in paddle]
        parts = [
            Part("trunk", trunk, "", 0.02), Part("trunk", ellipsoid((0, 0.292, -0.006), (0.047, 0.05, 0.038)), "", 0.03),
            Part("fin", plate((0, -0.23, 0.004), (0, 1, 0), (0, 0, 1), tail, 0.011, 0.0042), "", 0.022),
            Part("fin", plate((0, 0.08, 0.088), (0, 1, 0), (0, 0, 1), back, 0.0095, 0.0042), "", 0.018),
            Part("fin", plate((0, -0.145, -0.045), (0, 1, 0), (0, 0, 1), belly, 0.0085, 0.0042), "", 0.014),
        ]
        parts += both("paddle", plate((0.052, 0.185, -0.038), (0.9, -0.38, -0.22), (0.35, 0.9, 0), paddle, 0.0085, 0.0042), "", 0.014)
        parts += both("paddle", plate((0.04, -0.01, -0.066), (0.85, -0.4, -0.35), (0.4, 0.9, 0), small, 0.0075, 0.004), "", 0.012)
        parts += both("barbel", chain([(0.026, 0.325, -0.018), (0.043, 0.338, -0.035), (0.05, 0.325, -0.052)], [0.006, 0.0045, 0.0035]), "", 0.008)
        parts += both("eye", ellipsoid(self.eye_at, (0.0115, 0.0185, 0.0185)), "", 0.004)
        return Body(parts)

    def paint(self, coat):
        def run(points, normals, body):
            base, fin, ray = {"kohaku": ("fffaf3", "fff1ea", "f3cfc4"), "sanke": ("fffaf3", "f6f1ee", "cfc7c9"),
                              "gold": ("ffb52e", "ffd877", "f29a1e"), "ink": ("34344a", "6d6f8c", "4a4b66")}[coat]
            paint = Paint(points, normals, body, base)
            points = paint.p
            x, y, z = side_of(points)
            wobble = noise(points, 0.055, 12)
            flat = points * vec(1, 1, 0.45)
            if coat in ("kohaku", "sanke"):
                # Red saddles along the back, as islands that never reach the belly.
                centers = [(0.0, 0.245, 0.05, 0.052), (0.02, 0.11, 0.075, 0.074), (-0.02, -0.06, 0.07, 0.066), (0.005, -0.185, 0.05, 0.036)]
                red = np.min([np.hypot((points[:, 0] - cx) * 0.95, points[:, 1] - cy) - r for cx, cy, _, r in centers], axis=0)
                red = np.maximum(red + (wobble - 0.5) * 0.05, -0.012 - z + (wobble - 0.5) * 0.05)
                paint.lay("f0502f", red)
                if coat == "sanke":
                    paint.lay("35323f", np.maximum((0.68 - noise(flat, 0.05, 21)) * 0.07, -0.005 - z))
            elif coat == "gold":
                paint.lay("fff0b8", z + 0.035 + (wobble - 0.5) * 0.02)
                paint.lay("ff9a1f", np.maximum(0.055 - z, y - 0.22))
            else:
                paint.lay("fffaf3", np.maximum((0.53 - noise(flat, 0.09, 14)) * 0.12, y - 0.4))
                paint.lay("fffaf3", z + 0.045)
            # A net of scales on the back, only a shade darker.
            fins = np.minimum(paint.near["fin"], paint.near["paddle"])
            paint.lay(fin, np.maximum(fins - 0.0015, 0.004 - paint.near["trunk"]))
            self.rays(paint, (-0.21, 0.004), ray, 34, 0.2)
            self.rays(paint, (0.14, 0.0), ray, 26, 0.32)
            right = np.stack([x, y, z], 1)
            paint.lay(ray, np.maximum.reduce([np.abs((np.arctan2(y - 0.2, x - 0.03) + 10) % 0.2 - 0.1) * np.hypot(y - 0.2, x - 0.03) - 0.0015, paint.near["paddle"] - 0.0015, 0.006 - paint.near["trunk"], 0.1 - y]))
            gill = np.maximum(np.abs(np.hypot((y - 0.255) * 1.0, z + 0.005) - 0.062) - 0.0018, y - 0.225)
            paint.lay({"ink": "24243a", "gold": "e88a14"}.get(coat, "e8b9ac"), np.maximum(gill, np.abs(z) - 0.045))
            paint.lay("f7a99b" if coat != "ink" else "7d6f86", ellipsoid((0.0, 0.352, -0.012), (0.026, 0.02, 0.006))(points))
            if coat != "ink":
                paint.lay("ffb9a4", ellipsoid((0.052, 0.262, -0.014), (0.02, 0.016, 0.008))(right))
            self.lay_eye(paint, "fff3d8", "e0a045" if coat != "ink" else "c8b46a")
            return paint.rgb
        return run


class Darter(Fish):
    """0.26 m long: a quick, slim fish for schools."""

    eye_at, eye_size = (0.0195, 0.083, 0.009), 0.0135
    paddle_root, paddle_reach = 0.016, 0.045
    bounds = ((-0.075, -0.155, -0.065), (0.075, 0.13, 0.07))
    coats = ["azure", "mint", "rose"]
    triangles, cell, size = 760, 0.0028, 512

    def body(self):
        path = [(0, 0.105, 0.0), (0, 0.07, 0.001), (0, 0.02, 0.001), (0, -0.04, 0.001), (0, -0.085, 0.001)]
        trunk = squashed(chain([np.array(p) / vec(0.62, 1, 1) for p in path], [0.0155, 0.031, 0.037, 0.024, 0.0125]), (0.62, 1, 1))
        tail = [(0.015, 0.0), (0.0, 0.012), (-0.03, 0.034), (-0.062, 0.05), (-0.058, 0.03), (-0.038, 0.0), (-0.058, -0.03), (-0.062, -0.05), (-0.03, -0.034), (0.0, -0.012)]
        back = [(0.035, -0.008), (0.018, 0.018), (-0.008, 0.028), (-0.025, 0.015), (-0.04, -0.008)]
        paddle = [(-0.006, 0.008), (0.02, 0.013), (0.046, 0.006), (0.044, -0.008), (0.016, -0.012), (-0.006, -0.008)]
        parts = [
            Part("trunk", trunk, "", 0.01),
            Part("fin", plate((0, -0.085, 0.001), (0, 1, 0), (0, 0, 1), tail, 0.0048, 0.0024), "", 0.009),
            Part("fin", plate((0, 0.015, 0.036), (0, 1, 0), (0, 0, 1), back, 0.0045, 0.0024), "", 0.008),
            Part("fin", plate((0, -0.02, -0.031), (0, 1, 0), (0, 0, -1), back, 0.0045, 0.0024), "", 0.008),
        ]
        parts += both("paddle", plate((0.018, 0.055, -0.012), (0.8, -0.5, -0.35), (0.4, 0.8, 0.2), paddle, 0.0042, 0.0022), "", 0.006)
        parts += both("eye", ellipsoid(self.eye_at, (0.006, 0.0125, 0.0125)), "", 0.002)
        return Body(parts)

    def paint(self, coat):
        def run(points, normals, body):
            top, line, belly, fin = {"azure": ("2f7fe6", "7df0ff", "f4fbff", "ffd04a"), "mint": ("23a89c", "c4ffd6", "f6fff4", "ff9d5c"),
                                     "rose": ("e8628c", "ffd3e0", "fff7f4", "b48cff")}[coat]
            paint = Paint(points, normals, body, top)
            x, y, z = side_of(points)
            paint.lay(belly, z + 0.008 - y * 0.03).lay(line, np.abs(z + 0.001 - y * 0.03) - 0.0068)
            fins = np.minimum(paint.near["fin"], paint.near["paddle"])
            # Where fin and body melt together, the nearer one gives the colour, with a clean edge.
            paint.lay(fin, fins - paint.near["trunk"], 0.0004)
            self.lay_eye(paint, "ffffff", "ffffff")
            return paint.rgb
        return run


class Discus(Fish):
    """0.40 m long: a tall, round sea fish with a small mouth."""

    eye_at, eye_size = (0.0405, 0.112, 0.022), 0.0215
    paddle_root, paddle_reach = 0.03, 0.07
    bounds = ((-0.115, -0.235, -0.2), (0.115, 0.215, 0.21))
    coats = ["lemon", "clown", "violet"]
    triangles, cell, size = 1500, 0.0045, 512

    def body(self):
        path = [(0, 0.158, -0.012), (0, 0.10, 0.0), (0, 0.02, 0.002), (0, -0.06, 0.002), (0, -0.125, 0.0)]
        trunk = squashed(chain([np.array(p) / vec(0.44, 1, 1.12) for p in path], [0.026, 0.082, 0.112, 0.082, 0.028]), (0.44, 1, 1.12))
        tail = [(0.025, 0.0), (0.0, 0.025), (-0.045, 0.055), (-0.085, 0.066), (-0.082, 0.03), (-0.074, 0.0), (-0.082, -0.03), (-0.085, -0.066), (-0.045, -0.055), (0.0, -0.025)]
        back = [(0.085, -0.035), (0.05, 0.02), (-0.01, 0.05), (-0.075, 0.072), (-0.125, 0.062), (-0.108, 0.02), (-0.07, -0.045)]
        paddle = [(-0.01, 0.014), (0.03, 0.024), (0.072, 0.016), (0.074, -0.012), (0.03, -0.022), (-0.01, -0.012)]
        parts = [
            Part("trunk", trunk, "", 0.012), Part("trunk", chain([(0, 0.14, -0.012), (0, 0.184, -0.014)], [0.028, 0.0155]), "", 0.02),
            Part("fin", plate((0, -0.125, 0.0), (0, 1, 0), (0, 0, 1), tail, 0.008, 0.0036), "", 0.014),
            Part("fin", plate((0, 0.0, 0.115), (0, 1, 0), (0, 0, 1), back, 0.0085, 0.0036), "", 0.014),
            Part("fin", plate((0, -0.005, -0.112), (0, 1, 0), (0, 0, -1), back, 0.0085, 0.0036), "", 0.014),
        ]
        parts += both("paddle", plate((0.036, 0.05, -0.022), (0.75, -0.6, -0.15), (0.2, 0.3, 0.9), paddle, 0.0065, 0.0034), "", 0.01)
        parts += both("eye", ellipsoid(self.eye_at, (0.009, 0.02, 0.02)), "", 0.003)
        return Body(parts)

    def paint(self, coat):
        def run(points, normals, body):
            base, band, edge, fin = {"lemon": ("ffd634", "fffbe8", "3f4a7a", "ffb21f"), "clown": ("ff8a34", "fffaf2", "45333f", "ffa14d"),
                                     "violet": ("6a5be0", "ffd84d", "33296e", "8f86ff")}[coat]
            paint = Paint(points, normals, body, base)
            points = paint.p
            x, y, z = side_of(points)
            fins = np.minimum(paint.near["fin"], paint.near["paddle"])
            on_fin = np.maximum(fins - 0.0014, 0.003 - paint.near["trunk"])
            paint.lay(fin, on_fin)
            self.rays(paint, (0.09, 0.0), {"lemon": "f29a12", "clown": "ec7426", "violet": "6f64ee"}[coat], 40, 0.4)
            for place, width in ((0.068, 0.017), (-0.035, 0.021), (-0.118, 0.010)):
                stripe = np.abs(y - place + z * z * 1.3) - width
                if coat == "violet" and place > 0:
                    continue
                paint.lay(edge, stripe - 0.0055).lay(band, stripe)
            if coat == "violet":
                paint.lay(band, np.maximum(paint.near["fin"] - 0.0014, y + 0.12))
            paint.lay(edge if coat == "clown" else band, np.maximum(on_fin, np.minimum(np.abs(z) * -1 + 0.171, y + 0.196)))
            paint.lay("ff9f94" if coat != "violet" else "ffb7d0", ellipsoid((0, 0.198, -0.014), (0.02, 0.012, 0.0065))(points))
            paint.lay("ff9c84" if coat != "violet" else "ff9ed0", ellipsoid((0.036, 0.122, -0.012), (0.018, 0.0135, 0.0075))(np.stack([x, y, z], 1)))
            self.lay_eye(paint, "ffffff", "ffffff")
            return paint.rgb
        return run


def build_fish(name, fish):
    body = fish.body()
    obj = build_mesh(name, body, *fish.bounds, fish.cell, fish.triangles)
    unwrap(obj, 0.012)
    points = positions(obj)
    obj.data.normals_split_custom_set_from_vertices(body.gradient(points).tolist())
    share = fish.side_fins()(points, body.distances(points))
    save_picture(MODELS / f"{name}.png", np.concatenate(bake(obj, body, [fish.paint(coat) for coat in fish.coats], fish.size), axis=1))
    set_second_uv(obj, np.stack([share, np.zeros_like(share)], axis=1))
    obj.data.materials.append(bpy.data.materials.new("Coat"))
    obj["coats"], obj["body_length"] = len(fish.coats), float(np.ptp(points[:, 1]))
    export(name, [obj])


# --- Export -------------------------------------------------------------------


def export(name, objects, with_skin=False):
    bpy.ops.object.select_all(action="DESELECT")
    for obj in objects:
        obj.select_set(True)
    bpy.ops.export_scene.gltf(
        filepath=str(MODELS / f"{name}.glb"), export_format="GLB", use_selection=True,
        export_animations=False, export_skins=with_skin, export_materials="EXPORT", export_image_format="NONE",
        export_extras=True,
    )
    print("MODEL", name, [sum(len(p.vertices) - 2 for p in o.data.polygons) for o in objects if o.type == "MESH"], flush=True)


SPECIES = {
    "cat": (build_pet, Cat), "dog": (build_pet, Dog), "rabbit": (build_pet, Rabbit),
    "sparrow": (build_bird, Sparrow), "bluebird": (build_bird, Bluebird), "dove": (build_bird, Dove),
    "gull": (build_bird, Gull), "duck": (build_bird, Duck),
    "koi": (build_fish, Koi), "darter": (build_fish, Darter), "discus": (build_fish, Discus),
}


def main():
    MODELS.mkdir(parents=True, exist_ok=True)
    chosen = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else [*SPECIES, "faces"]
    for name in chosen:
        for obj in list(bpy.data.objects):
            bpy.data.objects.remove(obj)
        for material in list(bpy.data.materials):
            bpy.data.materials.remove(material)
        if name == "faces":
            build_faces()
        else:
            build, species = SPECIES[name]
            build(name, species())


if __name__ == "__main__":
    main()
