#!/usr/bin/env python3
"""Download and safely install the project's pinned Godot editor add-ons."""

from __future__ import annotations

import argparse
import hashlib
import os
import re
import shutil
import stat
import sys
import tempfile
import urllib.error
import urllib.request
import uuid
import zipfile
from pathlib import Path, PurePosixPath


PROJECT_ROOT = Path(__file__).resolve().parents[1]
ADDONS_DIR = PROJECT_ROOT / "addons"

TERRAIN3D_VERSION = "1.1.0-stable"
TERRAIN3D_URL = (
    "https://github.com/TokisanGames/Terrain3D/releases/download/"
    "v1.1.0-stable/Terrain3D_v1.1.0-stable.zip"
)
TERRAIN3D_SHA256 = (
    "51b78bc758f5759cbc8eaaab14e5cf4e8661717e265fdd760f5abf945f15b243"
)

PHANTOM_CAMERA_VERSION = "0.12.1.1"
PHANTOM_CAMERA_COMMIT = "eca3b05b2124e6936b284b170eacd981b57da414"
PHANTOM_CAMERA_URL = (
    "https://codeload.github.com/ramokz/phantom-camera/zip/"
    + PHANTOM_CAMERA_COMMIT
)
PHANTOM_CAMERA_SHA256 = (
    "d92384b7d40e12e838a132dca2ab7bf462c8ac65cadca00156a8a2ca92c011d4"
)
LIMBOAI_VERSION = "1.9.0"
LIMBOAI_URL = (
    "https://github.com/limbonaut/limboai/releases/download/"
    "v1.9.0/limboai%2Bv1.9.0.gdextension-4.8.zip"
)
LIMBOAI_SHA256 = (
    "c518d61e2d9e4e8a1224eb2f92181af6ad3f4f407948db5b584e9c1cc435da53"
)
PROTON_SCATTER_COMMIT = "7198cc00078ebde61307578137c3f35223c6e438"
PROTON_SCATTER_URL = (
    "https://codeload.github.com/HungryProton/scatter/zip/"
    + PROTON_SCATTER_COMMIT
)


def download_file(url: str, destination: Path) -> None:
    """Download to a sibling temporary file so interrupted downloads are discarded."""
    destination.parent.mkdir(parents=True, exist_ok=True)
    partial_path = destination.with_name(destination.name + ".part")
    request = urllib.request.Request(
        url,
        headers={"User-Agent": "StylizedOpenWorld-AddonSetup/1.0"},
    )

    try:
        print(f"Downloading: {url}")
        with urllib.request.urlopen(request, timeout=90) as response:
            with partial_path.open("wb") as output:
                shutil.copyfileobj(response, output)

        if not partial_path.is_file() or partial_path.stat().st_size == 0:
            raise RuntimeError("The download was empty.")

        partial_path.replace(destination)
    except Exception:
        partial_path.unlink(missing_ok=True)
        raise


def sha256_file(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as source:
        for chunk in iter(lambda: source.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def verify_sha256(path: Path, expected_digest: str) -> str:
    actual_digest = sha256_file(path)
    if actual_digest.lower() != expected_digest.lower():
        raise RuntimeError(
            "Archive SHA-256 mismatch. "
            f"Expected {expected_digest}, received {actual_digest}. "
            "The download was not installed."
        )
    return actual_digest


def safe_extract(archive_path: Path, destination: Path) -> None:
    """Validate every ZIP member before extracting any member."""
    destination_root = destination.resolve()
    validated_members: list[tuple[zipfile.ZipInfo, tuple[str, ...]]] = []
    seen_paths: set[str] = set()

    with zipfile.ZipFile(archive_path) as archive:
        for member in archive.infolist():
            original_name = member.filename
            normalized_name = original_name.replace("\\", "/")

            if (
                not normalized_name
                or "\x00" in normalized_name
                or normalized_name.startswith("/")
                or normalized_name.startswith("//")
                or re.match(r"^[a-zA-Z]:", normalized_name)
            ):
                raise RuntimeError(
                    f"Archive contains an unsafe path: {original_name!r}"
                )

            relative_path = PurePosixPath(normalized_name)
            parts = relative_path.parts
            if not parts or any(part in ("", ".", "..") for part in parts):
                raise RuntimeError(
                    f"Archive contains an unsafe path: {original_name!r}"
                )

            normalized_key = "/".join(parts).rstrip("/")
            if normalized_key in seen_paths:
                raise RuntimeError(
                    f"Archive contains a duplicate path: {original_name!r}"
                )
            seen_paths.add(normalized_key)

            file_mode = (member.external_attr >> 16) & 0xFFFF
            file_type = stat.S_IFMT(file_mode)
            if file_type == stat.S_IFLNK or file_type not in (
                0,
                stat.S_IFREG,
                stat.S_IFDIR,
            ):
                raise RuntimeError(
                    f"Archive contains a link or special file: {original_name!r}"
                )

            target_path = (destination_root / Path(*parts)).resolve()
            if (
                target_path != destination_root
                and destination_root not in target_path.parents
            ):
                raise RuntimeError(
                    f"Archive contains an unsafe path: {original_name!r}"
                )

            validated_members.append((member, parts))

        destination.mkdir(parents=True, exist_ok=True)

        for member, parts in validated_members:
            target_path = (destination / Path(*parts)).resolve()
            if (
                target_path != destination_root
                and destination_root not in target_path.parents
            ):
                raise RuntimeError(
                    f"Extraction target escaped its destination: {member.filename!r}"
                )

            if member.is_dir():
                target_path.mkdir(parents=True, exist_ok=True)
                continue

            target_path.parent.mkdir(parents=True, exist_ok=True)
            with archive.open(member, "r") as source, target_path.open("wb") as output:
                shutil.copyfileobj(source, output)


def find_addon_folder(
    search_root: Path,
    folder_name: str,
    required_files: tuple[str, ...],
) -> Path | None:
    """Find an exact add-on directory name containing all required marker files."""
    for candidate in sorted(search_root.rglob(folder_name)):
        if not candidate.is_dir():
            continue
        if all((candidate / marker).is_file() for marker in required_files):
            return candidate
    return None


def _remove_path(path: Path) -> None:
    if path.is_symlink() or path.is_file():
        path.unlink()
    elif path.is_dir():
        shutil.rmtree(path)


def replace_directory(source: Path, destination: Path) -> None:
    """Stage a complete copy and atomically swap it into place with rollback."""
    if not source.is_dir():
        raise RuntimeError(f"Add-on source directory does not exist: {source}")

    destination.parent.mkdir(parents=True, exist_ok=True)
    stage_parent = Path(
        tempfile.mkdtemp(
            prefix=f".{destination.name}.stage-",
            dir=destination.parent,
        )
    )
    staged_addon = stage_parent / destination.name
    backup_path = destination.parent / (
        f".{destination.name}.backup-{uuid.uuid4().hex}"
    )
    destination_existed = destination.exists() or destination.is_symlink()
    backup_created = False

    try:
        shutil.copytree(source, staged_addon)
        if not staged_addon.is_dir() or not any(staged_addon.iterdir()):
            raise RuntimeError("The staged add-on directory is empty or incomplete.")

        if destination_existed:
            os.replace(destination, backup_path)
            backup_created = True

        try:
            os.replace(staged_addon, destination)
        except OSError:
            if backup_created:
                try:
                    os.replace(backup_path, destination)
                    backup_created = False
                except OSError as restore_error:
                    raise RuntimeError(
                        "Installation failed and the previous add-on could not be "
                        f"restored automatically. Backup retained at {backup_path}: "
                        f"{restore_error}"
                    ) from restore_error
            raise

        if backup_created:
            _remove_path(backup_path)
            backup_created = False
    finally:
        shutil.rmtree(stage_parent, ignore_errors=True)


def patch_terrain3d_godot_48_editor_settings(addon_directory: Path) -> bool:
    """Update renamed Godot 4.8 editor-setting paths in Terrain3D 1.1.0's UI."""
    slider_script = addon_directory / "src" / "double_slider.gd"
    if not slider_script.is_file():
        raise RuntimeError(
            "Terrain3D 1.1.0 is missing src/double_slider.gd; "
            "the Godot 4.8 compatibility check cannot be applied."
        )

    content = slider_script.read_text(encoding="utf-8")
    replacements = {
        "interface/editor/display_scale": "interface/editor/appearance/display_scale",
        "interface/editor/custom_display_scale": "interface/editor/appearance/custom_display_scale",
    }
    changed = False
    for old_path, new_path in replacements.items():
        if old_path in content:
            content = content.replace(old_path, new_path)
            changed = True
        elif new_path not in content:
            raise RuntimeError(
                "Terrain3D double_slider.gd does not contain the expected "
                f"Godot editor setting path: {old_path}"
            )

    if changed:
        slider_script.write_text(content, encoding="utf-8")
    return changed


def install_terrain3d(temp_root: Path) -> None:
    archive_path = temp_root / "terrain3d.zip"
    extract_root = temp_root / "terrain3d"

    download_file(TERRAIN3D_URL, archive_path)
    verify_sha256(archive_path, TERRAIN3D_SHA256)
    safe_extract(archive_path, extract_root)

    addon_source = find_addon_folder(
        extract_root,
        "terrain_3d",
        ("plugin.cfg", "terrain.gdextension", "src/double_slider.gd"),
    )
    if addon_source is None:
        raise RuntimeError(
            "Could not locate Terrain3D's terrain_3d add-on folder "
            "with its plugin, GDExtension, and editor UI scripts."
        )

    compatibility_patch_applied = patch_terrain3d_godot_48_editor_settings(addon_source)
    replace_directory(addon_source, ADDONS_DIR / "terrain_3d")
    if compatibility_patch_applied:
        print(
            "Applied the Godot 4.8 editor-setting path compatibility fix "
            "to Terrain3D's DoubleSlider UI."
        )
    print(f"Installed Terrain3D {TERRAIN3D_VERSION}.")


def install_phantom_camera(temp_root: Path) -> None:
    archive_path = temp_root / "phantom_camera.zip"
    extract_root = temp_root / "phantom_camera"

    download_file(PHANTOM_CAMERA_URL, archive_path)
    verify_sha256(archive_path, PHANTOM_CAMERA_SHA256)
    safe_extract(archive_path, extract_root)

    addon_source = find_addon_folder(
        extract_root,
        "phantom_camera",
        ("plugin.cfg", "plugin.gd", "scripts/phantom_camera/phantom_camera_3d.gd"),
    )
    if addon_source is None:
        raise RuntimeError(
            "Could not locate Phantom Camera's phantom_camera add-on folder "
            "with its plugin and camera scripts."
        )

    replace_directory(addon_source, ADDONS_DIR / "phantom_camera")
    print(f"Installed Phantom Camera {PHANTOM_CAMERA_VERSION}.")


def install_limboai(temp_root: Path) -> None:
    archive_path = temp_root / "limboai.zip"
    extract_root = temp_root / "limboai_release"

    download_file(LIMBOAI_URL, archive_path)
    verify_sha256(archive_path, LIMBOAI_SHA256)
    safe_extract(archive_path, extract_root)

    addon_source = find_addon_folder(
        extract_root,
        "limboai",
        (
            "bin/limboai.gdextension",
            "bin/liblimboai.windows.template_release.x86_64.dll",
            "bin/liblimboai.linux.editor.x86_64.so",
        ),
    )
    if addon_source is None:
        raise RuntimeError(
            "Could not locate LimboAI's limboai add-on folder "
            "with its GDExtension and its Windows and Linux libraries."
        )

    replace_directory(addon_source, ADDONS_DIR / "limboai")
    print(f"Installed LimboAI {LIMBOAI_VERSION}.")


def install_proton_scatter(temp_root: Path) -> None:
    archive_path = temp_root / "proton_scatter.zip"
    extract_root = temp_root / "proton_scatter"

    download_file(PROTON_SCATTER_URL, archive_path)
    safe_extract(archive_path, extract_root)

    addon_source = find_addon_folder(
        extract_root,
        "proton_scatter",
        ("plugin.cfg",),
    )
    if addon_source is None:
        raise RuntimeError(
            "Could not locate ProtonScatter's proton_scatter add-on folder "
            "with its plugin descriptor."
        )

    replace_directory(addon_source, ADDONS_DIR / "proton_scatter")
    print(f"Installed ProtonScatter at commit {PROTON_SCATTER_COMMIT}.")


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description="Install the project's pinned Godot editor add-ons."
    )
    parser.add_argument(
        "--only",
        choices=("all", "terrain3d", "phantom-camera", "limboai", "proton-scatter"),
        default="all",
        help="Install all add-ons or only one selected add-on.",
    )
    return parser.parse_args()


def main() -> int:
    args = parse_args()
    try:
        with tempfile.TemporaryDirectory(
            prefix="stylized-open-world-addons-"
        ) as temp_directory:
            temp_root = Path(temp_directory)

            if args.only in ("all", "terrain3d"):
                install_terrain3d(temp_root)

            if args.only in ("all", "phantom-camera"):
                install_phantom_camera(temp_root)

            if args.only in ("all", "limboai"):
                install_limboai(temp_root)

            if args.only in ("all", "proton-scatter"):
                install_proton_scatter(temp_root)

        print()
        print("Add-on installation completed.")
        print("Terrain3D and Phantom Camera are enabled by project.godot. Review Project > Project Settings > Plugins.")
        print("LimboAI is a native extension without a plugin to enable; restart an open editor to load it.")
        print("ProtonScatter remains optional; enable it only after validating it locally.")
        return 0
    except (OSError, RuntimeError, urllib.error.URLError, zipfile.BadZipFile) as error:
        print(f"Add-on installation failed: {error}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
