# Tests

Run the automated checks from the repository root.

## Python add-on setup tests

    python3 -m unittest discover -s tests -p "test_*.py" -v

These standard-library tests exercise archive SHA-256 verification, ZIP path safety, add-on folder detection, download failures, safe replacement, and Terrain3D installer behavior without committing downloaded binaries.

## Godot headless tests

Run:

    godot --headless --path . --script res://tests/godot/region_builder_tests.gd
    godot --headless --path . --script res://tests/godot/terrain3d_extension_tests.gd
    godot --headless --path . --script res://tests/godot/terrain3d_region_tests.gd
    godot --headless --path . --script res://tests/godot/procedural_terrain_generator_tests.gd
    godot --headless --path . --script res://tests/godot/procedural_terrain_visual_diagnostics.gd
    godot --headless --path . --script res://tests/godot/player_controller_tests.gd
    godot --headless --path . --script res://tests/godot/vegetation_tests.gd
    godot --headless --fixed-fps 60 --path . --script res://tests/godot/motion_tests.gd
    godot --headless --fixed-fps 60 --path . --script res://tests/godot/body_motion_tests.gd
    godot --headless --fixed-fps 60 --path . --script res://tests/godot/dialogue_tests.gd
    godot --headless --fixed-fps 60 --path . --script res://tests/godot/effects_tests.gd

The suites cover:

- World Region Builder naming, destination collisions, template validity, and Regions-container validation.
- Terrain3D native class registration, instantiation, and reported 1.1.0 version.
- The committed validation region's persisted Terrain3D data, 64 regions, the meadow's controlled 8–12 m relief and p95/gentle-slope limits, six texture layers, ground layers of the snow and desert areas, two level cities that are clear of trees and rocks, match their plan, and stand on the ground, lake depth, downhill rivers that run unbroken over their waterfalls, waterfall mist, saved grass and tree instances, and matching trunk colliders.
- Procedural generator determinism, seed variation, finite samples, controlled relief and slopes, near-flat/semi-flat coverage, largest connected landform components, per-area maximum/p95 slopes, local extrema, adjacent-region border consistency, terrain-profile validity, terracing and talus-relaxation invariants, a bounded editor-dock minimum height, and before/after heightfield plus landform/slope diagnostics.
- Conversations: the files, every way through every talk, buttons, interruptions, the game given back as it was, and the rests of the remarks.
- Motion as it is drawn in the game: runs, jumps, every blow, and every hit through the real keys, checked for limbs that jump, toes under the ground, slipping feet, and rests that do not play.
- Drawn effects: the palette and its reserved colours, shaders, pools that begin, end, and leave nothing behind, the limit of flashes, and warnings that match the true place of a blow.
- Procedural vegetation determinism, tree and grass bounds, levels of detail, and solid rocks.
- Animation selection and playback, player movement tuning, deterministic movement helpers, jump forgiveness and fall-gravity curves, camera pitch limits, player scene contracts, near-flat/semi-flat terrain grades, in-region and out-of-region boundary queries, rendered-surface spawn placement, Terrain3D physics raycast, grounded contact/floor snapping, walk-versus-sprint travel, jump/landing, crouch/stand, swimming across a pond, walking over a bridge, low-step traversal, movement on a natural slope, and Phantom Camera spring obstruction/recovery.

The procedural visual diagnostics write heightfield-before/after, slope, and top-down landform-classification PNGs to artifacts/. Green identifies the near-flat plain, blue the semi-flat areas, and dark pixels the surrounding terrain.

The Terrain3D checks require the locally installed native add-on:

    python tools/setup_editor_addons.py --only terrain3d

    python tools/setup_editor_addons.py --only phantom-camera

The enemies need LimboAI:

    python tools/setup_editor_addons.py --only limboai

To regenerate the validation region intentionally:

    godot --headless --path . --script res://tools/create_first_terrain_region.gd -- --replace-existing

The explicit flag preserves the previous scene and terrain data in timestamped backup paths and restores them if generation fails. See docs/procedural_terrain_generator.md for the new procedural workflow.

## GitHub Actions coverage

The workflows download Godot 4.8 stable plus the pinned Terrain3D 1.1.0 and Phantom Camera 0.12.1.1 and LimboAI 1.9.0 packages, then run the Python tests, repository and terrain validators, native-extension and editor-plugin imports, all applicable Godot test harnesses, terrain regeneration/diagnostics, and main-scene startup. The dedicated terrain workflow records generation time and peak process memory.

The Godot Foundation workflow also evaluates the optional ProtonScatter revision separately. The result is recorded in the Actions summary; ProtonScatter remains optional and disabled unless separately validated in the target desktop editor.

## Manual Godot 4.8 desktop-editor and runtime verification

Automated headless checks do not replace visual editor verification or interactive gameplay testing. On the intended desktop build:

1. Confirm the World Region Builder, Terrain3D, and Procedural Terrain Generator docks load without errors.
2. Open scenes/world/world.tscn; verify validation_meadow appears under Regions and the player appears under Actors at the designated spawn point.
3. Open validation_meadow.tscn; inspect the near-flat plain, two semi-flat areas, surrounding undulating terrain, material layers, region boundaries, and Full/Game collision mode.
4. Run the main scene and verify the player spawns near the center of the near-flat plain, on the rendered Terrain3D surface, without falling through, floating, or intersecting the surface.
5. Walk and sprint across the near-flat plain, semi-flat benches, and surrounding uneven terrain. Check floor snapping, slope handling, and step assistance.
6. Test jumping and crouching on flat and sloped ground, including return to standing height.
7. Test Phantom Camera spring obstruction against the terrain and a nearby structure; confirm camera distance recovers after the obstruction is cleared.
8. Confirm mouse capture starts only on the intended click and Escape releases it. Resize the window and check the camera remains usable.
9. Confirm Terrain3D 1.1.0 loads without native-library warnings. Evaluate ProtonScatter only as a separate optional step.

Report the exact Godot version and runtime environment. Do not describe headless tests as desktop visual or interactive verification.

## Performance measurement checklist

Record the machine and GPU, OS and driver, Godot version, renderer, viewport resolution, camera position, terrain/vegetation settings, warm-up period, capture duration, frame times, CPU/GPU timings, RAM, and VRAM. Do not treat headless CI as a desktop rendering benchmark.

The automated checks do not claim to test desktop EditorInterface interactions or GPU performance.
