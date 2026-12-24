class_name PortraitStudio
extends SubViewport
## Takes one picture of a character's face, in a small world of its own. It also makes the
## graphics card ready for that character, so that the first switch does not stutter.

const EXTENT := Vector2i(256, 256)
const HEAD := &"J_Bip_C_Head"


func _init() -> void:
	size = EXTENT
	own_world_3d = true
	transparent_bg = true
	msaa_3d = Viewport.MSAA_4X
	render_target_update_mode = SubViewport.UPDATE_ALWAYS


## The figure is only borrowed. Without a screen, as in tests, there is no picture.
func take(figure: Node3D) -> Texture2D:
	add_child(figure)
	var clips := figure.get_node(^"AnimationPlayer") as AnimationPlayer
	clips.play(&"Idle")
	clips.seek(0.0, true)
	clips.pause()
	var skeleton := figure.get_node(^"Skeleton3D") as Skeleton3D
	var face := skeleton.global_transform * skeleton.get_bone_global_pose(skeleton.find_bone(HEAD)).origin
	face += Vector3(0.0, 0.05, 0.0)
	_light_up()
	var camera := Camera3D.new()
	camera.fov = 22.0
	add_child(camera)
	camera.look_at_from_position(face + Vector3(0.32, 0.02, 1.1), face)
	camera.make_current()
	for _frame in range(4):
		await get_tree().process_frame
	var picture: Texture2D
	if DisplayServer.get_name() != "headless":
		var image := get_texture().get_image()
		image.generate_mipmaps()
		picture = ImageTexture.create_from_image(image)
	remove_child(figure)
	return picture


func _light_up() -> void:
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-30.0, 25.0, 0.0)
	add_child(sun)
	var air := Environment.new()
	air.background_mode = Environment.BG_COLOR
	air.background_color = Color(0.0, 0.0, 0.0, 0.0)
	air.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	air.ambient_light_color = Color(0.75, 0.78, 0.9)
	air.ambient_light_energy = 0.6
	var world := WorldEnvironment.new()
	world.environment = air
	add_child(world)
