# Editor Add-ons

## World Region Builder (Project-Built)

- **Version:** 1.0.0.
- **Location:** addons/world_region_builder/.
- **Compatibility target:** Godot 4.8 EditorPlugin APIs.
- **Status:** Enabled in the project.

The dock creates region scenes from the shared template, opens project scenes, and validates the active scene's Regions container. Its testable logic is in region_builder_core.gd; see tests/README.md for automatic and manual coverage.

## Terrain3D

- **Version:** 1.1.0 stable.
- **Source:** https://github.com/TokisanGames/Terrain3D
- **Release:** https://github.com/TokisanGames/Terrain3D/releases/tag/v1.1.0-stable
- **License:** MIT.
- **Compatibility:** Upstream 1.1.0 release supports Godot 4.5 through 4.8+.
- **Status:** Primary terrain authoring dependency; enabled in project.godot.

Install the official pinned package before opening the project:

    python tools/setup_editor_addons.py --only terrain3d

Terrain3D is a native GDExtension and editor plugin. The setup script verifies the official release archive SHA-256, validates all archive entries and required descriptors, and stages replacement safely. It also applies a small local compatibility correction to Terrain3D 1.1.0's `DoubleSlider` editor UI: Godot 4.8 renamed the display-scale settings to `interface/editor/appearance/display_scale` and `interface/editor/appearance/custom_display_scale`, while the pinned release still reads the old paths. This avoids a nil-to-int script error when the plugin initializes in a fresh Godot 4.8 editor profile. The upstream archive itself is still pinned and hash-verified; the correction is applied only to the local ignored add-on copy. Platform-specific native binaries remain local and are not stored in Git.

The project enables res://addons/terrain_3d/plugin.cfg. The dedicated CI check verifies that native classes are registered, the Terrain3D class can be instantiated, and the reported version starts with 1.1.0. The CI editor-import step checks the plugin integration, and the region test checks that saved terrain data and instancer resources load. These checks do not replace visual inspection in the desktop editor on each developer's target GPU.

## Phantom Camera

- **Version:** 0.12.1.1.
- **Source:** https://github.com/ramokz/phantom-camera
- **Release commit:** eca3b05b2124e6936b284b170eacd981b57da414.
- **License:** MIT.
- **Status:** Enabled in project.godot and used by the player camera rig.

Install the pinned package before opening the project:

    python tools/setup_editor_addons.py --only phantom-camera

Phantom Camera replaces SpringArm3D for third-person framing: `PhantomCamera3D` owns the orbit rotation and the collision-aware spring, and `PhantomCameraHost` writes the resulting transform to the scene `Camera3D`. The setup script verifies the pinned archive SHA-256 before replacing the local add-on folder. The project enables res://addons/phantom_camera/plugin.cfg and the `PhantomCameraManager` autoload that the plugin registers.

The `--import` pass must run once after installation so Godot writes the Phantom Camera classes into the global script class cache; headless test runs load scripts by path and cannot resolve `PhantomCamera3D`/`PhantomCameraHost` types before that import.

## LimboAI

- **Version:** 1.9.0, the GDExtension build for Godot 4.8.
- **Source:** https://github.com/limbonaut/limboai
- **Release:** https://github.com/limbonaut/limboai/releases/tag/v1.9.0
- **License:** MIT.
- **Status:** Required; the minds of the enemies run on it ([enemies.md](enemies.md)).

Install the pinned package before opening the project:

    python tools/setup_editor_addons.py --only limboai

It brings behaviour trees, blackboards, and state machines, with an editor for trees (the LimboAI tab) and a view of running trees in the debugger. It is a native extension without a plugin.cfg, so there is nothing to enable. An export takes the library of its platform along by itself; for Windows that is liblimboai.windows.template_release.x86_64.dll beside the game. The setup script verifies the SHA-256 of the archive and that the libraries for Windows and Linux are in it. Run the `--import` pass once after installation.

## ProtonScatter (Optional)

- **Pinned commit:** 7198cc00078ebde61307578137c3f35223c6e438.
- **Source:** https://github.com/HungryProton/scatter
- **License:** MIT.
- **Status:** Optional and disabled in the project.

The upstream project describes Godot 4 support but does not publish a Godot 4.8 compatibility matrix. The CI workflow installs this pinned revision and attempts a separate headless editor-plugin import on Godot 4.8 stable. The result is written to the workflow summary and recorded in the pull request. A failed or inconclusive check does not fail the core project workflow; ProtonScatter remains disabled and optional.

Terrain3D already provides foliage instancing for the current use case. Do not introduce ProtonScatter to duplicate that responsibility. Use it only for general packed-scene placement after compatibility is demonstrated in the actual desktop editor build.

Install it only for evaluation:

    python tools/setup_editor_addons.py --only proton-scatter

## Validation

Run the setup-script tests:

    python3 -m unittest discover -s tests -p "test_*.py" -v

Run the Godot headless checks:

    godot --headless --path . --script res://tests/godot/region_builder_tests.gd
    godot --headless --path . --script res://tests/godot/terrain3d_extension_tests.gd
    godot --headless --path . --script res://tests/godot/terrain3d_region_tests.gd

GitHub Actions installs Terrain3D, Phantom Camera, and LimboAI, and performs the native Terrain3D class/version check, enabled-plugin editor import, region data test, main-scene startup, and separate optional ProtonScatter compatibility evaluation.

## Physics

Godot includes Jolt Physics as a built-in 3D physics engine. The project selects the built-in Jolt engine; no external Jolt plugin is required.
