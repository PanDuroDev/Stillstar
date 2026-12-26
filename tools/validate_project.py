#!/usr/bin/env python3
"""Validate the Godot world-authoring foundation and baseline player prototype."""

from __future__ import annotations

import re
import sys
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
PROJECT_FILE = ROOT / "project.godot"
EXPECTED_MAIN_SCENE = "res://scenes/world/world.tscn"
REQUIRED_INPUT_ACTIONS = (
    "move_forward",
    "move_backward",
    "move_left",
    "move_right",
    "jump",
    "sprint",
    "crouch",
    "interact",
    "dialogue_auto",
    "dialogue_log",
    "primary_action",
    "secondary_action",
    "ultimate",
    "reload",
    "lock_on",
    "next_weapon",
    "weapon_1",
    "weapon_2",
    "weapon_3",
    "weapon_4",
    "weapon_5",
    "show_enemies",
    "pause_game",
    "open_inventory",
    "open_world_map",
    "map_zoom_in",
    "map_zoom_out",
    "camera_zoom_in",
    "camera_zoom_out",
    "camera_reset",
    "camera_look_left",
    "camera_look_right",
    "camera_look_up",
    "camera_look_down",
    "skip_time",
    "next_weather",
    "next_season",
)
REQUIRED_PATHS = (
    ROOT / "scenes/world/regions/region_template.tscn",
    ROOT / "scenes/world/regions/validation_meadow.tscn",
    ROOT / "scenes/player/player.tscn",
    ROOT / "scripts/player/player_controller.gd",
    ROOT / "scripts/world/landscape_builder.gd",
    ROOT / "scripts/world/water_surface.gd",
    ROOT / "scripts/world/tree_colliders.gd",
    ROOT / "scripts/world/underwater_view.gd",
    ROOT / "scripts/world/biome_weather.gd",
    ROOT / "scripts/world/day_clock.gd",
    ROOT / "scripts/world/day_palette.gd",
    ROOT / "scripts/world/sky_light.gd",
    ROOT / "scripts/world/climate_field.gd",
    ROOT / "scripts/world/rainfall.gd",
    ROOT / "scripts/world/weather_sound.gd",
    ROOT / "scripts/world/storm_bolt.gd",
    ROOT / "scripts/world/storm_strike.gd",
    ROOT / "scripts/world/weather_keys.gd",
    ROOT / "resources/shaders/climate.gdshaderinc",
    ROOT / "resources/shaders/foliage.gdshaderinc",
    ROOT / "resources/shaders/tree_leaves.gdshader",
    ROOT / "resources/shaders/terrain.gdshader",
    ROOT / "resources/shaders/rainfall.gdshader",
    ROOT / "resources/shaders/rain_splash.gdshader",
    ROOT / "resources/shaders/heat_haze.gdshader",
    ROOT / "resources/terrain/validation_meadow/climate_map.res",
    ROOT / "tools/build_climate_map.gd",
    ROOT / "tests/godot/weather_tests.gd",
    ROOT / "docs/weather.md",
    ROOT / "tools/build_blender_assets.py",
    ROOT / "tools/plan_world.py",
    ROOT / "tools/world_kernels.py",
    ROOT / "tools/shape_land.py",
    ROOT / "tools/plant_world.py",
    ROOT / "tools/export_start_meadow.gd",
    ROOT / "tools/build_far_land.gd",
    ROOT / "tools/build_place_models.py",
    ROOT / "tools/build_place_assets.gd",
    ROOT / "tools/build_places.gd",
    ROOT / "resources/world/land_plan.json",
    ROOT / "resources/world/camp_enemies.json",
    ROOT / "resources/world/places.tres",
    ROOT / "resources/world/start_meadow.res",
    ROOT / "scenes/world/places.tscn",
    ROOT / "scenes/world/far_land.tscn",
    ROOT / "scripts/world/world_places.gd",
    ROOT / "scripts/world/sky_land.gd",
    ROOT / "scripts/world/world_tree.gd",
    ROOT / "resources/world/sky_lands.json",
    ROOT / "resources/world/world_tree.json",
    ROOT / "resources/shaders/sky_fall.gdshader",
    ROOT / "scripts/world/world_edge.gd",
    ROOT / "scripts/world/plant_streamer.gd",
    ROOT / "tests/godot/world_places_tests.gd",
    ROOT / "tests/godot/world_camps_tests.gd",
    ROOT / "tests/godot/city_tests.gd",
    ROOT / "docs/world_generation.md",
    ROOT / "docs/world_places.md",
    ROOT / "tools/build_ruins.py",
    ROOT / "tools/build_ruins_assets.gd",
    ROOT / "scripts/world/wildlife.gd",
    ROOT / "scripts/world/pet_rig.gd",
    ROOT / "scripts/world/skyline.gd",
    ROOT / "resources/shaders/wildlife.gdshaderinc",
    ROOT / "tools/build_animals.py",
    ROOT / "tools/animal_shapes.py",
    ROOT / "tools/build_animal_assets.gd",
    ROOT / "tools/build_ruined_cities.gd",
    ROOT / "scripts/world/ruined_city_plan.gd",
    ROOT / "scenes/world/structures/sector_07.tscn",
    ROOT / "scenes/world/structures/fallen_district.tscn",
    ROOT / "resources/shaders/ruins.gdshader",
    ROOT / "scripts/player/player_movement_config.gd",
    ROOT / "scripts/player/third_person_camera_rig.gd",
    ROOT / "resources/player/default_player_movement.tres",
    ROOT / "addons/world_region_builder/plugin.cfg",
    ROOT / "addons/world_region_builder/plugin.gd",
    ROOT / "addons/world_region_builder/region_builder_core.gd",
    ROOT / "addons/procedural_terrain_generator/plugin.cfg",
    ROOT / "docs/procedural_terrain_generator.md",
    ROOT / "docs/architecture.md",
    ROOT / "docs/addons.md",
    ROOT / "docs/world_regions.md",
    ROOT / "docs/player_controller.md",
    ROOT / "docs/performance_baseline.md",
    ROOT / "docs/roadmap.md",
    ROOT / "docs/input_map.md",
    ROOT / "tools/setup_editor_addons.py",
    ROOT / "tools/create_first_terrain_region.gd",
    ROOT / "tools/validate_project.py",
    ROOT / "tests/test_setup_editor_addons.py",
    ROOT / "tests/godot/region_builder_tests.gd",
    ROOT / "tests/godot/terrain3d_extension_tests.gd",
    ROOT / "tests/godot/terrain3d_region_tests.gd",
    ROOT / "tests/godot/player_controller_tests.gd",
    ROOT / "tests/godot/combat_tests.gd",
    ROOT / "tests/godot/party_tests.gd",
    ROOT / "tests/godot/look_pose_tests.gd",
    ROOT / "tests/godot/dialogue_tests.gd",
    ROOT / "tests/godot/effects_tests.gd",
    ROOT / "docs/effects.md",
    ROOT / "resources/effects/palette.tres",
    ROOT / "assets/effects/wear.png",
    ROOT / "tools/build_effect_textures.py",
    ROOT / "scripts/effects/effect_palette.gd",
    ROOT / "scripts/effects/effect_stage.gd",
    ROOT / "scripts/effects/effect_screen.gd",
    ROOT / "scripts/effects/hit_effects.gd",
    ROOT / "scripts/effects/enemy_effects.gd",
    ROOT / "scripts/effects/body_effects.gd",
    ROOT / "docs/dialogue.md",
    ROOT / "resources/dialogue/speakers.json",
    ROOT / "resources/dialogue/text/en.json",
    ROOT / "assets/animations/talk.res",
    ROOT / "scenes/dialogue/dialogue_test_ground.tscn",
    ROOT / "scripts/dialogue/dialogue_director.gd",
    ROOT / "scripts/dialogue/dialogue_book.gd",
    ROOT / "scripts/dialogue/dialogue_check.gd",
    ROOT / "scripts/dialogue/dialogue_spot.gd",
    ROOT / "scripts/dialogue/dialogue_remarks.gd",
    ROOT / "tools/read_dialogue.gd",
    ROOT / "docs/quests.md",
    ROOT / "docs/story.md",
    ROOT / "resources/story/quests/first_road.json",
    ROOT / "resources/story/films/lift.json",
    ROOT / "scripts/story/story_quest.gd",
    ROOT / "scripts/story/story_log.gd",
    ROOT / "scripts/story/story_director.gd",
    ROOT / "scripts/story/story_guest.gd",
    ROOT / "scripts/ui/quests_page.gd",
    ROOT / "tests/godot/quest_tests.gd",
    ROOT / "docs/films.md",
    ROOT / "resources/story/films/opening.json",
    ROOT / "resources/story/films/ending.json",
    ROOT / "scripts/story/film_reel.gd",
    ROOT / "scripts/story/film_shot.gd",
    ROOT / "scripts/story/film_theatre.gd",
    ROOT / "scripts/story/film_page.gd",
    ROOT / "scripts/story/film_glow.gd",
    ROOT / "tools/show_film.gd",
    ROOT / "tests/godot/film_tests.gd",
    ROOT / "tests/godot/world_effects_tests.gd",
    ROOT / "scripts/world/ground_kind.gd",
    ROOT / "scripts/world/ground_dust.gd",
    ROOT / "scripts/world/dust_recipe.gd",
    ROOT / "scripts/world/stone_breaker.gd",
    ROOT / "scripts/world/stone_chunks.gd",
    ROOT / "scripts/world/mesh_solid.gd",
    ROOT / "scripts/world/background_cuts.gd",
    ROOT / "scripts/world/tree_feller.gd",
    ROOT / "scripts/world/area_tracker.gd",
    ROOT / "scripts/world/area_air.gd",
    ROOT / "scripts/player/step_dust.gd",
    ROOT / "scripts/ui/game_menu.gd",
    ROOT / "scripts/ui/game_settings.gd",
    ROOT / "scripts/ui/ui_style.gd",
    ROOT / "scripts/ui/menu_page.gd",
    ROOT / "scripts/ui/menu_backdrop.gd",
    ROOT / "scripts/ui/menu_view.gd",
    ROOT / "scripts/ui/settings_page.gd",
    ROOT / "scripts/ui/input_glyph.gd",
    ROOT / "scripts/ui/weapon_shapes.gd",
    ROOT / "scripts/ui/hud_part.gd",
    ROOT / "resources/shaders/ui_cut.gdshader",
    ROOT / "resources/shaders/menu_blur.gdshader",
    ROOT / "tests/godot/interface_tests.gd",
    ROOT / "tests/godot/map_tests.gd",
    ROOT / "tools/build_map_land.gd",
    ROOT / "resources/map/land.res",
    ROOT / "resources/shaders/map_land.gdshader",
    ROOT / "scripts/map/world_atlas.gd",
    ROOT / "scripts/map/map_journal.gd",
    ROOT / "scripts/map/fast_travel.gd",
    ROOT / "scripts/ui/map_page.gd",
    ROOT / "scripts/ui/hud_minimap.gd",
    ROOT / "docs/world_map.md",
    ROOT / "scripts/characters/party.gd",
    ROOT / "scripts/characters/party_member.gd",
    ROOT / "scripts/characters/portrait_studio.gd",
    ROOT / "scripts/ui/hud_party.gd",
    ROOT / "resources/party/heroine.tres",
    ROOT / "resources/party/maren.tres",
    ROOT / "docs/interface.md",
    ROOT / "docs/branding.md",
    ROOT / "scripts/ui/title_logo.gd",
    ROOT / "assets/branding/logo_compact.png",
    ROOT / "assets/branding/splash.png",
    ROOT / "assets/branding/icon_256.png",
    ROOT / "assets/branding/icon.ico",
    ROOT / "docs/combat.md",
    ROOT / "default_bus_layout.tres",
    ROOT / "scripts/combat/sound_bank.gd",
    ROOT / "scripts/ui/interface_sound.gd",
    ROOT / "docs/sound.md",
    ROOT / "assets/audio/ambience/fire.wav",
    ROOT / "assets/audio/ambience/poison.wav",
    ROOT / "scripts/world/area_sound.gd",
    ROOT / "scripts/world/water_sound.gd",
    ROOT / "tools/build_sounds.py",
    ROOT / "tools/sound_layers.py",
    ROOT / "tools/sound_parts.py",
    ROOT / "tools/sound_physics.py",
    ROOT / "scripts/combat/sound_space.gd",
    ROOT / "tests/godot/sound_tests.gd",
    ROOT / "resources/terrain/validation_meadow/assets.tres",
    ROOT / "resources/terrain/validation_meadow/material.tres",
    ROOT / "resources/shaders/foliage_wind.gdshader",
    ROOT / "resources/shaders/sky_clouds.gdshader",
    ROOT / "resources/shaders/stylized_prop.gdshader",
    ROOT / "scripts/player/player_animator.gd",
    ROOT / "scripts/vegetation/procedural_vegetation_builder.gd",
    ROOT / "tools/fetch_free_assets.py",
    ROOT / "tools/pack_terrain_textures.gd",
    ROOT / "tools/build_vegetation_assets.gd",
    ROOT / "tools/build_character_assets.gd",
    ROOT / "tools/character_motion/outfit.py",
    ROOT / "tools/dress_character.gd",
    ROOT / "scripts/player/coat_cloth.gd",
    ROOT / "assets/characters/anime_girl/textures/Outfit.png",
    ROOT / "assets/characters/anime_girl/anime_girl.scn",
    ROOT / "assets/characters/anime_girl/clips.res",
    ROOT / "assets/characters/anime_girl/LICENSE.txt",
    ROOT / "resources/shaders/anime_toon.gdshader",
    ROOT / "resources/shaders/anime_outline.gdshader",
    ROOT / "resources/shaders/effect_shape.gdshader",
    ROOT / "resources/shaders/effect_ground.gdshader",
    ROOT / "resources/shaders/effect_sign.gdshader",
    ROOT / "resources/shaders/weapon_forming.gdshaderinc",
    ROOT / "resources/shaders/weapon_outline.gdshader",
    ROOT / "docs/enemies.md",
    ROOT / "ai/tasks/approach.gd",
    ROOT / "ai/tasks/chat.gd",
    ROOT / "ai/tasks/circle.gd",
    ROOT / "ai/tasks/enemy_action.gd",
    ROOT / "ai/tasks/feint.gd",
    ROOT / "ai/tasks/flank.gd",
    ROOT / "ai/tasks/flee.gd",
    ROOT / "ai/tasks/give_up.gd",
    ROOT / "ai/tasks/go_home.gd",
    ROOT / "ai/tasks/guard_leader.gd",
    ROOT / "ai/tasks/hold.gd",
    ROOT / "ai/tasks/hop.gd",
    ROOT / "ai/tasks/knows.gd",
    ROOT / "ai/tasks/notice.gd",
    ROOT / "ai/tasks/search.gd",
    ROOT / "ai/tasks/seek.gd",
    ROOT / "ai/tasks/shelter.gd",
    ROOT / "ai/tasks/stand.gd",
    ROOT / "ai/tasks/strike.gd",
    ROOT / "ai/tasks/stroll.gd",
    ROOT / "ai/tasks/taunt.gd",
    ROOT / "ai/trees/calm.tres",
    ROOT / "ai/trees/fight.tres",
    ROOT / "resources/enemies/families/beast.tres",
    ROOT / "resources/enemies/families/human.tres",
    ROOT / "resources/enemies/families/machine.tres",
    ROOT / "resources/enemies/families/masked.tres",
    ROOT / "resources/enemies/families/spirit.tres",
    ROOT / "resources/enemies/manners/blade.tres",
    ROOT / "resources/enemies/manners/cinder.tres",
    ROOT / "resources/enemies/manners/lancer.tres",
    ROOT / "resources/enemies/manners/mirage.tres",
    ROOT / "resources/enemies/manners/noct.tres",
    ROOT / "resources/enemies/manners/plain.tres",
    ROOT / "resources/enemies/manners/rifle.tres",
    ROOT / "resources/enemies/manners/rook.tres",
    ROOT / "resources/enemies/manners/sovra.tres",
    ROOT / "resources/enemies/manners/thorn.tres",
    ROOT / "resources/enemies/manners/vesk.tres",
    ROOT / "resources/enemies/manners/wisp.tres",
    ROOT / "resources/enemies/masked/cinder.tres",
    ROOT / "resources/enemies/masked/mirage.tres",
    ROOT / "resources/enemies/masked/noct.tres",
    ROOT / "resources/enemies/masked/rook.tres",
    ROOT / "resources/enemies/masked/sovra.tres",
    ROOT / "resources/enemies/masked/sovra_guard.tres",
    ROOT / "resources/enemies/masked/thorn.tres",
    ROOT / "resources/enemies/masked/trooper_blade.tres",
    ROOT / "resources/enemies/masked/trooper_glaive.tres",
    ROOT / "resources/enemies/masked/trooper_rifle.tres",
    ROOT / "resources/enemies/masked/trooper_squad.tres",
    ROOT / "resources/enemies/masked/vesk.tres",
    ROOT / "resources/enemies/masked/vesk_squad.tres",
    ROOT / "resources/enemies/masked/wisp.tres",
    ROOT / "resources/enemies/placeholders/brute.tres",
    ROOT / "resources/enemies/placeholders/flyer.tres",
    ROOT / "resources/enemies/placeholders/grunt.tres",
    ROOT / "resources/enemies/placeholders/hound.tres",
    ROOT / "resources/enemies/placeholders/mender.tres",
    ROOT / "resources/enemies/placeholders/mixed_camp.tres",
    ROOT / "resources/enemies/placeholders/shooter.tres",
    ROOT / "resources/enemies/placeholders/warden.tres",
    ROOT / "resources/enemies/ranks/boss.tres",
    ROOT / "resources/enemies/ranks/common.tres",
    ROOT / "resources/enemies/ranks/elite.tres",
    ROOT / "resources/enemies/roles/flying.tres",
    ROOT / "resources/enemies/roles/heavy.tres",
    ROOT / "resources/enemies/roles/melee.tres",
    ROOT / "resources/enemies/roles/ranged.tres",
    ROOT / "resources/enemies/roles/skirmisher.tres",
    ROOT / "resources/enemies/roles/support.tres",
    ROOT / "resources/enemies/sizes/armored.tres",
    ROOT / "resources/enemies/sizes/large.tres",
    ROOT / "resources/enemies/sizes/medium.tres",
    ROOT / "resources/enemies/sizes/small.tres",
    ROOT / "resources/enemies/training_sentinel.tres",
    ROOT / "scenes/enemies/character_enemy.tscn",
    ROOT / "scenes/enemies/enemy_test_ground.tscn",
    ROOT / "scenes/enemies/placeholder_enemy.tscn",
    ROOT / "scripts/enemies/camp_ground.gd",
    ROOT / "scripts/enemies/character_enemy.gd",
    ROOT / "scripts/enemies/enemy.gd",
    ROOT / "scripts/enemies/enemy_attack.gd",
    ROOT / "scripts/enemies/enemy_camp.gd",
    ROOT / "scripts/enemies/enemy_data.gd",
    ROOT / "scripts/enemies/enemy_director.gd",
    ROOT / "scripts/enemies/enemy_family.gd",
    ROOT / "scripts/enemies/enemy_group.gd",
    ROOT / "scripts/enemies/enemy_manner.gd",
    ROOT / "scripts/enemies/enemy_mind.gd",
    ROOT / "scripts/enemies/enemy_mover.gd",
    ROOT / "scripts/enemies/enemy_overlay.gd",
    ROOT / "scripts/enemies/enemy_patch.gd",
    ROOT / "scripts/enemies/enemy_rank.gd",
    ROOT / "scripts/enemies/enemy_role.gd",
    ROOT / "scripts/enemies/enemy_scaling.gd",
    ROOT / "scripts/enemies/enemy_senses.gd",
    ROOT / "scripts/enemies/enemy_shot.gd",
    ROOT / "scripts/enemies/enemy_size.gd",
    ROOT / "scripts/enemies/enemy_spawner.gd",
    ROOT / "scripts/enemies/enemy_test_ground.gd",
    ROOT / "scripts/enemies/enemy_warning.gd",
    ROOT / "scripts/enemies/world_camps.gd",
    ROOT / "scripts/enemies/placeholder_enemy.gd",
    ROOT / "tests/godot/enemy_tests.gd",
    ROOT / "scripts/enemies/enemy_weapon.gd",
    ROOT / "scripts/enemies/enemy_weapon_attack.gd",
    ROOT / "assets/animations/enemy_arms.res",
    ROOT / "assets/weapons/enemies/cinder_launcher.glb",
    ROOT / "assets/weapons/enemies/mirage_ring.glb",
    ROOT / "assets/weapons/enemies/noct_blades.glb",
    ROOT / "assets/weapons/enemies/rook_mace.glb",
    ROOT / "assets/weapons/enemies/rook_shield.glb",
    ROOT / "assets/weapons/enemies/sovra_greatblade.glb",
    ROOT / "assets/weapons/enemies/thorn_crossbow.glb",
    ROOT / "assets/weapons/enemies/trooper_blade.glb",
    ROOT / "assets/weapons/enemies/trooper_glaive.glb",
    ROOT / "assets/weapons/enemies/trooper_rifle.glb",
    ROOT / "assets/weapons/enemies/vesk_scythe.glb",
    ROOT / "assets/weapons/enemies/wisp_fan.glb",
    ROOT / "resources/enemies/weapons/cinder_launcher.tres",
    ROOT / "resources/enemies/weapons/mirage_ring.tres",
    ROOT / "resources/enemies/weapons/noct_blades.tres",
    ROOT / "resources/enemies/weapons/rook_mace.tres",
    ROOT / "resources/enemies/weapons/sovra_greatblade.tres",
    ROOT / "resources/enemies/weapons/thorn_crossbow.tres",
    ROOT / "resources/enemies/weapons/trooper_blade.tres",
    ROOT / "resources/enemies/weapons/trooper_glaive.tres",
    ROOT / "resources/enemies/weapons/trooper_rifle.tres",
    ROOT / "resources/enemies/weapons/vesk_scythe.tres",
    ROOT / "resources/enemies/weapons/wisp_fan.tres",
    ROOT / "tools/character_motion/enemy_weapons.py",
    ROOT / "tools/character_motion/enemy_clips.py",
    ROOT / "tools/fit_enemy_motion.gd",
    ROOT / "tests/godot/enemy_weapon_tests.gd",
    ROOT / "docs/enemy_weapons.md",
    ROOT / "assets/vegetation/generated/grass_clump.tscn",
    ROOT / "assets/vegetation/generated/tree_broadleaf_a.tscn",
    ROOT / "tests/godot/vegetation_tests.gd",
    ROOT / "AGENTS.md",
    ROOT / "ASSET_LICENSES.md",
)
TEXT_EXTENSIONS = {".md", ".gd", ".cfg", ".godot", ".py", ".tscn", ".tres", ".yml"}
ARABIC_PATTERN = re.compile(r"[\u0600-\u06FF]")


def fail(message: str) -> int:
    print(f"ERROR: {message}", file=sys.stderr)
    return 1


def validate_input_actions(project_text: str) -> str | None:
    for action in REQUIRED_INPUT_ACTIONS:
        block = re.search(
            rf"^{re.escape(action)}=\{{(.*?)^\}}",
            project_text,
            flags=re.MULTILINE | re.DOTALL,
        )
        if block is None:
            return f"Required Input Map action is missing: {action}"
        if "events" not in block.group(1) or "Object(InputEvent" not in block.group(1):
            return f"Input Map action has no configured event: {action}"
    return None


def validate_english_only() -> str | None:
    for path in ROOT.rglob("*"):
        if not path.is_file() or path.suffix.lower() not in TEXT_EXTENSIONS:
            continue
        if ".git" in path.parts or ".godot" in path.parts:
            continue
        try:
            content = path.read_text(encoding="utf-8")
        except UnicodeDecodeError:
            continue
        if ARABIC_PATTERN.search(content):
            return f"Arabic text found in project file: {path.relative_to(ROOT)}"
    return None


def main() -> int:
    if not PROJECT_FILE.is_file():
        return fail("project.godot is missing.")

    project_text = PROJECT_FILE.read_text(encoding="utf-8")

    if 'config/features=PackedStringArray("4.8")' not in project_text:
        return fail("The project is not configured for Godot 4.8.")

    main_scene_match = re.search(
        r'^run/main_scene="([^"]+)"$',
        project_text,
        flags=re.MULTILINE,
    )
    if main_scene_match is None:
        return fail("The main scene is not configured.")

    main_scene = main_scene_match.group(1)
    if main_scene != EXPECTED_MAIN_SCENE:
        return fail(f"Unexpected main scene: {main_scene}")

    main_scene_path = ROOT / main_scene.removeprefix("res://")
    if not main_scene_path.is_file():
        return fail(f"Main scene does not exist: {main_scene}")

    if '3d/physics_engine="Jolt Physics"' not in project_text:
        return fail("The built-in Jolt Physics backend is not selected.")

    plugin_path = "res://addons/world_region_builder/plugin.cfg"
    terrain_plugin_path = "res://addons/terrain_3d/plugin.cfg"
    procedural_terrain_plugin_path = "res://addons/procedural_terrain_generator/plugin.cfg"
    phantom_camera_plugin_path = "res://addons/phantom_camera/plugin.cfg"
    enabled_plugins = re.search(
        r"^enabled=PackedStringArray\((.*?)\)$",
        project_text,
        flags=re.MULTILINE,
    )
    if enabled_plugins is None or plugin_path not in enabled_plugins.group(1):
        return fail("World Region Builder is not enabled in project.godot.")
    if terrain_plugin_path not in enabled_plugins.group(1):
        return fail("Terrain3D is not enabled in project.godot.")
    if procedural_terrain_plugin_path not in enabled_plugins.group(1):
        return fail("Procedural Terrain Generator is not enabled in project.godot.")
    if phantom_camera_plugin_path not in enabled_plugins.group(1):
        return fail("Phantom Camera is not enabled in project.godot.")
    if "PhantomCameraManager=\"*res://addons/phantom_camera/scripts/managers/phantom_camera_manager.gd\"" not in project_text:
        return fail("The Phantom Camera manager autoload is missing from project.godot.")

    input_error = validate_input_actions(project_text)
    if input_error is not None:
        return fail(input_error)

    for path in REQUIRED_PATHS:
        if not path.is_file():
            return fail(f"Required project file is missing: {path.relative_to(ROOT)}")

    plugin_config = (ROOT / "addons/world_region_builder/plugin.cfg").read_text(
        encoding="utf-8"
    )
    if 'name="World Region Builder"' not in plugin_config:
        return fail("World Region Builder plugin metadata is missing its name.")

    terrain_scene_path = ROOT / "scenes/world/regions/validation_meadow.tscn"
    terrain_scene = terrain_scene_path.read_text(encoding="utf-8")
    if 'type="Terrain3D"' not in terrain_scene:
        return fail("The validation region does not contain a real Terrain3D node.")
    if 'path="res://resources/terrain/validation_meadow/assets.tres"' not in terrain_scene:
        return fail("The validation region is missing its external Terrain3D asset list.")
    if 'path="res://resources/terrain/validation_meadow/material.tres"' not in terrain_scene:
        return fail("The validation region is missing its external Terrain3D material.")
    # Mode 1 is the default, which a scene does not store.
    if re.search(r"(?m)^collision_mode\s*=\s*[^1\s]", terrain_scene):
        return fail("The validation region must build its Terrain3D collision around the camera (mode 1).")

    terrain_data_directory = ROOT / "resources/terrain/validation_meadow/data"
    if not terrain_data_directory.is_dir() or not any(terrain_data_directory.iterdir()):
        return fail("The validation region has no persisted Terrain3D map data.")

    world_scene = (ROOT / "scenes/world/world.tscn").read_text(encoding="utf-8")
    if 'path="res://scenes/world/regions/validation_meadow.tscn"' not in world_scene:
        return fail("The main world scene does not instance validation_meadow.")
    if 'path="res://scenes/player/player.tscn"' not in world_scene:
        return fail("The main world scene does not instance the player scene.")
    if 'name="Actors"' not in world_scene or 'name="PlayerSpawnPoint"' not in world_scene:
        return fail("The main world scene is missing the Actors container or spawn marker.")
    if 'position = Vector3(131, 0, 146)' not in world_scene:
        return fail("PlayerSpawnPoint must lie in the near-flat meadow beside the house.")

    region_template = (
        ROOT / "scenes/world/regions/region_template.tscn"
    ).read_text(encoding="utf-8")
    for node_name in (
        "TerrainRoot",
        "VegetationRoot",
        "StructuresRoot",
        "PropsRoot",
        "EnvironmentEffectsRoot",
    ):
        if f'name="{node_name}"' not in region_template:
            return fail(f"Region template is missing the {node_name} node.")

    player_scene = (ROOT / "scenes/player/player.tscn").read_text(encoding="utf-8")
    for required_fragment in (
        'type="CharacterBody3D"',
        'path="res://scripts/player/player_controller.gd"',
        'path="res://scripts/player/third_person_camera_rig.gd"',
        'path="res://resources/player/default_player_movement.tres"',
        'path="res://scripts/player/player_animator.gd"',
        'path="res://assets/characters/anime_girl/anime_girl.scn"',
        'name="CollisionShape3D"',
        'name="CameraRig"',
        'path="res://addons/phantom_camera/scripts/phantom_camera/phantom_camera_3d.gd"',
        'name="PhantomCamera3D"',
        'name="PhantomCameraHost"',
    ):
        if required_fragment not in player_scene:
            return fail(f"The player scene is missing required component: {required_fragment}")

    controller_script = (ROOT / "scripts/player/player_controller.gd").read_text(
        encoding="utf-8"
    )
    for action in (
        "move_forward",
        "move_backward",
        "move_left",
        "move_right",
        "jump",
        "sprint",
        "crouch",
    ):
        if f'"{action}"' not in controller_script:
            return fail(f"The player controller does not use the {action} Input Map action.")
    if "_try_step_up(" not in controller_script or "step_height" not in controller_script:
        return fail("The player controller is missing its configurable low-step handling.")
    if 'get_surface_height' not in controller_script:
        return fail("Player spawn height must use Terrain3D rendered surface height.")

    camera_script = (ROOT / "scripts/player/third_person_camera_rig.gd").read_text(
        encoding="utf-8"
    )
    for action in (
        "camera_zoom_in",
        "camera_zoom_out",
        "camera_reset",
        "pause_game",
        "camera_look_left",
        "camera_look_right",
        "camera_look_up",
        "camera_look_down",
    ):
        if f'"{action}"' not in camera_script:
            return fail(f"The camera rig does not use the {action} Input Map action.")

    scene_files = list((ROOT / "scenes").rglob("*.tscn"))
    for scene_file in scene_files:
        scene_text = scene_file.read_text(encoding="utf-8")
        for resource_path in re.findall(r'path="res://([^"]+)"', scene_text):
            referenced_path = ROOT / resource_path
            if not referenced_path.exists():
                return fail(
                    f"Missing scene resource {resource_path} referenced by "
                    f"{scene_file.relative_to(ROOT)}"
                )

    language_error = validate_english_only()
    if language_error is not None:
        return fail(language_error)

    print("Project structure validation passed.")
    print(f"Main scene: {main_scene}")
    print(f"Scenes checked: {len(scene_files)}")
    print(f"Input actions checked: {len(REQUIRED_INPUT_ACTIONS)}")
    print("Terrain3D validation scene, persisted data, and collision near the camera are present.")
    print("Player scene, controller, low-step helper, tuning resource, spawn marker, and camera rig are present.")
    print("Project text is English-only.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
