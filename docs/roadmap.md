# Roadmap

## Phase 0: Project and Tooling Foundation

- [x] Initialize the Godot 4.8 project.
- [x] Create the initial world root with sky, lighting, and a preview camera.
- [x] Add a reusable world-region scene hierarchy.
- [x] Add named movement, interaction, menu, and camera input actions.
- [x] Create the in-house World Region Builder editor plugin.
- [x] Add a reproducible Terrain3D 1.1.0 setup script.
- [x] Add optional, commit-pinned ProtonScatter setup support.
- [x] Document add-on installation, asset intake, and licenses.
- [x] Add project structure validation and headless CI checks.

## Phase 1: World-Authoring Foundation

- [ ] Verify World Region Builder dock interactions in the target Godot 4.8 desktop editor.
- [x] Verify the pinned Terrain3D 1.1.0 native extension and editor import in Godot 4.8 CI.
- [x] Create a small Terrain3D validation region with height, slope, and two material layers.
- [x] Establish the initial region naming, dimensions, origin, axis, boundary, and storage conventions.
- [x] Validate Terrain3D foliage instancing with a restrained 81-transform placeholder sample.
- [ ] Complete visual inspection and target-machine performance profiling of the region.
- [ ] Establish reusable production terrain materials and an approved vegetation asset library.
- [ ] Evaluate ProtonScatter in the target desktop editor before enabling it for production use.
- [ ] Evaluate region streaming requirements using measured memory and performance.

## Phase 2: Art and Environment Library

- [ ] Approve a consistent stylized vegetation collection.
- [ ] Approve modular architecture and environment props.
- [ ] Establish material and texture budgets.
- [ ] Import and document the first production-ready asset packs.
- [ ] Create reusable biome and environment profiles.
- [ ] Establish environment audio categories and source records.

## Phase 3: Player and Core Gameplay

- [x] Add a replaceable player scene with typed baseline movement, gravity, jump, sprint, and crouch behavior.
- [x] Add a separate third-person follow/orbit camera with zoom, reset, pitch limits, and collision handling.
- [x] Integrate a deliberate spawn marker into the validation region composition.
- [x] Add gamepad bindings for movement, jump, sprint, crouch, and analog camera orbit.
- [x] Keep the player inside the validation region with world bounds and fall recovery.
- [ ] Complete the target desktop interactive movement/camera verification.
- [x] Add a rigged, clothed, animated character.
- [x] Replace the mannequin with an anime character that has a face and moving hair.
- [x] Add Maren, a second playable character with her own weapons.
- [x] Add swimming in lakes and the sea.
- [x] Add combat with a sword, a greatsword, a pistol, a rifle, and a sniper, and training machines to fight.
- [ ] Add animation and world interaction systems using the named Input Map actions.
- [ ] Add save data and basic gameplay state.
- [ ] Test the player against additional representative terrain and region setups.

## Phase 4: Open-World Systems

- [x] Extend the world to 2 km × 2 km with snow, desert, forest, meadow, river, and sea areas.
- [x] Build a half-ruined and a destroyed city of the future.
- [x] Build the enemy system with a test ground; see [enemies.md](enemies.md).
- [x] Rebuild the world at 4 km × 4 km, with mixed areas, a natural border, and land beyond it; see [world_generation.md](world_generation.md).
- [x] Build camps, Sovra's stronghold, and the player's house; see [world_places.md](world_places.md).
- [ ] Connect the enemies to the camps.
- [ ] Design the exploration loop and points of interest.
- [ ] Add quests and progression.
- [ ] Add NPCs and world interactions.
- [x] Stream plants and build collision only near the player.
- [ ] Add final audio, optimization, and platform testing.

> The initial player controller is a technical prototype. Do not add unrelated gameplay systems until they have separate scoped requirements.
