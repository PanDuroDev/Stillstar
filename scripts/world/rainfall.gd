class_name Rainfall
extends Node3D
## Rain, snow, and the splashes of drops around the camera. Every drop's place is worked out in
## the shader from the time alone, in a box that wraps around the camera: nothing is simulated,
## a shower can start or end at once, and drops stand still in the world while the camera moves.
##
## A small map of what lies under the open sky, filled by a few rays each frame, keeps the
## rain above water and off the floor below a roof.

const RAIN_SHADER := preload("res://resources/shaders/rainfall.gdshader")
const SPLASH_SHADER := preload("res://resources/shaders/rain_splash.gdshader")
const DROPS := 3400
const FLAKES := 3600
const SPLASHES := 420
## Cells of the cover map to a side, and the size of one in metres.
const COVER_SIDE := 32
const COVER_CELL := 1.5
const RAYS_PER_FRAME := 40
const RAY_ABOVE := 45.0
const RAY_BELOW := 60.0
## Everything is drawn once, empty, as the world opens: the driver then builds its pipelines
## before the first real shower instead of in it.
const WARM_UP_FRAMES := 30

var _rain := _curtain(RAIN_SHADER, DROPS)
var _snow := _curtain(RAIN_SHADER, FLAKES)
var _splashes := _curtain(SPLASH_SHADER, SPLASHES)
var _cover := PackedVector2Array()
var _cover_texture: ImageTexture
var _next_cell := 0
var _frames := 0
## How far rain and snow have fallen so far.
var _rain_travel := Vector3.ZERO
var _snow_travel := Vector3.ZERO


func _ready() -> void:
	top_level = true
	_cover.resize(COVER_SIDE * COVER_SIDE)
	_cover.fill(Vector2(-10000.0, 0.0))
	_cover_texture = ImageTexture.create_from_image(_cover_image())
	for curtain: MeshInstance3D in [_rain, _snow, _splashes]:
		add_child(curtain)
		var material := curtain.material_override as ShaderMaterial
		material.set_shader_parameter(&"cover_map", _cover_texture)
		material.set_shader_parameter(&"cover_reach", COVER_SIDE * COVER_CELL)
	var flakes := _snow.material_override as ShaderMaterial
	flakes.set_shader_parameter(&"is_snow", true)
	flakes.set_shader_parameter(&"box", Vector3(28.0, 18.0, 28.0))


## Sets how much falls, from 0 to 1 each.
func fall(rain: float, snow: float, wind: float) -> void:
	var is_warming_up := _frames < WARM_UP_FRAMES
	_rain.visible = rain > 0.01 or is_warming_up
	_snow.visible = snow > 0.01 or is_warming_up
	_splashes.visible = rain > 0.01 or is_warming_up
	if not (_rain.visible or _snow.visible):
		return
	var delta := get_process_delta_time()
	var rain_speed := Vector3(1.0 + wind * 7.0, -21.0, 0.6 + wind * 4.0)
	var snow_speed := Vector3(0.6 + wind * wind * 13.0, -1.9 - wind * 3.2, 0.3 + wind * wind * 8.0)
	_rain_travel += rain_speed * delta
	_snow_travel += snow_speed * delta
	_set_curtain(_rain, rain, rain_speed, _rain_travel)
	_set_curtain(_snow, snow, snow_speed, _snow_travel)
	(_splashes.material_override as ShaderMaterial).set_shader_parameter(&"amount", rain)


func _process(_delta: float) -> void:
	_frames = mini(_frames + 1, WARM_UP_FRAMES)


## Rays need the physics space, which is only free here.
func _physics_process(_delta: float) -> void:
	if not (_rain.visible or _snow.visible):
		return
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return
	for _ray in range(RAYS_PER_FRAME):
		_look_up(camera.global_position, _next_cell)
		_next_cell = (_next_cell + 1) % _cover.size()
	_cover_texture.update(_cover_image())


## The height under the open sky at a point, or -10000 where it is not known yet.
func cover_at(point: Vector3) -> float:
	var column := posmod(floori(point.x / COVER_CELL), COVER_SIDE)
	var row := posmod(floori(point.z / COVER_CELL), COVER_SIDE)
	return _cover[row * COVER_SIDE + column].x


## The share of the ground around the camera that is open water.
func water_share() -> float:
	var total := 0.0
	for cell in _cover:
		total += cell.y
	return total / _cover.size()


## The cells are laid out over the whole world and repeat, so a cell keeps its place in the map
## while the camera walks.
func _look_up(eye: Vector3, index: int) -> void:
	var base := Vector2i(floori(eye.x / COVER_CELL), floori(eye.z / COVER_CELL)) - Vector2i.ONE * (COVER_SIDE / 2)
	var column := base.x + posmod(index % COVER_SIDE - base.x, COVER_SIDE)
	var row := base.y + posmod(index / COVER_SIDE - base.y, COVER_SIDE)
	var from := Vector3((column + 0.5) * COVER_CELL, eye.y + RAY_ABOVE, (row + 0.5) * COVER_CELL)
	var hit := GroundKind.below(self, from, RAY_ABOVE + RAY_BELOW)
	var height: float = hit["position"].y if not hit.is_empty() else -10000.0
	var water := WaterSurface.highest_level_at(get_tree(), Vector3(from.x, height, from.z))
	_cover[index] = Vector2(maxf(height, water), 1.0 if water > height else 0.0)


func _cover_image() -> Image:
	return Image.create_from_data(COVER_SIDE, COVER_SIDE, false, Image.FORMAT_RGF, _cover.to_byte_array())


static func _set_curtain(curtain: MeshInstance3D, amount: float, speed: Vector3, travel: Vector3) -> void:
	var material := curtain.material_override as ShaderMaterial
	material.set_shader_parameter(&"amount", amount)
	material.set_shader_parameter(&"speed", speed)
	material.set_shader_parameter(&"travel", travel)


## Quads whose corners carry only chance numbers; the shader places them.
static func _curtain(shader: Shader, count: int) -> MeshInstance3D:
	var chance := RandomNumberGenerator.new()
	chance.seed = count
	var seeds := PackedVector3Array()
	var corners := PackedVector2Array()
	var ranks := PackedVector2Array()
	var indices := PackedInt32Array()
	for quad in range(count):
		var place := Vector3(chance.randf(), chance.randf(), chance.randf())
		for corner: Vector2 in [Vector2(0, 0), Vector2(1, 0), Vector2(0, 1), Vector2(1, 1)]:
			seeds.append(place)
			corners.append(corner)
			# How early in a shower this drop appears, and a number of its own.
			ranks.append(Vector2(float(quad) / count, place.x * 7.0 + place.z * 3.0))
		for corner: int in [0, 1, 2, 2, 1, 3]:
			indices.append(quad * 4 + corner)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = seeds
	arrays[Mesh.ARRAY_TEX_UV] = corners
	arrays[Mesh.ARRAY_TEX_UV2] = ranks
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.custom_aabb = AABB(Vector3.ONE * -4096.0, Vector3.ONE * 8192.0)
	var material := ShaderMaterial.new()
	material.shader = shader
	var curtain := MeshInstance3D.new()
	curtain.mesh = mesh
	curtain.material_override = material
	curtain.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return curtain
