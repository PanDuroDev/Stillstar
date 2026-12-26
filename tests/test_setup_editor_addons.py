from __future__ import annotations

import hashlib
import os
import tempfile
import unittest
import urllib.error
import zipfile
from pathlib import Path
from unittest import mock

from tools import setup_editor_addons as setup


class AddonSetupTests(unittest.TestCase):
    def setUp(self) -> None:
        self.temp_directory = tempfile.TemporaryDirectory()
        self.root = Path(self.temp_directory.name)
        self.addons_dir = self.root / "addons"
        self.addons_dir.mkdir()
        self.addCleanup(self.temp_directory.cleanup)

    def _write_zip(self, archive_path: Path, members: dict[str, str]) -> None:
        with zipfile.ZipFile(archive_path, "w", zipfile.ZIP_DEFLATED) as archive:
            for name, content in members.items():
                archive.writestr(name, content)

    def test_sha256_verification_accepts_expected_digest(self) -> None:
        archive = self.root / "archive.zip"
        archive.write_bytes(b"known archive bytes")
        expected = hashlib.sha256(archive.read_bytes()).hexdigest()
        self.assertEqual(setup.verify_sha256(archive, expected), expected)

    def test_sha256_verification_rejects_unexpected_archive(self) -> None:
        archive = self.root / "archive.zip"
        archive.write_bytes(b"unexpected archive")
        with self.assertRaisesRegex(RuntimeError, "SHA-256 mismatch"):
            setup.verify_sha256(archive, "0" * 64)

    def test_terrain_install_rejects_bad_digest_and_preserves_existing_addon(self) -> None:
        existing = self.addons_dir / "terrain_3d"
        existing.mkdir()
        marker = existing / "working-install.txt"
        marker.write_text("previous working version", encoding="utf-8")

        def write_unexpected_archive(_url: str, destination: Path) -> None:
            destination.write_bytes(b"not the pinned Terrain3D release")

        with (
            mock.patch.object(setup, "ADDONS_DIR", self.addons_dir),
            mock.patch.object(setup, "download_file", side_effect=write_unexpected_archive),
        ):
            with tempfile.TemporaryDirectory() as download_directory:
                with self.assertRaisesRegex(RuntimeError, "SHA-256 mismatch"):
                    setup.install_terrain3d(Path(download_directory))

        self.assertEqual(marker.read_text(encoding="utf-8"), "previous working version")
        self.assertEqual(list(existing.iterdir()), [marker])

    def test_safe_extract_rejects_traversal_and_absolute_paths(self) -> None:
        unsafe_names = (
            "../outside.txt",
            "/outside.txt",
            r"..\outside.txt",
            r"C:\outside.txt",
        )
        for index, unsafe_name in enumerate(unsafe_names):
            with self.subTest(member=unsafe_name):
                archive = self.root / f"unsafe-{index}.zip"
                destination = self.root / f"extract-{index}"
                self._write_zip(archive, {unsafe_name: "must not be extracted"})
                with self.assertRaisesRegex(RuntimeError, "unsafe path"):
                    setup.safe_extract(archive, destination)
                self.assertFalse(destination.exists())
                self.assertFalse((self.root / "outside.txt").exists())

    def test_safe_extract_rejects_symlink_entries(self) -> None:
        archive_path = self.root / "symlink.zip"
        info = zipfile.ZipInfo("package/link")
        info.create_system = 3
        info.external_attr = 0o120777 << 16
        with zipfile.ZipFile(archive_path, "w") as archive:
            archive.writestr(info, "../../outside.txt")

        destination = self.root / "symlink-extract"
        with self.assertRaisesRegex(RuntimeError, "link or special file"):
            setup.safe_extract(archive_path, destination)
        self.assertFalse(destination.exists())

    def test_safe_extract_rejects_duplicate_member_paths(self) -> None:
        archive_path = self.root / "duplicate.zip"
        with zipfile.ZipFile(archive_path, "w") as archive:
            archive.writestr("package/plugin.cfg", "first")
            archive.writestr("package/plugin.cfg", "second")

        with self.assertRaisesRegex(RuntimeError, "duplicate path"):
            setup.safe_extract(archive_path, self.root / "duplicate-extract")

    def test_safe_extract_rejects_invalid_zip(self) -> None:
        archive_path = self.root / "invalid.zip"
        archive_path.write_bytes(b"not a ZIP archive")
        with self.assertRaises(zipfile.BadZipFile):
            setup.safe_extract(archive_path, self.root / "invalid-extract")

    def test_addon_folder_detection_requires_exact_folder_and_markers(self) -> None:
        search_root = self.root / "archive"
        addon = search_root / "package" / "addons" / "terrain_3d"
        addon.mkdir(parents=True)
        (addon / "plugin.cfg").write_text("[plugin]", encoding="utf-8")
        (addon / "terrain.gdextension").write_text("entry", encoding="utf-8")

        found = setup.find_addon_folder(
            search_root, "terrain_3d", ("plugin.cfg", "terrain.gdextension")
        )
        self.assertEqual(found, addon)
        self.assertIsNone(
            setup.find_addon_folder(
                search_root, "terrain_3d", ("plugin.cfg", "missing.gdextension")
            )
        )
        self.assertIsNone(
            setup.find_addon_folder(search_root, "terrain", ("plugin.cfg",))
        )

    def test_terrain_install_rejects_archive_without_expected_addon_folder(self) -> None:
        existing = self.addons_dir / "terrain_3d"
        existing.mkdir()
        marker = existing / "working-install.txt"
        marker.write_text("keep me", encoding="utf-8")

        archive_path = self.root / "unexpected.zip"
        self._write_zip(archive_path, {"package/readme.txt": "not Terrain3D"})
        digest = hashlib.sha256(archive_path.read_bytes()).hexdigest()

        def copy_archive(_url: str, destination: Path) -> None:
            destination.write_bytes(archive_path.read_bytes())

        with (
            mock.patch.object(setup, "ADDONS_DIR", self.addons_dir),
            mock.patch.object(setup, "TERRAIN3D_SHA256", digest),
            mock.patch.object(setup, "download_file", side_effect=copy_archive),
        ):
            with tempfile.TemporaryDirectory() as download_directory:
                with self.assertRaisesRegex(RuntimeError, "Could not locate Terrain3D"):
                    setup.install_terrain3d(Path(download_directory))
        self.assertEqual(marker.read_text(encoding="utf-8"), "keep me")

    def test_phantom_camera_install_replaces_addon_and_rejects_missing_markers(self) -> None:
        archive_path = self.root / "phantom.zip"
        self._write_zip(
            archive_path,
            {
                "phantom/addons/phantom_camera/plugin.cfg": "[plugin]",
                "phantom/addons/phantom_camera/plugin.gd": "extends EditorPlugin",
                "phantom/addons/phantom_camera/scripts/phantom_camera/phantom_camera_3d.gd": "extends Node3D",
            },
        )
        digest = hashlib.sha256(archive_path.read_bytes()).hexdigest()

        def copy_archive(_url: str, destination: Path) -> None:
            destination.write_bytes(archive_path.read_bytes())

        with (
            mock.patch.object(setup, "ADDONS_DIR", self.addons_dir),
            mock.patch.object(setup, "PHANTOM_CAMERA_SHA256", digest),
            mock.patch.object(setup, "download_file", side_effect=copy_archive),
        ):
            with tempfile.TemporaryDirectory() as download_directory:
                setup.install_phantom_camera(Path(download_directory))
                self._write_zip(
                    archive_path, {"phantom/addons/phantom_camera/plugin.cfg": "[plugin]"}
                )
                digest = hashlib.sha256(archive_path.read_bytes()).hexdigest()
                with mock.patch.object(setup, "PHANTOM_CAMERA_SHA256", digest):
                    with tempfile.TemporaryDirectory() as broken_directory:
                        with self.assertRaisesRegex(
                            RuntimeError, "Could not locate Phantom Camera"
                        ):
                            setup.install_phantom_camera(Path(broken_directory))

        installed = self.addons_dir / "phantom_camera"
        self.assertTrue((installed / "scripts/phantom_camera/phantom_camera_3d.gd").is_file())

    def test_limboai_install_needs_the_pinned_digest_and_its_libraries(self) -> None:
        binaries = "addons/limboai/bin/"
        members = {
            binaries + "limboai.gdextension": "[configuration]",
            binaries + "liblimboai.windows.template_release.x86_64.dll": "library",
            binaries + "liblimboai.linux.editor.x86_64.so": "library",
        }
        archive_path = self.root / "limboai.zip"

        def copy_archive(_url: str, destination: Path) -> None:
            destination.write_bytes(archive_path.read_bytes())

        def install(digest: str) -> None:
            with (
                mock.patch.object(setup, "ADDONS_DIR", self.addons_dir),
                mock.patch.object(setup, "LIMBOAI_SHA256", digest),
                mock.patch.object(setup, "download_file", side_effect=copy_archive),
                tempfile.TemporaryDirectory() as download_directory,
            ):
                setup.install_limboai(Path(download_directory))

        self._write_zip(archive_path, members)
        with self.assertRaisesRegex(RuntimeError, "SHA-256 mismatch"):
            install("0" * 64)
        installed = self.addons_dir / "limboai"
        self.assertFalse(installed.exists())
        install(hashlib.sha256(archive_path.read_bytes()).hexdigest())
        self.assertTrue((installed / "bin/limboai.gdextension").is_file())

        del members[binaries + "liblimboai.windows.template_release.x86_64.dll"]
        self._write_zip(archive_path, members)
        with self.assertRaisesRegex(RuntimeError, "Could not locate LimboAI"):
            install(hashlib.sha256(archive_path.read_bytes()).hexdigest())
        self.assertTrue(
            (installed / "bin/liblimboai.windows.template_release.x86_64.dll").is_file()
        )

    def test_terrain3d_godot_48_editor_settings_patch_is_idempotent(self) -> None:
        addon = self.addons_dir / "terrain_3d"
        slider = addon / "src" / "double_slider.gd"
        slider.parent.mkdir(parents=True)
        slider.write_text(
            'var ds: int = es.get_setting("interface/editor/display_scale")\\n'
            'elif ds == 7:\\n'
            '    display_scale = es.get_setting("interface/editor/custom_display_scale")\\n',
            encoding="utf-8",
        )

        self.assertTrue(setup.patch_terrain3d_godot_48_editor_settings(addon))
        patched = slider.read_text(encoding="utf-8")
        self.assertIn("interface/editor/appearance/display_scale", patched)
        self.assertIn("interface/editor/appearance/custom_display_scale", patched)
        self.assertFalse(setup.patch_terrain3d_godot_48_editor_settings(addon))
        self.assertEqual(slider.read_text(encoding="utf-8"), patched)

    def test_terrain_install_installs_only_verified_expected_folder(self) -> None:
        archive_path = self.root / "terrain3d.zip"
        self._write_zip(
            archive_path,
            {
                "Terrain3D/addons/terrain_3d/plugin.cfg": "[plugin]",
                "Terrain3D/addons/terrain_3d/terrain.gdextension": "entry",
                "Terrain3D/addons/terrain_3d/src/double_slider.gd": (
                    'var ds: int = es.get_setting("interface/editor/display_scale")\n'
                    'elif ds == 7:\n'
                    '    display_scale = es.get_setting("interface/editor/custom_display_scale")\n'
                ),
                "Terrain3D/README.md": "release",
            },
        )
        digest = hashlib.sha256(archive_path.read_bytes()).hexdigest()

        def copy_archive(_url: str, destination: Path) -> None:
            destination.write_bytes(archive_path.read_bytes())

        with (
            mock.patch.object(setup, "ADDONS_DIR", self.addons_dir),
            mock.patch.object(setup, "TERRAIN3D_SHA256", digest),
            mock.patch.object(setup, "download_file", side_effect=copy_archive),
        ):
            with tempfile.TemporaryDirectory() as download_directory:
                setup.install_terrain3d(Path(download_directory))

        installed = self.addons_dir / "terrain_3d"
        self.assertTrue((installed / "plugin.cfg").is_file())
        self.assertTrue((installed / "terrain.gdextension").is_file())
        self.assertFalse((installed / "README.md").exists())
        slider = (installed / "src" / "double_slider.gd").read_text(encoding="utf-8")
        self.assertIn("interface/editor/appearance/display_scale", slider)
        self.assertIn("interface/editor/appearance/custom_display_scale", slider)
        self.assertNotIn('get_setting("interface/editor/display_scale")', slider)

    def test_download_failure_removes_partial_file(self) -> None:
        destination = self.root / "download.zip"
        with mock.patch.object(
            setup.urllib.request,
            "urlopen",
            side_effect=urllib.error.URLError("offline"),
        ):
            with self.assertRaises(urllib.error.URLError):
                setup.download_file("https://example.invalid/archive.zip", destination)

        self.assertFalse(destination.exists())
        self.assertFalse(destination.with_name("download.zip.part").exists())

    def test_replace_directory_is_idempotent_and_replaces_complete_contents(self) -> None:
        source = self.root / "new-addon"
        source.mkdir()
        (source / "plugin.cfg").write_text("new version", encoding="utf-8")
        destination = self.addons_dir / "example_addon"
        destination.mkdir()
        (destination / "plugin.cfg").write_text("old version", encoding="utf-8")
        (destination / "obsolete.bin").write_bytes(b"old")

        setup.replace_directory(source, destination)
        setup.replace_directory(source, destination)

        self.assertEqual(
            (destination / "plugin.cfg").read_text(encoding="utf-8"), "new version"
        )
        self.assertFalse((destination / "obsolete.bin").exists())
        self.assertEqual(
            {path.name for path in self.addons_dir.iterdir()},
            {"example_addon"},
        )

    def test_failed_staging_copy_preserves_existing_addon(self) -> None:
        source = self.root / "new-addon"
        source.mkdir()
        (source / "plugin.cfg").write_text("new version", encoding="utf-8")
        destination = self.addons_dir / "example_addon"
        destination.mkdir()
        marker = destination / "working-install.txt"
        marker.write_text("previous working version", encoding="utf-8")

        with mock.patch.object(
            setup.shutil, "copytree", side_effect=OSError("disk full")
        ):
            with self.assertRaisesRegex(OSError, "disk full"):
                setup.replace_directory(source, destination)

        self.assertEqual(marker.read_text(encoding="utf-8"), "previous working version")
        self.assertEqual(list(destination.iterdir()), [marker])

    def test_atomic_swap_failure_restores_previous_addon(self) -> None:
        source = self.root / "new-addon"
        source.mkdir()
        (source / "plugin.cfg").write_text("new version", encoding="utf-8")
        destination = self.addons_dir / "example_addon"
        destination.mkdir()
        marker = destination / "working-install.txt"
        marker.write_text("previous working version", encoding="utf-8")

        real_replace = os.replace
        replace_calls = 0

        def fail_install_rename(source_path: Path, destination_path: Path) -> None:
            nonlocal replace_calls
            replace_calls += 1
            if replace_calls == 2:
                raise OSError("simulated destination rename failure")
            real_replace(source_path, destination_path)

        with mock.patch.object(setup.os, "replace", side_effect=fail_install_rename):
            with self.assertRaisesRegex(OSError, "destination rename failure"):
                setup.replace_directory(source, destination)

        self.assertEqual(
            marker.read_text(encoding="utf-8"),
            "previous working version",
            "The previous installation must be restored after a failed swap.",
        )
        self.assertEqual(list(destination.iterdir()), [marker])

    def test_staging_directory_failure_preserves_existing_addon(self) -> None:
        source = self.root / "new-addon"
        source.mkdir()
        (source / "plugin.cfg").write_text("new version", encoding="utf-8")
        destination = self.addons_dir / "example_addon"
        destination.mkdir()
        marker = destination / "working-install.txt"
        marker.write_text("previous working version", encoding="utf-8")

        with mock.patch.object(
            setup.tempfile,
            "mkdtemp",
            side_effect=OSError("cannot create staging directory"),
        ):
            with self.assertRaisesRegex(OSError, "staging directory"):
                setup.replace_directory(source, destination)

        self.assertEqual(marker.read_text(encoding="utf-8"), "previous working version")


if __name__ == "__main__":
    unittest.main()
