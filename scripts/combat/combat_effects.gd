class_name CombatEffects
extends Node3D
## The shared home of short-lived effects: the drawn shapes of EffectStage, what they do to
## the whole picture, damage numbers, and sounds. What a blow or a shot looks like is composed
## in HitEffects, EnemyEffects, and BodyEffects. Dust belongs to GroundDust, which knows the
## area. Any fighter may use it through CombatEffects.of(node).

const GROUP := &"combat_effects"
const NUMBER_COUNT := 24

## Damage numbers stand in columns of three at both sides of the blow, clear of the middle and
## of the enemy's bar above. A step to the next one, in shares of a number's room.
const NUMBER_ROWS := 3
const NUMBER_STEP := Vector2(1.5, 0.9)
## How far a number rises, in the same shares.
const NUMBER_RISE := 0.3
## Its room as a share of the distance, and the size of its letters' pixels.
const NUMBER_ROOM := 0.085
const NUMBER_PIXEL := 0.0011

var stage := EffectStage.new()
var overlay := EffectScreen.new()

var _sounds := SoundBank.new()
var _numbers: Array[Label3D] = []
var _number_tweens: Array[Tween] = []
var _number_starts := PackedVector3Array()
var _next_number: int = 0


## Finds the shared effects node, or adds one beside the running scene.
static func of(node: Node) -> CombatEffects:
	var tree := node.get_tree()
	var found := tree.get_first_node_in_group(GROUP) as CombatEffects
	if found == null:
		found = CombatEffects.new()
		found.name = "CombatEffects"
		found.add_to_group(GROUP)
		var home: Node = tree.current_scene if tree.current_scene != null else tree.root
		home.add_child(found)
	return found


func _ready() -> void:
	top_level = true
	_sounds.name = "Sounds"
	add_child(_sounds)
	stage.name = "Stage"
	add_child(stage)
	add_child(overlay)
	for _index in range(NUMBER_COUNT):
		var label := Label3D.new()
		label.font = UiStyle.heavy()
		label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		label.no_depth_test = true
		label.fixed_size = true
		label.outline_modulate = UiStyle.INK
		label.render_priority = 10
		label.outline_render_priority = 9
		label.visible = false
		add_child(label)
		_numbers.append(label)
		_number_tweens.append(null)
		_number_starts.append(Vector3.ZERO)


func sounds() -> SoundBank:
	return _sounds


func play_sound(
	sound: StringName, point: Vector3, volume_db: float = 0.0, rank := SoundBank.Rank.WORLD, pitch: float = 1.0
) -> AudioStreamPlayer3D:
	return _sounds.play(sound, point, volume_db, rank, pitch)


## The damage of one blow. It takes the first place where it covers no number that is still
## there, whoever that one belongs to.
func number(point: Vector3, amount: float, color: Color, is_big: bool) -> void:
	var label := _numbers[_next_number]
	if _number_tweens[_next_number] != null:
		_number_tweens[_next_number].kill()
	label.text = str(roundi(amount))
	label.pixel_size = NUMBER_PIXEL
	var camera := get_viewport().get_camera_3d()
	# A scope would magnify the number, and its distance from the target, with everything else.
	var shrink := 1.0
	if camera != null:
		shrink = minf(tan(deg_to_rad(camera.fov * 0.5)) / tan(deg_to_rad(35.0)), 1.0)
	label.pixel_size *= shrink
	label.font_size = 74 if is_big else 46
	label.outline_size = 22 if is_big else 16
	label.modulate = color
	label.outline_modulate = UiStyle.INK
	label.visible = false
	# The letters keep their size on the screen, so far away they need more room in the world.
	var room := camera.global_position.distance_to(point) * NUMBER_ROOM * shrink if camera != null else 0.6
	_number_starts[_next_number] = _free_place(point, label, room, camera)
	label.global_position = _number_starts[_next_number]
	label.visible = true
	label.scale = Vector3.ONE * (1.9 if is_big else 1.5)
	var tween := label.create_tween()
	_number_tweens[_next_number] = tween
	_next_number = (_next_number + 1) % NUMBER_COUNT
	tween.tween_property(label, ^"scale", Vector3.ONE, 0.12).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_BACK)
	tween.tween_property(label, ^"position:y", label.position.y + room * NUMBER_RISE, 0.55).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	# It stays whole long enough to be read, then goes quickly.
	for part: NodePath in [^"modulate:a", ^"outline_modulate:a"]:
		tween.parallel().tween_property(label, part, 0.0, 0.18).set_delay(0.37)
	tween.tween_callback(label.hide)


func _free_place(point: Vector3, label: Label3D, room: float, camera: Camera3D) -> Vector3:
	if camera == null:
		return point
	var taken: Array[Rect2] = []
	for index in range(NUMBER_COUNT):
		if _numbers[index].visible:
			taken.append(_number_box(_numbers[index], _number_starts[index], camera))
	var place := point
	for index in range(NUMBER_COUNT):
		# Right and left in turn, downwards, and then farther out.
		var side := 1.0 if index % 2 == 0 else -1.0
		var row := index / 2 % NUMBER_ROWS
		var column := index / 2 / NUMBER_ROWS
		var step := Vector2(side * (1.0 + column * NUMBER_STEP.x), 0.1 - row * NUMBER_STEP.y)
		place = point + (camera.global_basis.x * step.x + camera.global_basis.y * step.y) * room
		var box := _number_box(label, place, camera)
		if not taken.any(func(other: Rect2) -> bool: return other.intersects(box)):
			break
	return place


## What a number covers on the screen on its whole way up from `start`, in pixels.
static func _number_box(label: Label3D, start: Vector3, camera: Camera3D) -> Rect2:
	var scale_of := camera.get_viewport().get_visible_rect().size.y * 0.5 / tan(deg_to_rad(camera.fov * 0.5)) * label.pixel_size
	var size := label.font.get_string_size(label.text, HORIZONTAL_ALIGNMENT_LEFT, -1, label.font_size)
	# A line is taller than its digits.
	size = Vector2(size.x, label.font_size * 0.8) * scale_of
	var rise := NUMBER_RISE * NUMBER_ROOM / NUMBER_PIXEL * scale_of
	return Rect2(camera.unproject_position(start) - size * 0.5 + Vector2.UP * rise, size + Vector2.DOWN * rise)


## Drops a copy of a small part, such as an empty magazine, to the ground below.
func drop(part: Node3D) -> void:
	var copy := part.duplicate() as Node3D
	add_child(copy)
	copy.global_transform = part.global_transform
	var start := copy.global_position
	var query := PhysicsRayQueryParameters3D.create(start, start + Vector3.DOWN * 4.0, 1)
	var found := get_world_3d().direct_space_state.intersect_ray(query)
	var floor_height: float = found["position"].y if not found.is_empty() else start.y - 1.0
	var fall := sqrt(2.0 * maxf(start.y - floor_height, 0.01) / 9.8)
	var tween := copy.create_tween()
	tween.tween_property(copy, ^"global_position:y", floor_height + 0.03, fall).set_ease(
		Tween.EASE_IN
	).set_trans(Tween.TRANS_QUAD)
	tween.parallel().tween_property(copy, ^"rotation:x", copy.rotation.x + 1.4, fall)
	tween.tween_interval(3.0)
	tween.tween_callback(copy.queue_free)
