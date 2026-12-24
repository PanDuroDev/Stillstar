"""Faces and paint of the characters on the same body: the head of the player character with other features and other colors.

Usage: python tools/characters/restyle.py <name> [--face], a key of LOOKS; --face paints nothing
Reads the cached VRM and writes .asset_cache/character/<name>_face.json and the textures in
assets/characters/<name>/textures. tools/build_restyle.gd puts them together, and
tools/build_face_shapes.gd exchanges only the face. "anime_girl" is the player character, whose
features stay as they are; she takes only the expressions, so use --face for her.

The face keeps its triangles. A smooth field moves them, the same for skin, lids, lashes, and
eyes, so that nothing comes apart; the expressions of the original move with it.
"""

import json
import os
import struct
import sys

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..")
CACHE = os.path.join(ROOT, ".asset_cache", "character")
SOURCE = os.path.join(CACHE, "VRM1_Constraint_Twist_Sample.vrm")
FROM = os.path.join(ROOT, "assets", "characters", "anime_girl", "textures")
NAME = sys.argv[1] if len(sys.argv) > 1 else "maren"
TO = os.path.join(ROOT, "assets", "characters", NAME, "textures")

LOOKS = {
    "maren": {
        "hair": [(0.0, "0f4f66"), (0.35, "177a8c"), (0.7, "2ba7ae"), (1.0, "7fe0d6")],
        "tips": [(0, "d9452f"), (0.5, "ff7448"), (1.0, "ffa36e")], "brow": "12586b",
        "iris": [(0, "5a1f10"), (0.30, "a8481a"), (0.55, "f09a24"), (0.80, "ffd451"), (1, "fff2a0")],
        "glint": "fff6b8", "lid": "4a1420", "ring": "4a1a14", "rim": "c0561c", "pupil": "2a0c14",
        "lash": [(0, "101a30"), (0.5, "1b3450"), (1, "3f6f86")], "blush": 52, "freckles": True,
        # The calm face is not blank: a small smile, stronger on her left.
        "calm": {"MTH_Fun": 0.55, "MTH_Up": 0.3}, "tilt": 6.5,
    },
    "vesk": {
        "hair": [(0.0, "17151d"), (0.35, "2a2631"), (0.7, "453f4e"), (1.0, "857c90")],
        "tips": [(0, "8a0f24"), (0.5, "d8243c"), (1.0, "ff5a55")], "brow": "1d1a24",
        "iris": [(0, "3a0610"), (0.30, "8a1020"), (0.55, "e02a30"), (0.80, "ff6a50"), (1, "ffb090")],
        "glint": "ffd0b0", "lid": "2a0410", "ring": "30060e", "rim": "a01828", "pupil": "180408",
        "lash": [(0, "120e16"), (0.5, "2a2030"), (1, "5a4658")], "blush": 0, "freckles": False,
        "calm": {"ALL_Angry": 0.5}, "tilt": 9.0,
    },
    "noct": {
        "hair": [(0.0, "8b8199"), (0.35, "b3a9bd"), (0.7, "d6cddb"), (1.0, "fbf6fb")],
        "tips": [(0, "5a2bb0"), (0.5, "8f52f0"), (1.0, "c79aff")], "brow": "6d6280",
        "iris": [(0, "24104a"), (0.30, "5a28b0"), (0.55, "9d5cff"), (0.80, "cfa0ff"), (1, "f2e0ff")],
        "glint": "f4e6ff", "lid": "180a34", "ring": "1c0c3c", "rim": "6a34c8", "pupil": "10061e",
        "lash": [(0, "14101f"), (0.5, "2c2340"), (1, "5f5278")], "blush": 0, "freckles": False,
        "calm": {"ALL_Angry": 0.65, "EYE_Close": 0.12}, "tilt": 9.0,
    },
}


def masked(hair, tips, brow, calm):
    """An enemy whose eyes are hidden: only hair, brows, and mouth count."""
    return {**LOOKS["vesk"], "hair": list(zip((0.0, 0.35, 0.7, 1.0), hair)), "tips": list(zip((0, 0.5, 1.0), tips)), "brow": brow, "calm": calm}


ANGRY = {"ALL_Angry": 0.5}
LOOKS.update({
    "sovra": masked(("8f8a96", "c4bdc6", "ece6ea", "ffffff"), ("a87418", "e2b04a", "ffe08a"), "8a8490", {}),
    "rook": masked(("20160f", "3b2a1e", "5c4431", "94765a"), ("b8560a", "ff9a2e", "ffc878"), "2a1d14", ANGRY),
    "thorn": masked(("10221a", "1e3c2c", "34604a", "6a9c7e"), ("a88a12", "e6c83c", "fff09a"), "16281e", ANGRY),
    "cinder": masked(("7a2408", "b83e10", "ee6a24", "ffb070"), ("ffb02e", "ffd45e", "fff0a8"), "7a2a0c", ANGRY),
    "mirage": masked(("3c6a8c", "6a9ec0", "a4d0e8", "eafaff"), ("10202e", "1c3448", "345a78"), "3a6684", {}),
    "wisp": masked(("8a2458", "c8407e", "f07cae", "ffc8de"), ("f0e4ee", "fff4fa", "ffffff"), "8a2a5a", {"MTH_Fun": 0.8, "MTH_Up": 0.4}),
})
LOOKS["anime_girl"] = {"calm": {}, "tilt": 0.0, "plain": True}
LOOK = LOOKS[NAME]

# Expression of the game -> the morphs of the original that make it.
SHAPES = {
    "Blink": {"EYE_Close": 1.0},
    "Smile": {"ALL_Fun": 1.0},
    "Angry": {"ALL_Angry": 1.0},
    "Surprise": {"ALL_Surprised": 1.0},
    "Sad": {"ALL_Sorrow": 1.0},
    "Joy": {"ALL_Joy": 1.0},
    "MouthA": {"MTH_A": 1.0},
    "MouthI": {"MTH_I": 1.0},
    "MouthU": {"MTH_U": 1.0},
    "MouthE": {"MTH_E": 1.0},
    "MouthO": {"MTH_O": 1.0},
}
# These begin at the calm face, because they are laid over it.
FROM_CALM = ("Blink", "MouthA", "MouthI", "MouthU", "MouthE", "MouthO")
CALM = LOOK["calm"]

EYE = np.array([0.0465, 1.4465])
TILT = np.radians(LOOK["tilt"])
EYE_WIDE, EYE_HIGH = 1.05, 1.10


class Model:
    def __init__(self, path):
        with open(path, "rb") as file:
            data = file.read()
        size = struct.unpack("<I", data[12:16])[0]
        self.json = json.loads(data[20:20 + size])
        self.bytes = data[28 + size:]

    def read(self, index):
        item = self.json["accessors"][index]
        parts = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4}[item["type"]]
        kind = np.dtype({5126: "<f4", 5125: "<u4", 5123: "<u2", 5121: "u1"}[item["componentType"]])
        out = np.zeros((item["count"], parts), kind)
        if "bufferView" in item:
            view = self.json["bufferViews"][item["bufferView"]]
            start = view.get("byteOffset", 0) + item.get("byteOffset", 0)
            step = view.get("byteStride", 0) or parts * kind.itemsize
            for row in range(item["count"]):
                out[row] = np.frombuffer(self.bytes, kind, parts, start + step * row)
        if "sparse" in item:
            some = item["sparse"]
            views = self.json["bufferViews"]
            at, values = some["indices"], some["values"]
            where = np.frombuffer(self.bytes, {5123: "<u2", 5125: "<u4", 5121: "u1"}[at["componentType"]], some["count"],
                                  views[at["bufferView"]].get("byteOffset", 0) + at.get("byteOffset", 0))
            out[where] = np.frombuffer(self.bytes, kind, some["count"] * parts,
                                       views[values["bufferView"]].get("byteOffset", 0) + values.get("byteOffset", 0)).reshape(-1, parts)
        return out


def ease(a, b, x):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def features(points):
    """The field that gives the face its new features."""
    p = points.astype(float).copy()
    if LOOK.get("plain"):
        return p
    side = np.where(p[:, 0] < 0, -1.0, 1.0)
    x, y, z = np.abs(p[:, 0]), p[:, 1].copy(), p[:, 2]
    # Eyes: larger, with the outer corners up. The field is flat over the eye and fades around it.
    dx, dy = x - EYE[0], y - EYE[1]
    near = np.exp(-(((dx / 0.034) ** 2 + (dy / 0.030) ** 2) ** 2)) * ease(0.005, 0.022, x)
    turned = np.column_stack((np.cos(TILT) * dx * EYE_WIDE - np.sin(TILT) * dy * EYE_HIGH,
                              np.sin(TILT) * dx * EYE_WIDE + np.cos(TILT) * dy * EYE_HIGH))
    x = x + near * (turned[:, 0] - dx)
    y = y + near * (turned[:, 1] - dy)
    # A shorter chin and narrower jaw under fuller cheeks.
    front = ease(-0.01, 0.035, z)
    low = ease(1.405, 1.355, points[:, 1])
    y += 0.0035 * low * front
    x *= 1 - 0.05 * low * front
    x *= 1 + 0.018 * np.exp(-(((points[:, 1] - 1.415) / 0.018) ** 2)) * front
    p[:, 0], p[:, 1] = x * side, y
    return p


def lashes(points):
    """A stronger upper lash line, thickest at the outer corner."""
    p = points.copy()
    x = np.abs(p[:, 0])
    upper = ease(EYE[1] - 0.002, EYE[1] + 0.010, p[:, 1])
    p[:, 1] += upper * (0.0004 + 0.0022 * ease(0.040, 0.066, x)) * (p[:, 1] > np.interp(x, [0.026, 0.046, 0.067], [1.452, 1.462, 1.452]))
    return p


def brows(points):
    """Thicker, lower at the nose, and one of them raised."""
    p = points.copy()
    for left in (True, False):
        mine = (p[:, 0] > 0) == left
        q = p[mine]
        x = np.abs(q[:, 0])
        arc = np.polyval(np.polyfit(x, q[:, 1], 2), x)
        along = (x - x.min()) / np.ptp(x)
        thick = 2.0 - 0.9 * along
        q[:, 1] = arc + (q[:, 1] - arc) * thick + 0.010 * (along - 0.55) - 0.005 * (along - 0.6) ** 2 * 4 - 0.001
        if left:
            q[:, 1] += 0.0035
        q[:, 2] += 0.0012
        p[mine] = q
    return p


def build_face():
    model = Model(SOURCE)
    mesh = next(m for m in model.json["meshes"] if m["name"] == "Face")
    names = [n.replace("Face_Blendshape.Fcl_", "") for n in
             (mesh.get("extras") or mesh["primitives"][0]["extras"])["targetNames"]]
    node = next(n for n in model.json["nodes"] if n.get("mesh") == model.json["meshes"].index(mesh))
    joints = [model.json["nodes"][j]["name"] for j in model.json["skins"][node["skin"]]["joints"]]
    out = []
    for part in mesh["primitives"]:
        name = model.json["materials"][part["material"]]["name"]
        used, faces = np.unique(model.read(part["indices"]).ravel(), return_inverse=True)
        get = lambda key: model.read(part["attributes"][key])[used]
        base, normals = get("POSITION").astype(float), get("NORMAL")
        moves = lambda recipe: sum(share * model.read(part["targets"][names.index(key)]["POSITION"])[used].astype(float)
                                   for key, share in recipe.items())
        uneven = (0.75 + 0.45 * ease(-0.02, 0.02, base[:, 0]))[:, None]
        calm = base + moves(CALM) * uneven
        change = features if LOOK.get("plain") else (lambda p: brows(features(p))) if "FaceBrow" in name else (lambda p: lashes(features(p))) if "Eyeline" in name else features
        shapes = {}
        for shape, recipe in SHAPES.items():
            start = calm if shape in FROM_CALM else base
            shapes[shape] = change(calm) + (features(start + moves(recipe)) - features(calm))
            if shape == "Blink" and "Eyeline" in name:
                shapes[shape] = features(start + moves(recipe))
        out.append({
            "name": name, "points": change(calm).round(6).ravel().tolist(), "normals": normals.round(4).ravel().tolist(),
            "uvs": get("TEXCOORD_0").round(5).ravel().tolist(), "faces": faces.ravel().tolist(),
            "bones": [[joints[b] for b in row] for row in get("JOINTS_0").tolist()], "weights": get("WEIGHTS_0").round(4).tolist(),
            "shapes": {k: v.round(6).ravel().tolist() for k, v in shapes.items()},
        })
        print(name, len(used), {k: round(float(np.abs(v - change(calm)).max()), 4) for k, v in shapes.items()})
    with open(os.path.join(CACHE, NAME + "_face.json"), "w", encoding="utf-8") as file:
        json.dump(out, file)


# --- Paint --------------------------------------------------------------------------------------


def color(text):
    return np.array([int(text[i:i + 2], 16) for i in (0, 2, 4)], float)


def ramp(values, stops):
    """Colors along stops of (value, hex)."""
    at = [s[0] for s in stops]
    return np.stack([np.interp(values, at, [color(s[1])[c] for s in stops]) for c in range(3)], -1)


def save(array, name):
    Image.fromarray(np.clip(array, 0, 255).astype(np.uint8)).save(os.path.join(TO, name + ".png"))


def light(name):
    """The painted light and dark of a texture, from 0 to 1."""
    tone = np.asarray(Image.open(os.path.join(FROM, name + ".png")).convert("L"), float)
    low, high = np.percentile(tone, (0.5, 99.5))
    return np.clip((tone - low) / max(high - low, 1), 0, 1)


def paint_hair():
    stops = LOOK["hair"]
    tone = light("Hair_00")
    h, w = tone.shape
    base = ramp(tone, stops)
    # Ends in another color, with an edge like brush strokes. Down the texture is down the strand.
    u, v = np.meshgrid(np.arange(w) / w, np.arange(h) / h)
    edge = 0.875 + 0.035 * np.abs(((u * 9) % 1) * 2 - 1) + 0.02 * np.sin(u * 2 * np.pi * 4)
    tips = ramp(tone * 0.6 + (v - 0.85) * 2.6, LOOK["tips"])
    share = np.clip((v - edge) / 0.006, 0, 1)[..., None]
    save(base * (1 - share) + tips * share, "Hair")
    save(ramp(light("HairBack_00"), stops[:3]), "HairBack")
    save(np.full((32, 32, 3), color(LOOK["brow"])), "Brow")


def paint_eyes():
    size = 4
    w, h = 1024 * size // 2, 512 * size // 2
    u, v = np.meshgrid((np.arange(w) + 0.5) / w, (np.arange(h) + 0.5) / h)
    center = np.where(u < 0.5, 0.2557, 0.7485)
    x, y = (u - center) / 0.106, (v - 0.510) / 0.243
    r = np.hypot(x, y)
    out = ramp(np.clip((y + 1) / 2, 0, 1), LOOK["iris"])
    soft = lambda a, b, d: np.clip((d - a) / (b - a), 0, 1)[..., None]
    angle = np.arctan2(y, x)
    # Rays from the pupil, a bright crescent below, a shadow from the lid above.
    rays = 0.5 + 0.5 * np.sin(angle * 19 + 1.3 * np.sin(angle * 5))
    out = out * (1 - 0.16 * (rays * (r > 0.45) * (r < 0.86) * (y > -0.2))[..., None])
    glow = np.exp(-(((x / 0.62) ** 2 + ((y - 0.62) / 0.26) ** 2) ** 1.6))[..., None]
    out = out * (1 - 0.65 * glow) + color(LOOK["glint"]) * 0.65 * glow
    lid = 1 - soft(-0.42, -0.30, y - 0.10 * x * x)
    out = out * (1 - 0.50 * lid) + color(LOOK["lid"]) * 0.50 * lid
    ring = soft(0.83, 0.90, r)
    out = out * (1 - ring) + color(LOOK["ring"]) * ring
    pupil = 1 - soft(0.94, 1.02, np.hypot(x / 0.30, (y + 0.02) / 0.36))
    rim = (1 - soft(0.94, 1.02, np.hypot(x / 0.37, (y + 0.02) / 0.43)))
    out = out * (1 - rim) + color(LOOK["rim"]) * rim
    out = out * (1 - pupil) + color(LOOK["pupil"]) * pupil
    for cx, cy, rx, ry in ((-0.36, -0.42, 0.24, 0.21), (0.38, 0.40, 0.11, 0.10)):
        spot = 1 - soft(0.92, 1.04, np.hypot((x - cx) / rx, (y - cy) / ry))
        out = out * (1 - spot) + 255 * spot
    image = Image.fromarray(np.clip(out, 0, 255).astype(np.uint8)).resize((1024, 512), Image.LANCZOS)
    image.save(os.path.join(TO, "Iris.png"))
    lash = np.asarray(Image.open(os.path.join(FROM, "FaceEyeline_00.png")).convert("RGB"), float)
    skin = lash.min(-1) > 150
    tone = np.clip(lash.mean(-1) / 110, 0, 1)
    out = ramp(tone, LOOK["lash"])
    out[skin] = lash[skin]
    save(out, "Eyeline")


def paint_face():
    image = Image.open(os.path.join(FROM, "Face_00.png")).convert("RGB")
    scale = 2
    image = image.resize((1024 * scale, 1024 * scale), Image.LANCZOS)
    at = lambda u, v: (u * 1024 * scale, v * 1024 * scale)
    blush = Image.new("L", image.size, 0)
    draw = ImageDraw.Draw(blush)
    for u in (0.325, 0.675):
        x, y = at(u, 0.655)
        draw.ellipse((x - 130, y - 52, x + 130, y + 52), fill=LOOK["blush"])
    blush = blush.filter(ImageFilter.GaussianBlur(44))
    image.paste(Image.new("RGB", image.size, (255, 140, 120)), mask=blush)
    draw = ImageDraw.Draw(image)
    # Freckles over the nose and cheeks: few, uneven, and the same on every run.
    spots = np.random.default_rng(11)
    for side in (-1, 1) if LOOK["freckles"] else ():
        for k in range(8):
            u = 0.5 + side * (0.060 + 0.026 * k + spots.uniform(-0.008, 0.008))
            x, y = at(u, 0.640 + spots.uniform(-0.016, 0.022))
            r = spots.uniform(2.6, 4.6)
            draw.ellipse((x - r, y - r, x + r, y + r), fill=(222, 150, 118))
    # The mouth line lies on the seam of the lips; it is darker, with corners, and has a lip shade below.
    x0, y0 = at(0.438, 0.7565)
    x1, y1 = at(0.562, 0.7565)
    draw.line((x0, y0, x1, y1), fill=(150, 52, 52), width=7)
    under = Image.new("L", image.size, 0)
    ImageDraw.Draw(under).ellipse((*at(0.468, 0.768), *at(0.532, 0.783)), fill=95)
    image.paste(Image.new("RGB", image.size, (232, 120, 108)), mask=under.filter(ImageFilter.GaussianBlur(7)))
    image.resize((1024, 1024), Image.LANCZOS).save(os.path.join(TO, "Face.png"))


if __name__ == "__main__":
    os.makedirs(TO, exist_ok=True)
    build_face()
    if "--face" not in sys.argv:
        paint_hair()
        paint_eyes()
        paint_face()
