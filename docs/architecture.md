# Project Architecture

## Current Scope

The project contains a small Terrain3D authoring validation region and the first replaceable player prototype. This is a technical foundation, not a finished playable level or production open world.

The first representative region is scenes/world/regions/validation_meadow.tscn. It began as a 256 m × 256 m validation meadow and now holds the whole 2 km × 2 km world built around it.

## Scene Structure

### World Root

scenes/world/world.tscn is the project entry scene. It owns world-wide presentation and high-level composition:

- Shared sky and ambient environment.
- Directional sunlight.
- A preview camera for editor/authoring inspection; the runtime player camera becomes current when the player scene enters the tree.
- The Regions container, which instances authored region scenes.
- The Actors container, which owns spawn markers and actor instances.

Enemies are described by resources and run by scripts/enemies; see [enemies.md](enemies.md). The world holds no spawner yet.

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
- 64 terrain regions of 256 × 256 vertices at 1 m vertex spacing, aligned to the project grid origin and covering -1024 m to 1023 m on X and Z. The original meadow is unchanged at 0 m to 255 m.
- Generated height data. scripts/world/landscape_builder.gd shapes everything outside the meadow; the Procedural Terrain Generator still owns the meadow. Mountains grow from low ground: scripts/world/fluvial_erosion.gd balances uplift against river erosion with the stream power law (Cordonnier et al. 2016, "Large Scale Terrain Generation from Tectonic Uplift and Fluvial Erosion"), and a thermal pass then limits the steepest slopes.
- Six controlled texture layers: grass, soil, rock, snow, sand, and red rock.
- Terrain3D-instanced trees, grass, ferns, shrubs, and flowers, with trunk colliders that scripts/world/tree_colliders.gd builds on load.
- The sea, lakes, rivers, waterfalls, and mist under EnvironmentEffectsRoot. All of them are WaterSurface nodes, which the player can swim and dive in. The frozen lake is a solid StaticBody3D. Each river is one mesh from spring to mouth that bends over every waterfall; the Waterfalls mesh behind it only adds thickness.
- The water shader refracts and blurs what lies under the surface, and rejects samples whose distance differs from the pixel's own, so nothing in the water gets a second image. The water_swimmer shader global, set by the player, places the rings around a swimmer.
- UnderwaterView and BiomeWeather in the world scene follow the active camera: the first fills the screen with water below a surface, and the second runs the weather of each climate.
- DayClock counts the hour and the season, and SkyLight paints the light, the sky, and the haze from the clock and the weather. See weather.md.
- Bridges and the two ruined cities under StructuresRoot. Each city is a scene in scenes/world/structures/, built by tools/build_ruined_cities.gd from scripts/world/ruined_city_plan.gd. The world generator reads the same plan to keep plants off the streets and out of the buildings. City roots are in the group ruined_city and carry their area_name and radius as metadata; everything in them is in the group concrete, and loose lumps are also in breakable_stone.
- Solid rocks under PropsRoot, in groups that match their surroundings.

Terrain map data, the asset list, the material, and source textures are stored under resources/terrain/validation_meadow/; see world_regions.md for the full authoring convention.

## Player and Camera

The world Actors container keeps gameplay actors separate from region authoring. PlayerSpawnPoint is a Marker3D placed over the validation region. The player controller queries the Terrain3D data height at that world position before placing the body, so the spawn elevation is not a copied or guessed constant.

The player is a dedicated CharacterBody3D scene at scenes/player/player.tscn:

- CollisionShape3D and the Character model under VisualRoot form a replaceable visual/collision baseline. PlayerAnimator only reads controller state.
- scripts/combat/ owns weapons, attacks, damage, and the training machines; docs/combat.md describes it. It moves the player only through the controller's drive().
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

Use the grid and origin rules in world_regions.md. Further 256 m regions should align to integer multiples of the same grid and vertex spacing. Do not implement streaming, world partitioning, cross-region blending, or automatic edge stitching in this milestone.

Profile multiple representative regions first. Add streaming only when memory, scene-load time, and frame-time measurements show it is needed.

## Contribution Rules

- Keep project text, source comments, and PR text in English.
- Use typed GDScript for new project scripts.
- Keep scene responsibilities narrow and avoid monolithic world scenes.
- Keep third-party dependencies pinned and documented.
- Keep the initial player implementation within ISSUE #4; defer unrelated gameplay systems.
