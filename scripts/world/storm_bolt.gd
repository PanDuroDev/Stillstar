class_name StormBolt
extends Node3D
## Shows the lightning and the thunder of BiomeWeather: the stroke, its light on the land and in
## the clouds around it, the mark where a near one lands, and a glow and a tremble when the
## thunder arrives. One stroke at a time, drawn by one mesh that is made once.

signal thundered(strike: StormStrike)

const BOLT := preload("res://resources/shaders/storm_bolt.gdshader")
## The leader feels its way down before the stroke. Then come two beats of light and a rest that wears away.
const LEAD := 0.1
const FIRST_BEAT := 0.09
const SECOND_FROM := 0.14
const SECOND_BEAT := 0.32
const WORN_FROM := 0.36
const GONE_AT := 0.8
## Seconds and strength of the glow in the clouds when the thunder is heard. It swells and dies
## with the clap, which is loudest some 0.2 s after it is first heard.
const MURMUR := 1.6
const MURMUR_RISE := 0.2
const MURMUR_LIGHT := 0.4
const MARK_REACH := 9.0
const MARK_SECONDS := 2.6
## Beyond this nobody would see the mark on the ground.
const MARK_SEEN := 320.0
const TREMBLE := 0.3
## A stroke this long over is drawn once, unseen, so that no shader is built in the first storm.
const WARM_UP_FRAMES := 30

## Light on the land and in the clouds now, from 0 to 1.
var flash := 0.0
## Light in the clouds alone.
var glow := 0.0
## From the eye to the light, and how wide it spreads: the share of the sky's half turn.
var direction := Vector3.UP
var spread := 0.3
var strike: StormStrike

var _age := INF
var _first := 1.0
var _second := 1.0
var _murmur_age := INF
var _murmur_strike: StormStrike
## Strikes whose thunder is on its way, with the seconds left.
var _coming: Array[Array] = []
var _mark_age := INF
var _frames := 0

var _sheet := MeshInstance3D.new()
var _paint := ShaderMaterial.new()
var _light := DirectionalLight3D.new()
var _mark := MeshInstance3D.new()
var _mark_kind := EffectStage.Ground.SHOCK


func _ready() -> void:
	top_level = true
	var tone := EffectPalette.tone(&"storm")
	_paint.shader = BOLT
	_paint.set_shader_parameter(&"wear_map", EffectStage.WEAR)
	_sheet.mesh = _mesh()
	_sheet.material_override = _paint
	_sheet.custom_aabb = AABB(Vector3.ONE * -1200.0, Vector3.ONE * 2400.0)
	var box := BoxMesh.new()
	box.size = Vector3.ONE * 2.0
	_mark.mesh = box
	_mark.material_override = EffectStage.ground_material(_mark_kind)
	for sheet: MeshInstance3D in [_sheet, _mark]:
		sheet.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		sheet.visible = false
		add_child(sheet)
		tone.give(sheet)
	# Half white, or the grass would take its colour. It is no second sun for the sky.
	_light.light_color = tone.base.lerp(Color.WHITE, 0.6)
	_light.light_specular = 0.2
	_light.sky_mode = DirectionalLight3D.SKY_MODE_LIGHT_ONLY
	_light.visible = false
	add_child(_light)


## Whether anything of a stroke or its thunder is drawn now.
func is_playing() -> bool:
	return _sheet.visible or _light.visible or _mark.visible or glow > 0.0


func is_thunder_coming() -> bool:
	return not _coming.is_empty()


func begin(next: StormStrike) -> void:
	strike = next
	_coming.append([next, next.delay + LEAD])
	_age = -LEAD
	# Each beat asks the guard that also counts the flashes of a fight.
	var guard := CombatEffects.of(self).overlay
	_first = EffectScreen.flashes if guard.may_flash() else 0.0
	_second = EffectScreen.flashes * 0.75 if _first > 0.0 and guard.may_flash() else 0.0
	_paint.set_shader_parameter(&"points", next.points)
	_sheet.global_position = next.foot
	_mark_age = INF


## Ends all light at once, as for a pause, a film, or another sky. Thunder that is on its way
## still comes, unless `is_forgotten`.
func still(is_forgotten: bool = false) -> void:
	_age = INF
	_mark_age = INF
	_murmur_age = INF
	if is_forgotten:
		_coming.clear()
	_show(false)


func advance(delta: float, eye: Vector3, is_submerged: bool) -> void:
	_frames += 1
	if not get_tree().paused:
		_wait_for_thunder(delta, is_submerged)
	var was := _age
	_age += delta
	if was < 0.0 and _age >= 0.0 and not strike.is_hidden and strike.distance < MARK_SEEN:
		_land()
	_mark_age += delta
	_murmur_age += delta
	var seen := strike if _age < GONE_AT else _murmur_strike
	if seen != null:
		var way := seen.heart() - eye
		direction = way.normalized()
		# A glow of some 350 m around the stroke.
		spread = clampf(pow(350.0 / maxf(way.length(), 1.0), 2.0) * 0.5, 0.03, 0.45)
	_show(is_submerged)


## Two beats of light for one stroke, from 0 to 1.
static func beat(age: float, first: float, second: float) -> float:
	if age < 0.0:
		return 0.0
	var light := maxf(1.0 - age / FIRST_BEAT, 0.0) * first
	if age > SECOND_FROM:
		light = maxf(light, (1.0 - (age - SECOND_FROM) / SECOND_BEAT) * second)
	return maxf(light, 0.0)


func _show(is_submerged: bool) -> void:
	var is_warming_up := _frames < WARM_UP_FRAMES
	flash = 0.0 if is_submerged else beat(_age, _first, _second)
	var murmur := 0.0
	if _murmur_age < MURMUR:
		murmur = smoothstep(0.0, MURMUR_RISE, _murmur_age) * pow(1.0 - _murmur_age / MURMUR, 1.5) * MURMUR_LIGHT * EffectScreen.flashes
	glow = 0.0 if is_submerged else maxf(flash, murmur)
	_sheet.visible = (_age < GONE_AT and not is_submerged) or is_warming_up
	if _sheet.visible:
		var has_come := clampf((_age + LEAD) / LEAD, 0.0, 1.0) if _age < GONE_AT else 0.0
		var worn := clampf((_age - WORN_FROM) / (GONE_AT - WORN_FROM), 0.0, 1.0)
		# Without flashes it stands in an even, weaker light.
		var power := lerpf(0.35, 1.0, flash) if _age >= 0.0 else 0.0
		var number := strike.foot.x * 0.013 if strike != null else 0.0
		_sheet.set_instance_shader_parameter(&"play", Vector4(has_come, fposmod(number, 1.0), power, worn))
		_sheet.set_instance_shader_parameter(&"form", Vector4(1.0 if strike != null and strike.is_hidden else 0.0, 0.0, 0.0, 0.0))
	_light.visible = flash > 0.01 or is_warming_up
	if _light.visible:
		_light.light_energy = flash * lerpf(0.35, 0.9, strike.nearness()) if strike != null else 0.0
		if absf(direction.y) < 0.999:
			_light.global_basis = Basis.looking_at(-direction)
	_mark.visible = (_mark_age < MARK_SECONDS and not is_submerged) or is_warming_up
	if _mark.visible:
		_mark.set_instance_shader_parameter(&"play", Vector4(minf(_mark_age / MARK_SECONDS, 1.0), 0.37, 0.0, 0.0))


func _land() -> void:
	_mark_age = 0.0
	var is_wet := GroundKind.is_under_water(get_tree(), strike.foot + Vector3.DOWN * 0.3)
	_mark_kind = EffectStage.Ground.RIPPLE if is_wet else EffectStage.Ground.SHOCK
	_mark.material_override = EffectStage.ground_material(_mark_kind)
	_mark.global_transform = EffectStage.ground_place(strike.foot, Vector3.UP, Vector3.FORWARD, MARK_REACH, 3.0)
	_mark.set_instance_shader_parameter(&"form", Vector4(0.1, 0.0, 0.0, 0.0))


func _wait_for_thunder(delta: float, is_submerged: bool) -> void:
	for index in range(_coming.size() - 1, -1, -1):
		_coming[index][1] -= delta
		if _coming[index][1] > 0.0:
			continue
		var heard: StormStrike = _coming[index][0]
		_coming.remove_at(index)
		_murmur_strike = heard
		_murmur_age = 0.0
		if heard.nearness() > 0.0 and not is_submerged:
			var player := get_tree().get_first_node_in_group(&"player")
			var rig := player.get_node_or_null(^"CameraRig") as ThirdPersonCameraRig if player != null else null
			if rig != null:
				rig.motion.shake(TREMBLE * sqrt(heard.nearness()))
		thundered.emit(heard)


## Four layers over the same line: glow, ink, body, and core.
static func _mesh() -> ArrayMesh:
	var numbers := PackedVector3Array()
	var sides := PackedVector2Array()
	var reaches := PackedVector2Array()
	var faces := PackedInt32Array()
	var last := float(StormStrike.TRUNK - 1)
	# First point, number of points, and the shares of the way at which it begins and ends.
	var lines: Array[Array] = [[0, StormStrike.TRUNK, 0.0, 1.0]]
	for branch in range(StormStrike.BRANCHES):
		var from := StormStrike.root_of(branch) / last
		lines.append([StormStrike.TRUNK + branch * StormStrike.BRANCH, StormStrike.BRANCH, from, minf(from + 0.25, 1.0)])
	for splinter in range(StormStrike.SPLINTERS):
		var first := StormStrike.TRUNK + StormStrike.BRANCHES * StormStrike.BRANCH + splinter * StormStrike.SPLINTER
		lines.append([first, StormStrike.SPLINTER, 1.0, 1.0])
	for layer in range(4):
		for line in lines:
			# Glows of branches would pile up on that of the trunk.
			if layer == 0 and line[0] > 0:
				continue
			for index in range(line[1]):
				var point: int = line[0] + index
				var reach := lerpf(line[2], line[3], index / float(line[1] - 1))
				for side: float in [-1.0, 1.0]:
					numbers.append(Vector3(point, line[0] + maxi(index - 1, 0), line[0] + mini(index + 1, line[1] - 1)))
					sides.append(Vector2(side, layer))
					reaches.append(Vector2(reach, 0.0))
				if index > 0:
					var end := numbers.size()
					faces.append_array([end - 4, end - 3, end - 2, end - 3, end - 1, end - 2])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = numbers
	arrays[Mesh.ARRAY_TEX_UV] = sides
	arrays[Mesh.ARRAY_TEX_UV2] = reaches
	arrays[Mesh.ARRAY_INDEX] = faces
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh
