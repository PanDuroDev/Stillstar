class_name EnemyOverlay
extends CanvasLayer
## Debug builds only: draws what each enemy near the player does, sees, and hears, who has
## the turn, and what the budget holds. The action `show_enemies` turns it on and off.

const SHOWN_RANGE := 60.0
const INK := Color(0.05, 0.05, 0.1, 0.8)
const CALM := Color(0.4, 0.9, 1.0)
const FIGHT := Color(1.0, 0.45, 0.35)
const TURN := Color(1.0, 0.8, 0.25)
const ARC_STEPS := 20

var _canvas := Control.new()

@onready var _director: EnemyDirector = get_parent() as EnemyDirector


func _ready() -> void:
	name = "EnemyOverlay"
	layer = 15
	visible = false
	set_process(false)
	_canvas.set_anchors_preset(Control.PRESET_FULL_RECT)
	_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_canvas.draw.connect(_draw_all)
	add_child(_canvas)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("show_enemies"):
		toggle()
		get_viewport().set_input_as_handled()


func toggle() -> void:
	visible = not visible
	set_process(visible)


func _process(_delta: float) -> void:
	_canvas.queue_redraw()


func _draw_all() -> void:
	var camera := _canvas.get_viewport().get_camera_3d()
	if camera == null or _director.player == null:
		return
	var asleep := 0
	for enemy in _director.enemies:
		asleep += 1 if enemy.is_asleep else 0
		if enemy.global_position.distance_to(_director.player.global_position) < SHOWN_RANGE:
			_draw_enemy(enemy, camera)
	_write(Vector2(24.0, 40.0), describe(asleep), Color.WHITE)


func describe(asleep: int) -> String:
	var lines := "Enemies %d, asleep %d, budget %d of %d\nTurns: melee %d of %d, ranged %d of %d\nShots %d" % [
		_director.enemies.size(), asleep, _director.budget_used(), EnemyDirector.BUDGET,
		_director.turns_taken(EnemyRole.Pool.MELEE), EnemyDirector.POOL_SLOTS[EnemyRole.Pool.MELEE],
		_director.turns_taken(EnemyRole.Pool.RANGED), EnemyDirector.POOL_SLOTS[EnemyRole.Pool.RANGED],
		_director.shots_in_air(),
	]
	return lines


func _draw_enemy(enemy: Enemy, camera: Camera3D) -> void:
	var data := enemy.data
	var tone := FIGHT if enemy.is_engaged() else CALM
	if enemy.is_attacking():
		tone = TURN
	var eye := enemy.global_position + Vector3.UP * 0.15
	if enemy.is_asleep:
		tone = Color(0.6, 0.6, 0.6)
	else:
		# The cone of sight, and once it fights, a line to where it believes the player is.
		if enemy.is_engaged():
			_line(camera, eye, enemy.senses.last_place + Vector3.UP * 0.15, tone if enemy.senses.sees else Color(tone, 0.35))
		else:
			var half := deg_to_rad(data.sight_angle * 0.5)
			var last := eye
			for step in range(ARC_STEPS + 1):
				var at := eye + enemy.aim().rotated(Vector3.UP, lerpf(-half, half, float(step) / ARC_STEPS)) * data.sight_range
				_line(camera, last, at, Color(tone, 0.7))
				last = at
			_line(camera, last, eye, Color(tone, 0.7))
		_line(camera, eye, enemy.home() + Vector3.UP * 0.15, Color(1.0, 1.0, 1.0, 0.25))
	var above := enemy.global_position + Vector3.UP * (data.size.height + 1.1)
	if camera.is_position_behind(above):
		return
	var life := enemy.damageable
	var word := "%s %d  %s / %s\n%s %.1f s%s\n%d / %d   daze %d" % [
		data.id, enemy.level, data.rank.id, data.role.id,
		"ASLEEP" if enemy.is_asleep else String(Enemy.State.find_key(enemy.state)), enemy.state_time,
		"  %s" % enemy.attack.id if enemy.is_attacking() else "  %s" % enemy.gesture if not enemy.gesture.is_empty() else "",
		ceili(life.health), ceili(life.maximum_health), roundi(life.daze),
	]
	_write(camera.unproject_position(above) - Vector2(70.0, 0.0), word, tone)


func _line(camera: Camera3D, from: Vector3, to: Vector3, tone: Color) -> void:
	if camera.is_position_behind(from) or camera.is_position_behind(to):
		return
	_canvas.draw_line(camera.unproject_position(from), camera.unproject_position(to), tone, 2.0)


func _write(place: Vector2, text: String, tone: Color) -> void:
	var font := ThemeDB.fallback_font
	for index in range(text.split("\n").size()):
		var line := text.split("\n")[index]
		var at := place + Vector2(0.0, index * 17.0)
		_canvas.draw_string_outline(font, at, line, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, 6, INK)
		_canvas.draw_string(font, at, line, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, tone)
