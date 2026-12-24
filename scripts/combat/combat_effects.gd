class_name CombatEffects
extends Node3D
## The shared home of short-lived effects: the drawn shapes of EffectStage, what they do to
## the whole picture, damage numbers, and sounds. What a blow or a shot looks like is composed
## in HitEffects, EnemyEffects, and BodyEffects. Dust belongs to GroundDust, which knows the
## area. Any fighter may use it through CombatEffects.of(node).

const GROUP := &"combat_effects"
const NUMBER_COUNT := 24

## Damage numbers take turns at both sides of the blow, clear of the middle and of the
## enemy's bar above, so that fast shots stay readable.
const NUMBER_PLACES: Array[Vector2] = [
	Vector2(1.0, 0.1), Vector2(-1.0, 0.1), Vector2(1.35, -0.55), Vector2(-1.35, -0.55), Vector2(1.0, -1.2), Vector2(-1.0, -1.2),
]

var stage := EffectStage.new()
var overlay := EffectScreen.new()

var _sounds := SoundBank.new()
var _numbers: Array[Label3D] = []
var _number_tweens: Array[Tween] = []
var _next_number: int = 0
var _number_turn: int = 0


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


func sounds() -> SoundBank:
	return _sounds


func play_sound(
	sound: StringName, point: Vector3, volume_db: float = 0.0, rank := SoundBank.Rank.WORLD, pitch: float = 1.0
) -> AudioStreamPlayer3D:
	return _sounds.play(sound, point, volume_db, rank, pitch)


## The damage of one blow. Numbers of quick blows take turns at three places, so they can
## be told apart.
func number(point: Vector3, amount: float, color: Color, is_big: bool) -> void:
	var label := _numbers[_next_number]
	if _number_tweens[_next_number] != null:
		_number_tweens[_next_number].kill()
	label.text = str(roundi(amount))
	label.pixel_size = 0.0011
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
	label.visible = true
	_number_turn = (_number_turn + 1) % NUMBER_PLACES.size()
	var right := camera.global_basis.x if camera != null else Vector3.RIGHT
	# The letters keep their size on the screen, so far away they need more room in the world.
	var room := camera.global_position.distance_to(point) * 0.085 * shrink if camera != null else 0.6
	var place := NUMBER_PLACES[_number_turn]
	label.global_position = point + (right * place.x + Vector3.UP * place.y) * room
	label.scale = Vector3.ONE * (1.9 if is_big else 1.5)
	var tween := label.create_tween()
	_number_tweens[_next_number] = tween
	_next_number = (_next_number + 1) % NUMBER_COUNT
	tween.tween_property(label, ^"scale", Vector3.ONE, 0.12).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_BACK)
	tween.tween_property(label, ^"position:y", label.position.y + room * 0.3, 0.55).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	# It stays whole long enough to be read, then goes quickly.
	for part: NodePath in [^"modulate:a", ^"outline_modulate:a"]:
		tween.parallel().tween_property(label, part, 0.0, 0.18).set_delay(0.37)
	tween.tween_callback(label.hide)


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
