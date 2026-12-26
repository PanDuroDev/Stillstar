# Stillstar

A stylized 3D open-world action game in development, built with Godot 4.8. docs/branding.md has the name, the logo, and the icon.

## Project Scope

The repository now contains the initial world-authoring foundation and a baseline third-person player prototype. It is still a technical validation project, not a finished game or production-ready open world.

## Current Foundation

- Godot 4.8 with named, preconfigured input actions and the built-in Jolt Physics backend.
- A world root with shared sky, sunlight, a region container, and a separate Actors container.
- A reusable World Region Builder template and editor dock.
- Terrain3D 1.1.0 stable as the primary terrain authoring dependency, supported by an in-house deterministic Procedural Terrain Generator editor add-on with explicit broad plain and semi-flat landform controls.
- A 2 km × 2 km Terrain3D world around the original meadow: a snowy north with mountains, snowfall, and a frozen lake to walk on, an eastern desert with wind-shaped dunes, layered mesas, blowing sand, and an oasis, a western forest with a giant tree, green meadows, and a southern sea with beaches and an island.
- Two rivers that run from the snow to the sea over waterfalls and through lakes, with ponds, wooden bridges, and stylized water with visible depth, an underwater view, and solid waterfalls.
- Two ruined cities of the future, joined by a road: Sector 07, where towers, living capsules, shops, and a broken beacon still stand, and the Fallen District, with collapsed blocks, a leaning tower, a crater, and a fallen maglev line.
- A cel-shaded anime character with spring-bone hair and a cloth coat (idle, walk, jog, sprint, crouch, jump, landing, and swimming) driven by a separate animator script.
- An anime look shared by the whole world: flat colour palettes, two-tone lighting, leaf-cluster trees, wind-animated foliage, and drifting painted clouds.
- A replaceable CharacterBody3D player scene with typed walking, gravity, jumping, sprinting, crouching, and swimming behavior.
- A separate third-person camera rig built on Phantom Camera 0.12.1.1 with spring collision, zoom, reset, pitch limits, and explicit mouse capture/release behavior.
- Player jump feel controls: coyote time, jump buffering, variable jump height, heavier fall gravity, and reduced air steering.
- Keyboard/mouse and gamepad bindings for every movement and camera action, invisible world bounds around the world, and automatic fall recovery to the spawn point.
- A world environment with soft distance fog and a gentle glow.
- A documented region authoring convention and player controller/camera guide.
- Optional ProtonScatter setup support; it is not enabled as a project dependency.
- Python behavior tests, Godot headless tests, and GitHub Actions checks for the terrain extension, project resources, player scene, and project startup.

Third-party editor add-ons and their platform-specific native binaries are downloaded locally and are intentionally not committed.

## Requirements

- Godot 4.8 stable.
- Python 3.10 or newer.
- Git, when cloning the repository.

## Setup

1. Clone the repository.
2. Install the required pinned add-ons:

       python tools/setup_editor_addons.py --only terrain3d
       python tools/setup_editor_addons.py --only phantom-camera
       python tools/setup_editor_addons.py --only limboai

3. Open the project in Godot 4.8. The World Region Builder, Terrain3D, Phantom Camera, and Procedural Terrain Generator editor plugins are enabled in the project settings.
4. Confirm the plugins load in Project > Project Settings > Plugins and inspect scenes/world/regions/validation_meadow.tscn.
5. Run the main scene to inspect the player prototype.

ProtonScatter is optional. Install it separately only for evaluation:

    python tools/setup_editor_addons.py --only proton-scatter

Do not enable ProtonScatter unless its compatibility has been verified in the Godot build you use. Terrain3D already provides the vegetation-instancing workflow used by this region.

The setup script verifies the pinned Terrain3D archive digest, rejects unsafe ZIP entries, checks the expected add-on descriptors, stages replacements before swapping them into the addons directory, and applies a small Godot 4.8 editor-setting path correction required by the pinned Terrain3D 1.1.0 UI. Native binaries, downloaded archives, and local caches remain outside Git.

## World Authoring

Use the **World Region Builder** dock to create scenes from scenes/world/regions/region_template.tscn. The first concrete region is validation_meadow.

Read docs/world_regions.md before adding another region. It defines naming, dimensions, origin, axes, boundaries, storage, and template-root responsibilities. docs/architecture.md documents the wider scene boundaries.

## Player Prototype

Read docs/player_controller.md for the controller/camera boundaries, tuning resource, controls, and manual verification checklist. The character model is replaceable.

## Combat

Press 1 to 4 to draw a weapon. docs/combat.md explains the rules and the code, and docs/input_map.md lists the controls.

## Rebuilding the Art Assets

The finished assets are committed, so this is only needed after changing a builder or an asset list:

    python tools/fetch_free_assets.py
    blender --background --factory-startup --python tools/build_blender_assets.py
    blender --background --factory-startup --python tools/build_ruins.py

Build the animations (needs the two animation libraries listed in docs/player_controller.md):

    blender --background --factory-startup --python tools/character_motion/build_motion.py

    godot --headless --path . --script res://tools/pack_terrain_textures.gd
    godot --headless --path . --import
    godot --headless --path . --script res://tools/build_vegetation_assets.gd
    godot --headless --path . --script res://tools/build_ruins_assets.gd
    godot --headless --path . --script res://tools/build_ruined_cities.gd
    godot --headless --path . --script res://tools/build_character_assets.gd -- --textures
    godot --headless --path . --import
    godot --headless --path . --script res://tools/build_character_assets.gd

Rebuilding the character leaves only its movement clips. Fit the animations last, and copy the result over assets/characters/anime_girl/anime_girl.scn:

    godot --headless --path . --script res://tools/fit_character_motion.gd -- output.scn

Then move the clips into the file that all characters share:

    godot --headless --path . --script res://tools/share_clips.gd

The outfit and white hair come last, on the finished character:

    blender --background --factory-startup --python tools/character_motion/outfit.py
    godot --headless --path . --script res://tools/dress_character.gd -- --texture
    godot --headless --path . --import
    godot --headless --path . --script res://tools/dress_character.gd

Maren, the masked enemies, and the trooper wear the same body and point to the same clips. Build them again after any change to the player character; the commands stand at the top of tools/build_restyle.gd and tools/build_trooper.gd.

Regenerate the validation region afterwards.

## Regenerating the Validation Region

The standalone **Procedural Terrain Generator** editor dock provides numerical previews and controlled generation for new Terrain3D regions. It requires an open scene with an empty Terrain3D node, two texture layers (grass and soil), and an output region ID.

To regenerate the committed world after installing Terrain3D, first run the earlier steps in docs/world_generation.md, then:

    godot --headless --path . --script res://tools/create_first_terrain_region.gd -- --replace-existing

The explicit replacement flag moves the existing scene and terrain resources to a timestamped backup before generating. If generation fails, the script removes the incomplete output and restores the backup. Review the generated region and keep its backup until acceptance checks pass.

See docs/procedural_terrain_generator.md for the terrain model, controls, numerical limits, diagnostics, and test commands.

## Validation

Run the repository validator and Python setup tests:

    python tools/validate_project.py
    python3 -m unittest discover -s tests -p "test_*.py" -v

Run the Godot headless suites:

    godot --headless --path . --script res://tests/godot/region_builder_tests.gd
    godot --headless --path . --script res://tests/godot/terrain3d_extension_tests.gd
    godot --headless --path . --script res://tests/godot/terrain3d_region_tests.gd
    godot --headless --path . --script res://tests/godot/procedural_terrain_generator_tests.gd
    godot --headless --path . --script res://tests/godot/player_controller_tests.gd
    godot --headless --path . --script res://tests/godot/vegetation_tests.gd

GitHub Actions also imports the enabled editor plugins, starts the main scene, and evaluates the optional ProtonScatter add-on separately. Headless simulation and desktop interactive verification are reported separately; see tests/README.md and docs/player_controller.md.

## Repository Layout

- scenes/world/: world root and region scenes/templates.
- scenes/player/: replaceable player scene.
- scripts/player/: movement controller, movement configuration resource script, and camera rig.
- resources/terrain/: region-specific Terrain3D data, materials, and assets.
- resources/player/: default movement tuning resource.
- assets/: imported game art, models, textures, and audio.
- addons/world_region_builder/: in-house editor tooling.
- addons/procedural_terrain_generator/: in-house terrain generation editor tooling.
- addons/: locally installed third-party editor add-ons.
- tools/: setup, generation, and validation utilities.
- tests/: Python and Godot headless tests plus manual verification steps.
- docs/: architecture, region authoring, input, player, add-on, asset, and roadmap guidance.
- ASSET_LICENSES.md: third-party licenses and original placeholder asset notes.
- AGENTS.md: project rules for contributors and coding agents.

## Development Rules

- Keep repository content, comments, and pull request text in English.
- Keep the player prototype limited to the requirements of ISSUE #4.
- Never commit directly to main; use focused branches and pull requests.
- Verify third-party licenses and engine compatibility before adding dependencies.
- Keep generated import caches and downloaded binary add-ons out of Git.
