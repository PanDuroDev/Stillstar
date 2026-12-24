extends SceneTree
## Headless physics checks for the player on the persisted Procedural Terrain Generator region.

const PlayerController = preload("res://scripts/player/player_controller.gd")
const Animator = preload("res://scripts/player/player_animator.gd")
const CameraRig = preload("res://scripts/player/third_person_camera_rig.gd")
const MOVEMENT_CONFIG_PATH := "res://resources/player/default_player_movement.tres"
const PLAYER_SCENE_PATH := "res://scenes/player/player.tscn"
const WORLD_SCENE_PATH := "res://scenes/world/world.tscn"
const TERRAIN_EXTENSION_PATH := "res://addons/terrain_3d/terrain.gdextension"
const SPAWN_X := 131.0
const SPAWN_Z := 146.0

var _assertion_count := 0
var _failure_count := 0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	_test_movement_configuration()
	_test_horizontal_velocity_math()
	_test_camera_pitch_clamp()
	_test_animation_selection()
	_test_gaits()
	_test_jump_forgiveness_and_gravity_curve()
	_test_swimming_rules()
	_test_player_scene_contract()
	await _test_coat_cloth()
	await _test_world_composition_and_runtime_movement()

	print(
		"Player controller and terrain integration tests: %d assertions, %d failures."
		% [_assertion_count, _failure_count]
	)
	quit(0 if _failure_count == 0 else 1)


func _expect(condition: bool, description: String) -> void:
	_assertion_count += 1
	if condition:
		return
	_failure_count += 1
	printerr("FAIL: " + description)


func _wait_physics_frames(frame_count: int) -> void:
	for _frame in range(frame_count):
		await physics_frame


func _surface_height(data: Object, x: float, z: float) -> float:
	return float(data.call("get_surface_height", Vector3(x, 0.0, z)))


func _surface_slope_degrees(data: Object, x: float, z: float) -> float:
	var normal: Vector3 = data.call("get_normal", Vector3(x, 0.0, z))
	if not is_finite(normal.x) or not is_finite(normal.y) or not is_finite(normal.z):
		return INF
	if normal.length_squared() < 0.0001:
		return INF
	return rad_to_deg(acos(clampf(normal.normalized().dot(Vector3.UP), -1.0, 1.0)))


func _place_player_on_surface(
	player: CharacterBody3D,
	data: Object,
	x: float,
	z: float,
	clearance: float = 0.12
) -> void:
	var surface := _surface_height(data, x, z)
	player.velocity = Vector3.ZERO
	player.global_position = Vector3(x, surface + clearance, z)


func _ground_error(player: CharacterBody3D, data: Object) -> float:
	var surface := _surface_height(data, player.global_position.x, player.global_position.z)
	return player.global_position.y - surface


func _horizontal_distance(from: Vector3, to: Vector3) -> float:
	return Vector2(to.x - from.x, to.z - from.z).length()


func _release_movement_actions() -> void:
	for action in [
		"move_forward",
		"move_backward",
		"move_left",
		"move_right",
		"sprint",
		"crouch",
		"jump",
	]:
		Input.action_release(action)


func _test_movement_configuration() -> void:
	var config := ResourceLoader.load(MOVEMENT_CONFIG_PATH) as PlayerMovementConfig
	_expect(config != null, "The default movement tuning resource must load.")
	if config == null:
		return

	_expect(config.is_valid(), "Default movement tuning values must be valid.")
	_expect(is_equal_approx(config.speed_for(false, false), 4.5), "Walking speed must use the configured value.")
	_expect(is_equal_approx(config.speed_for(false, true), 7.0), "Sprinting speed must use the configured value.")
	_expect(is_equal_approx(config.speed_for(true, true), 2.2), "Crouching must take priority over sprinting.")
	_expect(config.crouching_height < config.standing_height, "Crouch height must be lower than standing height.")
	_expect(is_equal_approx(config.floor_snap_length, 0.35), "The configured floor snap distance must remain 0.35 m.")
	_expect(is_equal_approx(config.step_height, 0.35), "The configured low-step allowance must remain 0.35 m.")
	_expect(config.respawn_height < 0.0, "The fall-recovery height must sit below the terrain.")
	var invalid_respawn := config.duplicate() as PlayerMovementConfig
	invalid_respawn.respawn_height = 5.0
	_expect(not invalid_respawn.is_valid(), "A fall-recovery height above ground must be rejected.")
	_expect(PlayerController.should_respawn(-41.0, -40.0), "Falling past the recovery height must respawn the player.")
	_expect(not PlayerController.should_respawn(2.0, -40.0), "Standing on the terrain must not respawn the player.")


func _test_horizontal_velocity_math() -> void:
	var accelerated := PlayerController.calculate_horizontal_velocity(
		Vector3.ZERO,
		Vector3(0.0, 0.0, -1.0),
		5.0,
		10.0,
		20.0,
		0.1
	)
	_expect(is_equal_approx(accelerated.z, -1.0), "Horizontal acceleration must approach the target deterministically.")

	var diagonal := PlayerController.calculate_horizontal_velocity(
		Vector3.ZERO,
		Vector3(1.0, 0.0, -1.0).normalized(),
		5.0,
		10.0,
		20.0,
		1.0
	)
	_expect(diagonal.length() <= 5.001, "Diagonal input must not exceed the configured maximum speed.")

	var decelerated := PlayerController.calculate_horizontal_velocity(
		Vector3(0.0, 0.0, -2.0),
		Vector3.ZERO,
		5.0,
		10.0,
		20.0,
		0.1
	)
	_expect(decelerated.is_zero_approx(), "No-input movement must decelerate to rest.")

	_expect(
		is_equal_approx(
			PlayerController.calculate_vertical_velocity(0.0, true, false, true, 9.8, 5.0, 1.0 / 60.0),
			5.0
		),
		"Jump input while grounded and standing must apply the configured upward velocity."
	)
	_expect(
		is_zero_approx(
			PlayerController.calculate_vertical_velocity(0.0, true, true, true, 9.8, 5.0, 1.0 / 60.0)
		),
		"Crouching must suppress jumping."
	)
	_expect(
		is_equal_approx(
			PlayerController.calculate_vertical_velocity(0.0, false, false, false, 9.8, 5.0, 1.0 / 60.0),
			-9.8 / 60.0
		),
		"Gravity must be applied while airborne."
	)


func _test_animation_selection() -> void:
	_expect(Animator.select_animation(0.0, false, false) == &"Idle", "Standing still must play idle.")
	_expect(Animator.select_animation(1.5, false, false) == &"Walk", "Slow movement must play walk.")
	_expect(Animator.select_animation(4.5, false, false) == &"Jog_Fwd", "Default movement must play jog.")
	_expect(Animator.select_animation(7.0, false, false) == &"Sprint", "Sprinting must play sprint.")
	_expect(Animator.select_animation(0.0, true, false) == &"Crouch_Idle", "Crouching still must play crouch idle.")
	_expect(Animator.select_animation(2.2, true, false) == &"Crouch_Fwd", "Crouch movement must play crouch walk.")
	_expect(Animator.select_animation(7.0, false, true) == &"Jump", "Being airborne must play the jump pose.")
	_expect(Animator.select_animation(3.0, false, true, true) == &"Swim_Fwd", "Moving in deep water must play the swim stroke.")
	_expect(Animator.select_animation(0.0, false, true, true) == &"Swim_Idle", "Resting in deep water must tread water.")
	_expect(is_equal_approx(Animator.playback_speed(&"Idle", 3.0), 1.0), "Idle must play at normal speed.")
	_expect(
		Animator.playback_speed(&"Sprint", 7.0) > Animator.playback_speed(&"Sprint", 6.5),
		"Gaits must scale to the actual ground speed."
	)


## The everyday run must stay compact, and each foot must be down when its step sounds.
func _test_gaits() -> void:
	var character := (load("res://assets/characters/anime_girl/anime_girl.scn") as PackedScene).instantiate()
	root.add_child(character)
	var player := character.get_node("AnimationPlayer") as AnimationPlayer
	var skeleton := character.get_node("Skeleton3D") as Skeleton3D
	var feet := [skeleton.find_bone("J_Bip_L_Foot"), skeleton.find_bone("J_Bip_R_Foot")]
	for gait: StringName in [&"Walk", &"Jog_Fwd", &"Sprint", &"Sword_Run", &"Great_Run", &"Pistol_Run", &"Rifle_Run"]:
		var landings: Vector2 = Animator.LANDINGS.get(gait, Animator.LANDINGS[&"Jog_Fwd"])
		player.play(gait)
		var length := player.current_animation_length
		var gap := 0.0
		var lowest := INF
		for index in range(48):
			player.seek(length * index / 48.0, true)
			var left := skeleton.get_bone_global_pose(feet[0]).origin
			var right := skeleton.get_bone_global_pose(feet[1]).origin
			gap = maxf(gap, absf(left.z - right.z))
			lowest = minf(lowest, minf(left.y, right.y))
		_expect(gap < 0.95, "The legs must not open wide in %s, found %.2f m." % [gait, gap])
		for foot in range(2):
			player.seek(length * landings[foot], true)
			var height := skeleton.get_bone_global_pose(feet[foot]).origin.y - lowest
			_expect(height < 0.035, "A foot must be down when its step sounds in %s, found %.2f m." % [gait, height])
			_expect_planted(player, skeleton, gait, foot, landings[foot])
	var steps_apart: float = Animator.GAIT_SPEEDS[&"Jog_Fwd"] * player.get_animation(&"Jog_Fwd").length / 2.0
	_expect(absf(steps_apart - 1.25) < 0.15, "The everyday step must stay near 1.25 m, found %.2f m." % steps_apart)
	character.free()


## The toes must stay on one spot of the ground while they carry the body.
func _expect_planted(player: AnimationPlayer, skeleton: Skeleton3D, gait: StringName, foot: int, landing: float) -> void:
	var toes := skeleton.find_bone(["J_Bip_L_ToeBase", "J_Bip_R_ToeBase"][foot])
	var length := player.current_animation_length
	var speed: float = Animator.GAIT_SPEEDS.get(gait, Animator.GAIT_SPEEDS[&"Jog_Fwd"])
	var back := INF
	var front := -INF
	for index in range(7):
		var later := 0.16 * index / 6.0
		player.seek(length * fposmod(landing + later, 1.0), true)
		var place := skeleton.get_bone_global_pose(toes).origin.z + speed * later * length
		back = minf(back, place)
		front = maxf(front, place)
	_expect(front - back < 0.03, "A planted foot must not slide in %s, found %.3f m." % [gait, front - back])


func _test_camera_pitch_clamp() -> void:
	_expect(
		is_equal_approx(CameraRig.clamp_pitch_degrees(-90.0, -55.0, 35.0), -55.0),
		"Camera pitch must clamp at its lower limit."
	)
	_expect(
		is_equal_approx(CameraRig.clamp_pitch_degrees(90.0, -55.0, 35.0), 35.0),
		"Camera pitch must clamp at its upper limit."
	)
	_expect(
		is_equal_approx(CameraRig.clamp_pitch_degrees(10.0, -55.0, 35.0), 10.0),
		"Camera pitch inside the limits must remain unchanged."
	)
	_expect(
		is_equal_approx(CameraRig.step_zoom_distance(4.5, -1.0, 0.75, 2.0, 8.0), 3.75),
		"One zoom-in wheel event must move the camera a whole zoom step closer."
	)
	_expect(
		is_equal_approx(CameraRig.step_zoom_distance(7.5, 1.0, 0.75, 2.0, 8.0), 8.0),
		"Zooming out must stop at the maximum distance."
	)
	_expect(
		is_equal_approx(CameraRig.step_zoom_distance(2.2, -1.0, 0.75, 2.0, 8.0), 2.0),
		"Zooming in must stop at the minimum distance."
	)
	var orbit := CameraRig.apply_stick_look(0.0, -12.0, Vector2(1.0, -1.0), 150.0, 0.1, -55.0, 35.0)
	_expect(is_equal_approx(orbit.x, -15.0), "Pushing the right stick right must orbit the camera like moving the mouse right.")
	_expect(is_equal_approx(orbit.y, 3.0), "Pushing the right stick up must raise the camera view.")
	orbit = CameraRig.apply_stick_look(0.0, 30.0, Vector2(0.0, -1.0), 150.0, 1.0, -55.0, 35.0)
	_expect(is_equal_approx(orbit.y, 35.0), "Stick look must respect the camera pitch limits.")


func _test_jump_forgiveness_and_gravity_curve() -> void:
	_expect(
		PlayerController.resolve_jump_requested(0.1, 0.1, false, false),
		"A buffered jump must fire while the coyote timer is still active in the air."
	)
	_expect(
		PlayerController.resolve_jump_requested(0.1, 0.0, true, false),
		"A buffered jump must fire when grounded."
	)
	_expect(
		not PlayerController.resolve_jump_requested(0.0, 0.1, false, false),
		"A jump must not fire without a buffered request."
	)
	_expect(
		not PlayerController.resolve_jump_requested(0.1, 0.1, true, true),
		"Crouching must suppress buffered and coyote jumps."
	)
	_expect(
		is_zero_approx(PlayerController.decay_timer(0.05, 0.1)),
		"Timers must not become negative."
	)

	var falling := PlayerController.calculate_vertical_velocity(
		-1.0, false, false, false, 9.8, 5.0, 0.1, 1.5
	)
	var expected_falling := -1.0 - 9.8 * 1.5 * 0.1
	_expect(
		is_equal_approx(falling, expected_falling),
		"Descending motion must use the heavier fall-gravity multiplier."
	)

	var cut := PlayerController.calculate_vertical_velocity(
		4.0, false, false, false, 9.8, 5.0, 0.0, 1.0, true, 0.5
	)
	_expect(is_equal_approx(cut, 2.0), "Releasing jump early must halve the upward velocity.")

	var airborne := PlayerController.calculate_horizontal_velocity(
		Vector3.ZERO, Vector3(0.0, 0.0, -1.0), 5.0, 10.0, 20.0, 0.1, 0.5
	)
	_expect(
		is_equal_approx(airborne.z, -0.5),
		"Air control must scale horizontal acceleration while airborne."
	)


func _test_swimming_rules() -> void:
	_expect(PlayerController.resolve_swimming(false, 1.4, 1.35, true), "Deep water must lift the player off the ground.")
	_expect(not PlayerController.resolve_swimming(false, 1.2, 1.35, false), "Shallow water must be waded.")
	_expect(PlayerController.resolve_swimming(true, 1.2, 1.35, false), "Bobbing must not interrupt swimming.")
	_expect(not PlayerController.resolve_swimming(true, 1.2, 1.35, true), "Reaching the shore must end swimming.")
	_expect(not PlayerController.resolve_swimming(true, -INF, 1.35, false), "Dry land must end swimming.")
	_expect(PlayerController.calculate_buoyancy(-8.0, 3.0, 1.35, 0.1) > -8.0, "Water must slow a fall.")
	_expect(PlayerController.calculate_buoyancy(0.0, 3.0, 1.35, 0.1, true) < 0.0, "Diving must take the swimmer down.")
	_expect(PlayerController.calculate_buoyancy(0.0, 1.0, 1.35, 0.1) < 0.0, "A swimmer above the floating depth must sink.")


func _test_fly_mode(
	player: CharacterBody3D, terrain_data: Object, camera_rig: ThirdPersonCameraRig
) -> void:
	_place_player_on_surface(player, terrain_data, SPAWN_X, SPAWN_Z)
	camera_rig.set("_yaw", 0.0)
	camera_rig.set("_pitch", 0.0)
	camera_rig.call("_apply_orbit_rotation")
	var fly_mode := player.get_node("FlyMode") as FlyMode
	var start := player.global_position
	var shortcut := InputEventKey.new()
	shortcut.physical_keycode = KEY_G
	shortcut.pressed = true
	_expect(not shortcut.is_action_pressed("toggle_fly_mode", false, true), "G alone must not start flying.")
	shortcut.ctrl_pressed = true
	Input.parse_input_event(shortcut)
	await _wait_physics_frames(3)
	_expect(fly_mode.is_flying(), "Ctrl + G must start flying.")
	Input.action_press("move_forward")
	Input.action_press("jump")
	await _wait_physics_frames(60)
	Input.action_release("move_forward")
	Input.action_release("jump")
	_expect(player.global_position.y > start.y + 15.0, "Holding jump must climb while flying.")
	_expect(player.global_position.z < start.z - 15.0, "Flying must follow the view direction.")
	Input.action_press("crouch")
	await _wait_physics_frames(120)
	Input.action_release("crouch")
	_expect(_ground_error(player, terrain_data) > -0.05, "Flying must stay above the terrain.")
	fly_mode.toggle()
	await _wait_physics_frames(30)
	_expect(not fly_mode.is_flying() and player.is_on_floor(), "Ending flight must return to walking.")


## Swims from one shore of a pond to the other, then crosses a bridge on foot.
func _test_water_and_bridge(
	world: Node3D, player: CharacterBody3D, terrain_data: Object, camera_rig: ThirdPersonCameraRig
) -> void:
	var region := world.get_node("Regions/ValidationMeadow")
	var pond := region.get_node("EnvironmentEffectsRoot/Lake2") as WaterSurface
	_place_player_on_surface(player, terrain_data, pond.position.x - 36.0, pond.position.z)
	camera_rig.set("_yaw", -90.0)
	camera_rig.call("_apply_orbit_rotation")
	var swam := false
	var deepest := 0.0
	Input.action_press("move_forward")
	for _frame in range(1500):
		await physics_frame
		swam = swam or player.is_swimming()
		deepest = maxf(deepest, pond.global_position.y - player.global_position.y)
		if player.global_position.x > pond.position.x + 36.0:
			break
	Input.action_release("move_forward")
	var view := world.get_node("UnderwaterView") as UnderwaterView
	var diver := Camera3D.new()
	world.add_child(diver)
	diver.make_current()
	for depth in [1.0, -3.0]:
		diver.global_position = pond.global_position + Vector3.DOWN * depth
		await process_frame
		await process_frame
		_expect(view.is_submerged() == (depth > 0.0), "Water must fill the view only below the surface.")
	var weather := world.get_node("BiomeWeather")
	for area in [
		["Snowfall", Vector3(-211, 125, -1406)], ["Dust", Vector3(1376, 32, 1414)], ["", Vector3(112, 20, 128)],
	]:
		diver.global_position = area[1]
		# One area fades out completely while the next fades in.
		await create_timer(2.8).timeout
		for effect in ["Snowfall", "Dust"]:
			var is_active := (weather.get_node(^"Dust") as GPUParticles3D).emitting
			if effect == "Snowfall":
				is_active = (weather as BiomeWeather).snowfall > 0.02
			_expect(is_active == (effect == area[0]), "%s must match the ground below." % effect)
	diver.free()
	_expect(swam, "Crossing a pond must start swimming.")
	_expect(deepest < 1.7, "A swimmer must stay at the surface.")
	_expect(player.global_position.x > pond.position.x + 34.0, "The player must be able to leave the water on the far shore.")
	_expect(not player.is_swimming(), "Leaving the water must end swimming.")

	var bridge := region.get_node("StructuresRoot/Bridge0") as Node3D
	var across := bridge.global_basis.x
	var start := bridge.global_position - across * 14.0
	_place_player_on_surface(player, terrain_data, start.x, start.z)
	camera_rig.set("_yaw", rad_to_deg(atan2(-across.x, -across.z)))
	camera_rig.call("_apply_orbit_rotation")
	var highest := -INF
	Input.action_press("move_forward")
	for _frame in range(480):
		await physics_frame
		highest = maxf(highest, bridge.to_local(player.global_position).y)
	Input.action_release("move_forward")
	_expect(bridge.to_local(player.global_position).x > 10.0, "The player must be able to walk across a bridge.")
	_expect(highest > 1.0, "The player must walk on the bridge deck, not through it.")


func _test_player_scene_contract() -> void:
	var player_scene := ResourceLoader.load(PLAYER_SCENE_PATH) as PackedScene
	_expect(player_scene != null, "The player scene must load as a PackedScene.")
	if player_scene == null:
		return

	var player := player_scene.instantiate() as CharacterBody3D
	_expect(player != null, "The player scene root must be CharacterBody3D.")
	if player == null:
		return

	var collision := player.get_node_or_null("CollisionShape3D") as CollisionShape3D
	_expect(collision != null, "The player scene must provide a collision shape.")
	if collision != null:
		_expect(collision.shape is CapsuleShape3D, "The player collider must be a capsule.")

	for part in ["Body", "Face", "Hair"]:
		var mesh := player.get_node_or_null("VisualRoot/Character/Skeleton3D/" + part) as MeshInstance3D
		_expect(mesh != null and mesh.mesh != null and mesh.skin != null, "Missing skinned character part: " + part)
	_expect(player.has_node("VisualRoot/Character/Skeleton3D/SpringBones"), "The character hair must have spring bones.")
	var animations := player.get_node_or_null("VisualRoot/Character/AnimationPlayer") as AnimationPlayer
	_expect(animations != null, "The character must provide its animation player.")
	if animations != null:
		for animation in ["Idle", "Walk", "Jog_Fwd", "Sprint", "Crouch_Idle", "Crouch_Fwd", "Jump", "Jump_Land", "Swim_Fwd", "Swim_Idle"]:
			_expect(animations.has_animation(animation), "Missing character animation: " + animation)
			if animations.has_animation(animation):
				var looped := animations.get_animation(animation).loop_mode == Animation.LOOP_LINEAR
				_expect(looped == (animation != "Jump_Land"), "Only the landing must play once: " + animation)
	_expect(player.get_node_or_null("CameraRig/PhantomCamera3D") != null, "The follow camera must be driven by a Phantom Camera rig.")
	_expect(
		player.get_node_or_null("CameraRig/PhantomCamera3D").get_script().resource_path
		== "res://addons/phantom_camera/scripts/phantom_camera/phantom_camera_3d.gd",
		"The camera rig node must use the pinned Phantom Camera script."
	)
	_expect(player.get_node_or_null("CameraRig/Camera3D") is Camera3D, "The render camera must live under the camera rig.")
	_expect(player.get_node_or_null("CameraRig/Camera3D/PhantomCameraHost") != null, "Phantom Camera requires a host node under the camera.")
	player.free()


## The coat must swing, yet stay outside the legs and hold its size, long after it has settled.
func _test_coat_cloth() -> void:
	var character := (
		load("res://assets/characters/anime_girl/anime_girl.scn") as PackedScene
	).instantiate() as Node3D
	root.add_child(character)
	var skeleton := character.get_node(^"Skeleton3D") as Skeleton3D
	var cloth := skeleton.get_node_or_null(^"CoatCloth") as CoatCloth
	_expect(cloth != null, "The character must have a coat that moves as cloth.")
	if cloth == null:
		character.free()
		return
	var animations := character.get_node(^"AnimationPlayer") as AnimationPlayer
	@warning_ignore("integer_division")
	var hem_row := cloth.rest_points.size() / cloth.columns - 1
	# The animated pose and the cloth exist together only in this signal.
	var seen := {"closest": INF, "longest": 0.0, "low": INF, "high": -INF}
	var measure := func() -> void:
		for column in range(cloth.columns):
			var before := skeleton.get_bone_global_pose(
				skeleton.find_bone(CoatCloth.bone_name(1, column))
			).origin
			for row in range(2, hem_row + 1):
				var at := skeleton.get_bone_global_pose(
					skeleton.find_bone(CoatCloth.bone_name(row, column))
				).origin
				seen.longest = maxf(seen.longest, at.distance_to(before))
				before = at
				for side: String in ["L", "R"]:
					var thigh := skeleton.get_bone_global_pose(
						skeleton.find_bone("J_Bip_%s_UpperLeg" % side)
					).origin
					var knee := skeleton.get_bone_global_pose(
						skeleton.find_bone("J_Bip_%s_LowerLeg" % side)
					).origin
					var nearest := Geometry3D.get_closest_point_to_segment(at, thigh.lerp(knee, 0.3), knee)
					seen.closest = minf(seen.closest, nearest.distance_to(at))
		var hem := skeleton.get_bone_global_pose(
			skeleton.find_bone(CoatCloth.bone_name(hem_row, 0))
		).origin
		seen.low = minf(seen.low, hem.z)
		seen.high = maxf(seen.high, hem.z)
	for clip: StringName in [&"Idle", &"Sprint"]:
		animations.play(clip)
		await _wait_physics_frames(90)
		skeleton.skeleton_updated.connect(measure)
		await _wait_physics_frames(120)
		skeleton.skeleton_updated.disconnect(measure)
		_expect(seen.closest > 0.06, "%s must keep the coat outside the legs (%.3f m)." % [clip, seen.closest])
		_expect(seen.longest < 0.16, "%s must not stretch the coat (%.3f m)." % [clip, seen.longest])
	_expect(seen.high - seen.low > 0.02, "The hem must swing with the steps.")
	character.free()


func _test_world_composition_and_runtime_movement() -> void:
	if not ClassDB.class_exists("Terrain3D"):
		var extension_path := ProjectSettings.globalize_path(TERRAIN_EXTENSION_PATH)
		var load_status: int = GDExtensionManager.load_extension(extension_path)
		_expect(
			load_status == 0 or load_status == 2,
			"Terrain3D native extension must load before world integration tests."
		)
		if load_status != 0 and load_status != 2:
			return

	var world_scene := ResourceLoader.load(WORLD_SCENE_PATH) as PackedScene
	_expect(world_scene != null, "The composed main world must load.")
	if world_scene == null:
		return

	var world := world_scene.instantiate() as Node3D
	_expect(world != null, "The main world root must be Node3D.")
	if world == null:
		return

	root.add_child(world)
	await process_frame
	await _wait_physics_frames(8)

	var spawn_point := world.get_node_or_null("Actors/PlayerSpawnPoint") as Marker3D
	var player := world.get_node_or_null("Actors/Player") as CharacterBody3D
	var terrain := world.get_node_or_null("Regions/ValidationMeadow/TerrainRoot/Terrain3D")
	_expect(spawn_point != null, "World composition must include a deliberate PlayerSpawnPoint.")
	_expect(player != null, "World composition must instance the player under Actors.")
	_expect(terrain != null, "The player must be composed with the Terrain3D validation region.")
	if spawn_point == null or player == null or terrain == null:
		world.queue_free()
		await process_frame
		return

	_expect(
		int(terrain.get("collision_mode")) == 1,
		"The ground must be solid around the camera; the whole world at once takes too much memory."
	)
	_expect(
		absf(spawn_point.global_position.x - SPAWN_X) < 0.01
		and absf(spawn_point.global_position.z - SPAWN_Z) < 0.01,
		"The spawn marker must sit at the center of the designated near-flat plain."
	)

	var terrain_data: Object = terrain.get("data") as Object
	_expect(terrain_data != null, "The Terrain3D data resource must be available at runtime.")
	if terrain_data == null:
		world.queue_free()
		await process_frame
		return

	var spawn_surface := _surface_height(terrain_data, SPAWN_X, SPAWN_Z)
	var spawn_slope := _surface_slope_degrees(terrain_data, SPAWN_X, SPAWN_Z)
	_expect(is_finite(spawn_surface), "The selected spawn marker must lie inside rendered Terrain3D surface data.")
	_expect(spawn_slope <= 2.0, "The spawn marker must be inside the near-flat plain (<=2 degrees).")

	var semi_flat_slope_a := _surface_slope_degrees(terrain_data, 199.68, 38.4)
	var semi_flat_slope_b := _surface_slope_degrees(terrain_data, 199.68, 217.6)
	_expect(semi_flat_slope_a <= 5.0, "The first semi-flat region must remain walkable (<=5 degrees).")
	_expect(semi_flat_slope_b <= 5.0, "The second semi-flat region must remain walkable (<=5 degrees).")

	for boundary_point in [
		Vector2(-2046.0, 128.0),
		Vector2(2045.0, 128.0),
		Vector2(128.0, -2046.0),
		Vector2(128.0, 2045.0),
	]:
		_expect(
			is_finite(_surface_height(terrain_data, boundary_point.x, boundary_point.y)),
			"The saved terrain surface must be queryable near every world boundary."
		)
	_expect(
		not is_finite(_surface_height(terrain_data, -2050.0, 128.0))
		and not is_finite(_surface_height(terrain_data, 2050.0, 128.0)),
		"Terrain height queries outside the saved world must be rejected."
	)

	var expected_spawn_y: float = spawn_surface + float(player.movement_config.spawn_clearance)
	_expect(
		absf(player.global_position.y - expected_spawn_y) < 0.12,
		"Player spawn elevation must use Terrain3DData.get_surface_height()."
	)

	# Confirm that the Terrain3D collision exists in the physics space.
	var ray_start := Vector3(SPAWN_X, spawn_surface + 8.0, SPAWN_Z)
	var ray_end := Vector3(SPAWN_X, spawn_surface - 8.0, SPAWN_Z)
	var ray_query := PhysicsRayQueryParameters3D.create(ray_start, ray_end, 1, [player.get_rid()])
	ray_query.collide_with_areas = false
	var ray_result: Dictionary = player.get_world_3d().direct_space_state.intersect_ray(ray_query)
	_expect(not ray_result.is_empty(), "A downward physics ray at spawn must hit the Terrain3D surface.")
	if not ray_result.is_empty():
		var ray_position: Vector3 = ray_result["position"]
		_expect(
			absf(ray_position.y - spawn_surface) < 0.15,
			"Physics collision height must agree with the interpolated Terrain3D surface."
		)

	# Let gravity and floor snapping settle the capsule onto the rendered surface.
	await _wait_physics_frames(30)
	_expect(player.is_on_floor(), "The player must settle onto the Terrain3D floor without falling through.")
	_expect(
		absf(_ground_error(player, terrain_data)) < 0.14,
		"The standing capsule ground-contact point must not float above or penetrate the terrain."
	)

	# Floor snapping must recover contact after a small downward-separated teleport.
	player.global_position.y += 0.22
	player.velocity = Vector3.ZERO
	await _wait_physics_frames(8)
	_expect(player.is_on_floor(), "Floor snap must reacquire the terrain from a 0.22 m separation.")
	_expect(
		absf(_ground_error(player, terrain_data)) < 0.14,
		"Floor snap must restore the capsule contact point to the rendered terrain."
	)

	# Compare real physics movement at the same flat-ground start point.
	var camera_rig := player.get_node("CameraRig") as ThirdPersonCameraRig
	camera_rig.set("_yaw", 0.0)
	camera_rig.call("_apply_orbit_rotation")
	_place_player_on_surface(player, terrain_data, SPAWN_X, SPAWN_Z)
	await _wait_physics_frames(12)
	var walk_start := player.global_position
	Input.action_press("move_forward")
	await _wait_physics_frames(36)
	Input.action_release("move_forward")
	var walk_distance := _horizontal_distance(walk_start, player.global_position)
	_expect(walk_distance > 0.5, "Forward walking input must move the player across the flat plain.")
	_expect(player.is_on_floor(), "Walking across the plain must preserve ground contact.")

	_place_player_on_surface(player, terrain_data, SPAWN_X, SPAWN_Z)
	await _wait_physics_frames(12)
	var sprint_start := player.global_position
	Input.action_press("sprint")
	Input.action_press("move_forward")
	await _wait_physics_frames(36)
	var animations := player.get_node("VisualRoot/Character/AnimationPlayer") as AnimationPlayer
	_expect(animations.current_animation == "Sprint", "Sprinting in the world must play the sprint animation.")
	Input.action_release("move_forward")
	Input.action_release("sprint")
	var sprint_distance := _horizontal_distance(sprint_start, player.global_position)
	_expect(sprint_distance > walk_distance * 1.2, "Sprinting must cover more ground than walking over the same frame interval.")
	_expect(player.is_on_floor(), "Sprinting across the plain must preserve ground contact.")

	# Jump must rise, then return to the surface under gravity.
	_place_player_on_surface(player, terrain_data, SPAWN_X, SPAWN_Z)
	await _wait_physics_frames(18)
	var jump_start_y := player.global_position.y
	Input.action_press("jump")
	await physics_frame
	Input.action_release("jump")
	var jump_peak_y := player.global_position.y
	for _frame in range(30):
		await physics_frame
		jump_peak_y = maxf(jump_peak_y, player.global_position.y)
	_expect(jump_peak_y > jump_start_y + 0.35, "Jump input must lift the player clear of the terrain.")
	await _wait_physics_frames(90)
	_expect(player.is_on_floor(), "The player must land and regain floor contact after jumping.")
	_expect(
		absf(_ground_error(player, terrain_data)) < 0.14,
		"The player must settle at the terrain surface after landing."
	)

	# Crouch shrinks the physical collider and returns to standing when clear.
	Input.action_press("crouch")
	await _wait_physics_frames(18)
	Input.action_release("crouch")
	var player_collision := player.get_node("CollisionShape3D") as CollisionShape3D
	var crouched_shape := player_collision.shape as CapsuleShape3D
	_expect(crouched_shape.height < 1.25, "Crouch input must reduce the physical capsule height.")
	await _wait_physics_frames(30)
	_expect(
		crouched_shape.height > 1.75,
		"The player must return to standing height when clearance is available."
	)
	_expect(player.is_on_floor(), "Crouching and standing must not lose terrain contact.")

	# Exercise the explicit low-step helper against a temporary 0.24 m box.
	_place_player_on_surface(player, terrain_data, SPAWN_X, SPAWN_Z)
	await _wait_physics_frames(12)
	var step_surface := _surface_height(terrain_data, SPAWN_X, SPAWN_Z)
	var step_body := StaticBody3D.new()
	step_body.name = "TemporaryPlayerStep"
	step_body.collision_layer = 1
	step_body.collision_mask = 1
	var step_collision := CollisionShape3D.new()
	var step_box := BoxShape3D.new()
	step_box.size = Vector3(1.4, 0.30, 1.2)
	step_collision.shape = step_box
	step_collision.position.y = 0.15
	step_body.add_child(step_collision)
	step_body.position = Vector3(SPAWN_X, step_surface, SPAWN_Z - 1.0)
	world.add_child(step_body)
	await process_frame
	await _wait_physics_frames(3)
	Input.action_press("move_forward")
	await _wait_physics_frames(25)
	Input.action_release("move_forward")
	_expect(player.global_position.z < SPAWN_Z - 0.8, "The player must traverse the low step rather than remain blocked.")
	_expect(
		player.global_position.y > step_surface + 0.12
		and player.global_position.y < step_surface + 0.42,
		"The configurable step assist must raise the capsule onto the 0.30 m step."
	)
	step_body.queue_free()
	await process_frame
	await _wait_physics_frames(30)
	_place_player_on_surface(player, terrain_data, SPAWN_X, SPAWN_Z)
	await _wait_physics_frames(15)

	# Find a representative natural grade outside the designated near-flat core.
	var slope_position := Vector3.ZERO
	var best_slope := 6.0
	for z in range(20, 237, 4):
		for x in range(20, 237, 4):
			var candidate_slope := _surface_slope_degrees(terrain_data, float(x), float(z))
			if candidate_slope > best_slope and candidate_slope < 30.0:
				best_slope = candidate_slope
				slope_position = Vector3(float(x), 0.0, float(z))
	var found_slope := best_slope > 6.0
	_expect(found_slope, "The generated meadow must provide a representative natural slope between 6 and 30 degrees.")
	if found_slope:
		var slope_normal: Vector3 = terrain_data.call("get_normal", slope_position)
		var downhill := Vector3(-slope_normal.x, 0.0, -slope_normal.z).normalized()
		var camera_yaw := atan2(-downhill.x, -downhill.z)
		camera_rig.set("_yaw", rad_to_deg(camera_yaw))
		camera_rig.call("_apply_orbit_rotation")
		_place_player_on_surface(player, terrain_data, slope_position.x, slope_position.z)
		await _wait_physics_frames(18)
		_expect(player.is_on_floor(), "The player must settle on the natural slope.")
		var slope_start := player.global_position
		Input.action_press("move_forward")
		await _wait_physics_frames(25)
		Input.action_release("move_forward")
		_expect(
			_horizontal_distance(slope_start, player.global_position) > 0.35,
			"The player must traverse the representative natural slope."
		)
		_expect(player.is_on_floor(), "Walking downhill must retain floor contact.")
		_expect(
			absf(_ground_error(player, terrain_data)) < 0.18,
			"Floor snap must keep the player attached to the uneven terrain while moving downhill."
		)

	await _test_water_and_bridge(world, player, terrain_data, camera_rig)

	# Force an obstruction along the Phantom Camera spring path and verify recovery.
	camera_rig.set("_yaw", 0.0)
	camera_rig.call("_apply_orbit_rotation")
	_place_player_on_surface(player, terrain_data, SPAWN_X, SPAWN_Z)
	# The camera has to catch up with the player first.
	await _wait_physics_frames(120)
	var camera := player.get_node("CameraRig/Camera3D") as Camera3D
	var pivot := player.global_position + Vector3(0.0, 1.4, 0.0)
	var unobstructed_length := pivot.distance_to(camera.global_position)
	var unobstructed_camera_position := camera.global_position
	var obstruction := StaticBody3D.new()
	obstruction.name = "TemporaryCameraObstruction"
	obstruction.collision_layer = 1
	obstruction.collision_mask = 1
	var obstruction_collision := CollisionShape3D.new()
	var obstruction_box := BoxShape3D.new()
	obstruction_box.size = Vector3(1.4, 1.4, 1.4)
	obstruction_collision.shape = obstruction_box
	obstruction.add_child(obstruction_collision)
	world.add_child(obstruction)
	obstruction.global_position = pivot.lerp(unobstructed_camera_position, 0.5)
	await process_frame
	await _wait_physics_frames(8)
	var obstructed_length := pivot.distance_to(camera.global_position)
	_expect(
		obstructed_length < unobstructed_length - 0.25,
		"Phantom Camera must shorten the spring when a world collider blocks the camera path."
	)
	obstruction.queue_free()
	await process_frame
	await _wait_physics_frames(45)
	var restored_length := pivot.distance_to(camera.global_position)
	_expect(
		restored_length > unobstructed_length * 0.9,
		"Phantom Camera must restore camera distance after the obstruction is removed: %.2f of %.2f m." % [restored_length, unobstructed_length]
	)

	await _test_fly_mode(player, terrain_data, camera_rig)

	# The current must carry a swimmer back before the invisible world bounds.
	camera_rig.set("_yaw", 180.0)
	camera_rig.call("_apply_orbit_rotation")
	_place_player_on_surface(player, terrain_data, 300.0, 1960.0)
	player.global_position.y = -7.0
	await _wait_physics_frames(12)
	Input.action_press("sprint")
	Input.action_press("move_forward")
	await _wait_physics_frames(600)
	Input.action_release("move_forward")
	Input.action_release("sprint")
	_expect(player.global_position.z < 2030.0, "The current must turn a swimmer back before the world bounds, not at %.0f." % player.global_position.z)
	_expect(player.is_swimming(), "The player must stay afloat at the world edge.")

	# Falling out of the world must return the player to the spawn point.
	player.velocity = Vector3.ZERO
	player.global_position = Vector3(SPAWN_X, -60.0, SPAWN_Z)
	await _wait_physics_frames(4)
	_expect(player.global_position.y > -1.0, "Falling below the recovery height must respawn the player.")
	_expect(
		_horizontal_distance(player.global_position, Vector3(SPAWN_X, 0.0, SPAWN_Z)) < 0.5,
		"Fall recovery must place the player back at the spawn marker."
	)

	# Camera reset must turn the orbit behind the player's visible facing.
	var visual_root := player.get_node("VisualRoot") as Node3D
	visual_root.rotation.y = 1.0
	camera_rig.set("_yaw", 0.0)
	Input.action_press("camera_reset")
	# process_frame is emitted before node _process runs, so wait two frames.
	await process_frame
	await process_frame
	Input.action_release("camera_reset")
	_expect(
		is_equal_approx(float(camera_rig.get("_yaw")), rad_to_deg(1.0)),
		"Camera reset must place the camera behind the direction the player faces."
	)

	# The right stick must orbit the camera without capturing the mouse.
	var yaw_before := float(camera_rig.get("_yaw"))
	Input.action_press("camera_look_right", 1.0)
	for _frame in range(10):
		await process_frame
	Input.action_release("camera_look_right")
	_expect(float(camera_rig.get("_yaw")) < yaw_before - 1.0, "The right stick must orbit the camera.")

	_release_movement_actions()
	world.queue_free()
	await process_frame
