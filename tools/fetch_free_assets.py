#!/usr/bin/env python3
"""Download the pinned free art used by the validation world.

Sources:
- Poly Haven (https://polyhaven.com, CC0): terrain textures, bark textures,
  and small vegetation and rock models.
- Quaternius Universal Animation Library, free Standard edition (CC0),
  through a pinned mirror commit: the character animations.
- pixiv's VRM1_Constraint_Twist_Sample avatar (VRM Public License 1.0, which
  allows modification and redistribution), from the VRM specification.

Every Poly Haven file is checked against the MD5 published by the Poly Haven
API, and every mirror file against a pinned SHA-256, before it is written.
Vegetation files go straight into assets/. Terrain and character sources go into
the ignored .asset_cache/ folder; tools/pack_terrain_textures.gd and
tools/build_character_assets.gd turn them into the files that are committed.

Usage:
    python tools/fetch_free_assets.py            # everything
    python tools/fetch_free_assets.py --only terrain
"""

from __future__ import annotations

import argparse
import hashlib
import json
import sys
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
CACHE = ROOT / ".asset_cache"
USER_AGENT = "StylizedOpenWorld-asset-fetch/1.0"
RESOLUTION = "1k"

# Terrain layers: Poly Haven texture id -> map names to cache for packing.
TERRAIN_TEXTURES = ("rocky_terrain_02", "forest_ground_04", "rock_face_03")
TERRAIN_MAPS = {"Diffuse": "jpg", "nor_gl": "jpg", "Rough": "jpg", "Displacement": "png"}

# Bark for the procedural trees.
BARK_TEXTURE = "bark_brown_02"
BARK_MAPS = {"Diffuse": "jpg", "nor_gl": "jpg", "arm": "jpg"}

# Small Poly Haven models used as sparse detail and props.
VEGETATION_MODELS = (
    "grass_medium_02",
    "fern_02",
    "shrub_03",
    "celandine_01",
    "boulder_01",
    "rock_moss_set_01",
)

UAL_COMMIT = "e24c23cf2a1323488a3faa226ea7ea21f644b73e"
UAL_BASE = (
    "https://raw.githubusercontent.com/J-Ponzo/gltf-universal-animation-library/"
    + UAL_COMMIT
    + "/glTF/"
)
VRM_BASE = (
    "https://raw.githubusercontent.com/vrm-c/vrm-specification/"
    "94e82dd346fa6cf0337c4421728640e5252dd38e/samples/VRM1_Constraint_Twist_Sample/vrm/"
)
# URL -> SHA-256.
CHARACTER_FILES = {
    VRM_BASE + "VRM1_Constraint_Twist_Sample.vrm": "12c2b97e95e700783a6a550dc0eee2d7880aeedccef9ae67bc4c5a2f0f2631a2",
    UAL_BASE + "AnimationLibrary_Godot_Standard.gltf": "0ff075c7ad6855c5c2c37a171592ee8f0d6ab2f58259e2be77a9b63dd8027765",
    UAL_BASE + "AnimationLibrary_Godot_Standard.bin": "6e65377d81558333c4093dbb144a48fd19019343d82b1a3a7992a98ec0e0543c",
}


def fetch(url: str) -> bytes:
    request = urllib.request.Request(url, headers={"User-Agent": USER_AGENT})
    with urllib.request.urlopen(request, timeout=120) as response:
        return response.read()


def fetch_json(url: str) -> dict:
    return json.loads(fetch(url).decode("utf-8"))


def write_verified(url: str, destination: Path, md5: str | None) -> None:
    if destination.exists() and md5 and hashlib.md5(destination.read_bytes()).hexdigest() == md5:
        return
    data = fetch(url)
    if md5 is not None and hashlib.md5(data).hexdigest() != md5:
        raise RuntimeError(f"MD5 mismatch for {url}; nothing was written.")
    destination.parent.mkdir(parents=True, exist_ok=True)
    destination.write_bytes(data)
    print(f"  {destination.relative_to(ROOT)} ({len(data) // 1024} KB)")


def fetch_texture_maps(asset_id: str, maps: dict[str, str], target: Path) -> None:
    files = fetch_json(f"https://api.polyhaven.com/files/{asset_id}")
    for map_name, extension in maps.items():
        entry = files[map_name][RESOLUTION][extension]
        suffix = map_name.lower()
        write_verified(entry["url"], target / f"{asset_id}_{suffix}.{extension}", entry["md5"])


def fetch_model(asset_id: str, target: Path) -> None:
    files = fetch_json(f"https://api.polyhaven.com/files/{asset_id}")
    gltf = files["gltf"][RESOLUTION]["gltf"]
    write_verified(gltf["url"], target / f"{asset_id}.gltf", gltf["md5"])
    for relative_path, entry in gltf.get("include", {}).items():
        write_verified(entry["url"], target / relative_path, entry["md5"])


def prepare_cache() -> None:
    # Keep Godot from importing the raw sources.
    CACHE.mkdir(exist_ok=True)
    (CACHE / ".gdignore").touch()


def fetch_terrain() -> None:
    prepare_cache()
    print("Terrain textures (Poly Haven, CC0):")
    for asset_id in TERRAIN_TEXTURES:
        fetch_texture_maps(asset_id, TERRAIN_MAPS, CACHE / "terrain" / asset_id)


def fetch_vegetation() -> None:
    print("Bark texture (Poly Haven, CC0):")
    fetch_texture_maps(BARK_TEXTURE, BARK_MAPS, ROOT / "assets/vegetation/bark" / BARK_TEXTURE)
    print("Vegetation and rock models (Poly Haven, CC0):")
    for asset_id in VEGETATION_MODELS:
        fetch_model(asset_id, ROOT / "assets/vegetation/polyhaven" / asset_id)


def fetch_character() -> None:
    prepare_cache()
    print("Character (pixiv, VRM Public License 1.0) and animations (Quaternius, CC0):")
    for url, sha256 in CHARACTER_FILES.items():
        data = fetch(url)
        if hashlib.sha256(data).hexdigest() != sha256:
            raise RuntimeError(f"SHA-256 mismatch for {url}; nothing was written.")
        destination = CACHE / "character" / url.rsplit("/", 1)[1]
        destination.parent.mkdir(parents=True, exist_ok=True)
        destination.write_bytes(data)
        print(f"  {destination.relative_to(ROOT)} ({len(data) // 1024} KB)")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument(
        "--only", choices=("all", "terrain", "vegetation", "character"), default="all"
    )
    args = parser.parse_args()
    try:
        if args.only in ("all", "terrain"):
            fetch_terrain()
        if args.only in ("all", "vegetation"):
            fetch_vegetation()
        if args.only in ("all", "character"):
            fetch_character()
    except (OSError, RuntimeError, KeyError, ValueError) as error:
        print(f"Asset download failed: {error}", file=sys.stderr)
        return 1
    print("Done.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
