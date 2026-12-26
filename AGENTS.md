# Contributor and Coding-Agent Instructions

## Language
- Keep all repository files, documentation, comments, commit messages, and pull request text in English.
- Do not add Arabic text to the project.

## Project Stage
- The initial world-authoring foundation and first Terrain3D validation region are complete.
- The baseline player controller and third-person camera are complete.
- Combat with a sword, a greatsword, a spear, a pistol, a rifle, a sniper, and bare hands is in scope; docs/combat.md describes it. The enemy system in docs/enemies.md is in scope too; enemies live in the test ground and in the camps that resources/world/camp_enemies.json fills. The story films in docs/films.md and the tasks of the story in docs/quests.md are in scope. The world map in docs/world_map.md saves pins, the target, and discovered land, and the story saves its tasks; nothing else of the game is saved. Do not add an inventory, NPCs outside the story, character progression, multiplayer, or other save systems.
- Named Input Map actions are already defined in project.godot. Gameplay scripts must use these action names instead of hard-coded physical keys.

## Engine and Dependencies
- Target Godot 4.8.
- Use typed GDScript unless a clear project requirement justifies another language.
- Terrain3D 1.1.0 stable is the primary terrain authoring dependency.
- Phantom Camera 0.12.1.1 provides third-person camera follow and spring collision. Keep camera input, pitch limits, and movement basis in the project rig script rather than forking the add-on.
- LimboAI 1.9.0 runs the minds of the enemies: behaviour trees in ai/trees with tasks in ai/tasks. Do not write another state machine or tree beside it.
- ProtonScatter is optional and pinned by the setup script. Verify it in the target Godot build before enabling or relying on it.
- World Region Builder is an in-house editor plugin. Keep its scope limited to region scene creation and validation utilities.
- Use Godot's built-in Jolt Physics. Do not add the legacy external Jolt extension.
- Build the project's own plants with scripts/vegetation/procedural_vegetation_builder.gd and place them with Terrain3D's instancer.
- Do not add overlapping terrain, foliage, or scattering plugins without a documented technical reason.

## Asset and License Rules
- Verify the license of each asset or add-on before importing it.
- Record all sources, license names, and attribution requirements in ASSET_LICENSES.md.
- Do not commit downloaded native plugin binaries, generated import caches, or unneeded raw archives.
- Prefer GLB/glTF for imported 3D content.

## Architecture
- Keep world-wide settings in the world root.
- Keep region-specific content inside region scenes.
- Keep actors and spawn points under the world's Actors container, separate from region content.
- Keep reusable resources in resources/.
- Do not implement region streaming until representative content has been profiled.
- Prefer small, typed, single-responsibility scripts.

## Git Workflow
- Never commit directly to main.
- Start from the latest main branch and use a focused feature or chore branch.
- Do not rewrite or force-push another agent's branch.
- Open a draft pull request for review.
- Run the repository validator and Godot headless checks before marking a pull request ready.
