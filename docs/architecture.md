# Project Architecture

## Current Scope

The project contains a small Terrain3D authoring validation region and the first replaceable player prototype. This is a technical foundation, not a finished playable level or production open world.

The first representative region is scenes/world/regions/validation_meadow.tscn. It is a 256 m × 256 m Terrain3D validation scene, not a production biome or completed world.

## Scene Structure

### World Root

scenes/world/world.tscn is the project entry scene. It owns world-wide presentation and high-level composition:

- Shared sky and ambient environment.
- Directional sunlight.
- A preview camera for editor/authoring inspection; the runtime player camera becomes current when the player scene enters the tree.
- The Regions container, which instances authored region scenes.
- The Actors container, which owns spawn markers and actor instances.

The world root does not own regional terrain data, props, vegetation, or player movement logic.

### World Region Template

scenes/world/regions/region_template.tscn provides a predictable hierarchy:

- TerrainRoot: Terrain3D nodes and terrain-specific resources.
- VegetationRoot: vegetation scenes/nodes that are not managed by Terrain3D's instancer.
- StructuresRoot: buildings and larger structures.
- PropsRoot: local props and scale references.
- EnvironmentEffectsRoot: local effects, particles, and decals.

The in-house World Region Builder creates scenes from this template and validates the basic Regions container structure. It does not generate terrain or alter the main world automatically.

### First Validation Region

validation_meadow is the initial Terrain3D authoring proof:

- A real Terrain3D 1.1.0 node under TerrainRoot.
- A 256 × 256 vertex terrain region at 1 m vertex spacing, aligned to the project grid origin.
- Generated height data with hills and slopes.
- Three controlled texture layers: grass, soil, and rock on steep ground.
- Terrain3D-instanced trees, grass, ferns, shrubs, and flowers, with shared trunk colliders under VegetationRoot.
- Solid rocks under PropsRoot.

Terrain map data, the asset list, the material, and source textures are stored under resources/terrain/validation_meadow/; see world_regions.md for the full authoring convention.

## Player and Camera

The world Actors container keeps gameplay actors separate from region authoring. PlayerSpawnPoint is a Marker3D placed over the validation region. The player controller queries the Terrain3D data height at that world position before placing the body, so the spawn elevation is not a copied or guessed constant.

The player is a dedicated CharacterBody3D scene at scenes/player/player.tscn:

- CollisionShape3D and the Character model under VisualRoot form a replaceable visual/collision baseline. PlayerAnimator only reads controller state.
- scripts/player/player_controller.gd owns movement, gravity, jumping, crouching, floor behavior, and movement-facing direction.
- resources/player/default_player_movement.tres stores tuning values separately from movement logic.
- CameraRig is a separate scene component with its own typed script. It feeds orbit input to Phantom Camera, which owns follow behavior and camera collision.
- The camera rig is top-level so its world-space smoothing does not inherit the player's visual rotation. It explicitly excludes the player body from its collision query.

The controller and camera communicate through a narrow movement-basis method. Camera input and collision behavior do not live in the movement controller.

## Input Map

Named input actions are defined in project.godot. See input_map.md and player_controller.md. Gameplay scripts must depend on action names, not physical keys.

## Project Directories

- scenes/: reusable scenes and world composition.
- scripts/: typed gameplay and reusable runtime scripts.
- resources/: reusable and region-specific resources.
- assets/: imported art, models, textures, and audio.
- addons/world_region_builder/: project-built editor tooling.
- addons/: locally installed third-party editor plugins.
- tools/: setup, region generation, validation, and asset-pipeline utilities.
- tests/: automated project tests and manual editor checks.
- docs/: architecture, authoring, dependency, and production guidance.

## Dependency Boundaries

- World Region Builder owns region-scene creation from the shared template and basic structural validation.
- Terrain3D owns editable terrain, terrain material layers, terrain data storage, terrain foliage instancing, and its configured collision generation.
- ProtonScatter is optional for general packed-scene placement. It must not duplicate Terrain3D's foliage workflow without a demonstrated need.
- Godot's built-in Jolt Physics is the selected 3D physics backend.
- The player uses Godot's built-in CharacterBody3D. Phantom Camera 0.12.1.1 supplies third-person follow and camera collision; no external character controller is introduced.

## Future Region Alignment and Streaming

Use the grid and origin rules in world_regions.md. Future 256 m regions should align to integer multiples of the same grid and vertex spacing. Do not implement streaming, world partitioning, cross-region blending, or automatic edge stitching in this milestone.

Profile multiple representative regions first. Add streaming only when memory, scene-load time, and frame-time measurements show it is needed.

## Contribution Rules

- Keep project text, source comments, and PR text in English.
- Use typed GDScript for new project scripts.
- Keep scene responsibilities narrow and avoid monolithic world scenes.
- Keep third-party dependencies pinned and documented.
- Keep the initial player implementation within ISSUE #4; defer unrelated gameplay systems.
