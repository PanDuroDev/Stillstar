# Third-Party Asset and Add-on Licenses

This file records third-party content and tools used by the project.

## Editor Add-ons

### Terrain3D

- **Version:** 1.1.0 stable.
- **Source:** https://github.com/TokisanGames/Terrain3D
- **Release:** https://github.com/TokisanGames/Terrain3D/releases/tag/v1.1.0-stable
- **License:** MIT.
- **License text:** https://github.com/TokisanGames/Terrain3D/blob/v1.1.0-stable/LICENSE.txt
- **Installation:** Downloaded locally by tools/setup_editor_addons.py.
- **Repository status:** Platform-specific native binaries are excluded from Git. Only project-authored terrain data and resources are committed.
- **Derived file:** `resources/shaders/terrain.gdshader` is the shader that Terrain3D generates (MIT), with the climate code of this project added.

### LimboAI

- **Version:** 1.9.0, GDExtension for Godot 4.8.
- **Creator:** Serhii Snitsaruk and the LimboAI contributors.
- **Source:** https://github.com/limbonaut/limboai
- **Release:** https://github.com/limbonaut/limboai/releases/tag/v1.9.0
- **License:** MIT.
- **License text:** https://github.com/limbonaut/limboai/blob/v1.9.0/LICENSE.md
- **Installation:** Downloaded locally by tools/setup_editor_addons.py.
- **Repository status:** Its native binaries are excluded from Git. An exported game contains its library, so the notice of its license goes with the game.

### ProtonScatter

- **Pinned commit:** 7198cc00078ebde61307578137c3f35223c6e438.
- **Source:** https://github.com/HungryProton/scatter
- **Pinned source archive:** https://github.com/HungryProton/scatter/archive/7198cc00078ebde61307578137c3f35223c6e438.zip
- **License:** MIT.
- **License file:** https://github.com/HungryProton/scatter/blob/7198cc00078ebde61307578137c3f35223c6e438/addons/proton_scatter/LICENSE
- **Installation:** Optional local evaluation through tools/setup_editor_addons.py.
- **Compatibility note:** The upstream project describes support for Godot 4 but does not publish an explicit Godot 4.8 compatibility matrix. It remains optional and disabled.

## Art Assets

Third-party art below is CC0 1.0 (public domain) except the player character, which uses the VRM Public License 1.0. tools/fetch_free_assets.py downloads the exact files and verifies their published or pinned hashes.

### Poly Haven

- **Source:** https://polyhaven.com (each asset at https://polyhaven.com/a/ID).
- **License:** CC0 1.0, https://polyhaven.com/license.
- **Terrain textures:** rocky_terrain_02, forest_ground_04, rock_face_03. The snow, sand, and red-rock layers are repaints of the first and last; the two rock layers take their colours from the brush strokes of the project's own rock texture and only their relief from rock_face_03. Repainted and packed by tools/pack_terrain_textures.gd into assets/terrain/.

### Quaternius Universal Animation Library (Standard edition)

- **Creator:** Quaternius, https://quaternius.com/packs/universalanimationlibrary.html.
- **License:** CC0 1.0.
- **Downloaded from:** https://github.com/J-Ponzo/gltf-universal-animation-library, commit e24c23cf2a1323488a3faa226ea7ea21f644b73e.
- **Files:** Animations adapted by tools/character_motion/, fitted to the player character by tools/fit_character_motion.gd, and stored in assets/characters/anime_girl/anime_girl.scn.

### Quaternius Universal Animation Library 2 (Standard edition)

- **Creator:** Quaternius, https://quaternius.itch.io/universal-animation-library-2.
- **License:** CC0 1.0 (License.txt in the archive).
- **Downloaded from:** the page above, 24 December 2026. UAL2_Standard_RM.glb, SHA-256 814eee878f82934992d3ea746c539df25e981487109c591f5efbb8dd03286f99.
- **Files:** Weapon and dodge animations adapted by tools/character_motion/ and stored in assets/characters/anime_girl/anime_girl.scn.

### VRM1_Constraint_Twist_Sample (player character)

- **Creator:** pixiv Inc., (c) 2022 pixiv Inc.
- **Source:** https://github.com/vrm-c/vrm-specification/tree/94e82dd346fa6cf0337c4421728640e5252dd38e/samples/VRM1_Constraint_Twist_Sample
- **License:** VRM Public License 1.0, https://vrm.dev/en/licenses/1.0/.
- **License settings:** Everyone may use, modify, and redistribute it, including commercially and in modified form. Credit is not required. Antisocial or hate use is not allowed.
- **Files:** assets/characters/anime_girl/, and the characters made from the same body in assets/characters/ (maren, sovra, vesk, noct, rook, thorn, cinder, mirage, wisp, trooper), each with the settings and list of changes in its LICENSE.txt. The project license does not cover these folders.

### Barlow (letters of the interface)

- **Creator:** The Barlow Project Authors (Jeremy Tribby).
- **Source:** https://github.com/google/fonts/tree/main/ofl/barlow and https://github.com/google/fonts/tree/main/ofl/barlowcondensed
- **License:** SIL Open Font License 1.1.
- **License text:** assets/fonts/barlow/OFL.txt. It stays with the fonts and goes with an exported game.
- **Files:** Barlow-Medium.ttf, Barlow-SemiBold.ttf, and BarlowCondensed-ExtraBoldItalic.ttf in assets/fonts/barlow/, unchanged.

## Original Project Assets

- Trees, palms, cacti, bushes, ferns, rocks, the wooden bridge, and the leaf, bark, and rock textures from tools/build_blender_assets.py, in assets/models/ and, with materials, assets/vegetation/generated/.
- Grass tufts from scripts/vegetation/procedural_vegetation_builder.gd, in assets/vegetation/generated/.
- The foliage, rock and bark, water, underwater, waterfall, ice, sky/cloud, and anime character shaders in resources/shaders/.
- The ruined cities: buildings, streets, cars, and props from tools/build_ruins.py, in assets/models/ruins/ and, with materials, assets/ruins/.
- The camps, the house, and the landmarks from tools/build_place_models.py, in assets/models/places/ and, with materials, assets/places/.
- The animals: models, coats, and faces from tools/build_animals.py, in assets/models/animals/ and, with materials, assets/animals/.
- The display weapons and animation tools in tools/character_motion/. The animations they build are adapted from the two Quaternius libraries above.
- The outfit designs in tools/character_motion/outfit.py, tools/characters/restyle_outfit.py, tools/characters/restyle_enemies.py, and tools/characters/restyle_trooper.py, with the masks and the helmet. The meshes they build derive from the player character above and stay under that license.
- The five weapons in assets/weapons/, from tools/character_motion/weapon_designs.py.
- The enemies' weapons in assets/weapons/enemies/, from tools/character_motion/enemy_weapons.py.
- The enemies' clips in assets/animations/enemy_arms.res, from tools/character_motion/enemy_clips.py. They are adapted from the two Quaternius libraries (CC0) above.
- The gestures of conversations in assets/animations/talk.res, from tools/character_motion/talk_clips.py. They start from the idle clip of the same libraries (CC0).
- Every sound in assets/audio/combat/ and assets/audio/ambience/, synthesized by tools/build_sounds.py. SoundCraft (MIT or Apache-2.0) only processes them; none of its files are included.
- The music in assets/audio/music/, an original composition synthesized by tools/build_film_music.py. Nothing is sampled or quoted.
- The Stillstar logo and icon in assets/branding/. Tree, star, and letters are drawn for this project; no font was the base.
- The training machine, combat effects, and interface in scripts/combat/.
- The effects: their shaders in resources/shaders/, and the wear map in assets/effects/, from tools/build_effect_textures.py.
- The world heightfield, control map, water, and plant placement from tools/plan_world.py, tools/shape_land.py, tools/plant_world.py, and tools/create_first_terrain_region.gd, and the far land from tools/build_far_land.gd.

**License:** Original project content. The grass_medium_02, fern_02, shrub_03, and celandine_01 files in assets/vegetation/generated/ derive from the Poly Haven models above.

## Asset Record Template

For each future third-party asset, record:

- **Name:** Asset or pack name.
- **Creator:** Author or organization.
- **Source:** Direct URL to the asset page.
- **License:** License name and a link to its full text.
- **Attribution:** Required attribution text, or Not required.
- **Files:** Files imported into the project.
- **Notes:** Additional restrictions or requirements.

Do not add third-party content until its specific license has been verified.
