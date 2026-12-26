class_name ScopeView
extends CanvasLayer
## The picture inside a scope: a dark tube around a round view, fine cross hairs, the distance,
## the magnification, the rounds left, and an arc that closes while the shot gathers focus.
## It also hides the player and the gun from the eye that now looks through them.

const PIECES := 96
## Radius of the round view against half the height of the screen.
const REACH := 0.78
const HIT_TIME := 0.16

var _combat: PlayerCombat
var _canvas := Control.new()
var _hidden: Array[GeometryInstance3D] = []
var _hit_left: float = 0.0
var _is_strong_hit: bool = false
var _is_open: bool = false


func setup(combat: PlayerCombat) -> void:
	_combat = combat
	# Under the interface, over the world.
	layer = 0
	_canvas.set_anchors_preset(Control.PRESET_FULL_RECT)
	_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_canvas.texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED
	add_child(_canvas)
	_canvas.draw.connect(_draw_scope)
	_canvas.hide()
	combat.gunplay.landed.connect(_mark_hit)
	# After the camera rig has decided this frame's view.
	process_priority = 10


func _exit_tree() -> void:
	_show_player(true)


func _mark_hit(hit: CombatHit, result: Damageable.Result) -> void:
	if result == Damageable.Result.LANDED:
		_hit_left = HIT_TIME
		_is_strong_hit = hit.is_weak_point


func _process(delta: float) -> void:
	_hit_left = maxf(_hit_left - delta, 0.0)
	var rig := _combat.camera_rig
	if rig.is_in_scope() != _is_open:
		_is_open = rig.is_in_scope()
		_show_player(not _is_open)
		if _is_open:
			_combat.play_sound(&"scope_in")
	_canvas.visible = rig.scope_blend() > 0.0
	if _canvas.visible:
		_canvas.queue_redraw()


## Shadows stay, so that the ground still shows someone standing there.
func _show_player(is_shown: bool) -> void:
	if is_shown:
		for part in _hidden:
			if is_instance_valid(part):
				part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		_hidden.clear()
		return
	for part: MeshInstance3D in _combat.body.get_node(^"VisualRoot").find_children("*", "MeshInstance3D", true, false):
		if part.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_ON:
			part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
			_hidden.append(part)


func _draw_scope() -> void:
	var size := _canvas.size
	var middle := size * 0.5
	var blend := _combat.camera_rig.scope_blend()
	var data := _combat.weapon
	if _is_open and data != null:
		var radius := middle.y * REACH
		_draw_tube(middle, radius)
		_draw_cross(middle, radius)
		_draw_focus(middle, radius)
		_draw_words(middle, radius)
	# The eye blinks while it moves to the glass and back.
	var dark := 1.0 - absf(blend * 2.0 - 1.0)
	if dark > 0.0:
		_canvas.draw_rect(Rect2(Vector2.ZERO, size), Color(UiStyle.INK, minf(dark * 1.6, 1.0)))


func _draw_tube(middle: Vector2, radius: float) -> void:
	var outer := middle.length() + 40.0
	_band(middle, radius, outer, Color(UiStyle.INK, 1.0), Color(UiStyle.INK, 1.0))
	# The glass darkens towards its rim.
	_band(middle, radius * 0.8, radius + 1.0, Color(UiStyle.INK, 0.0), Color(UiStyle.INK, 0.6))
	_canvas.draw_arc(middle, radius + 5.0, 0.0, TAU, PIECES, UiStyle.VIOLET, 4.0, true)
	for side in range(4):
		var turn := side * PI * 0.5 + PI * 0.25
		_canvas.draw_arc(middle, radius + 13.0, turn - 0.2, turn + 0.2, 16, UiStyle.LIME, 6.0, true)


func _band(middle: Vector2, near: float, far: float, near_color: Color, far_color: Color) -> void:
	for index in range(PIECES):
		var a := Vector2.from_angle(TAU * index / PIECES)
		var b := Vector2.from_angle(TAU * (index + 1) / PIECES)
		_canvas.draw_polygon(
			PackedVector2Array([middle + a * near, middle + b * near, middle + b * far, middle + a * far]),
			PackedColorArray([near_color, near_color, far_color, far_color])
		)


func _draw_cross(middle: Vector2, radius: float) -> void:
	var gun := _combat.gunplay
	var tone := UiStyle.RED if gun.is_on_target else UiStyle.INK
	var light := Color(UiStyle.PAPER, 0.55)
	for way: Vector2 in [Vector2.LEFT, Vector2.RIGHT, Vector2.DOWN, Vector2.UP]:
		var side := way.orthogonal()
		# A pale edge keeps the dark hairs visible at night.
		_canvas.draw_line(middle + way * radius * 0.05, middle + way * radius, light, 4.0)
		_canvas.draw_line(middle + way * radius * 0.05, middle + way * radius, tone, 2.0)
		_canvas.draw_line(middle + way * radius * 0.52, middle + way * radius, UiStyle.INK, 7.0)
		if way == Vector2.UP:
			continue
		for mark in range(1, 5):
			var at := middle + way * radius * 0.1 * mark
			var half := radius * (0.018 if mark % 2 == 1 else 0.03)
			_canvas.draw_line(at - side * half, at + side * half, light, 4.0)
			_canvas.draw_line(at - side * half, at + side * half, tone, 2.0)
	_canvas.draw_circle(middle, 4.0, UiStyle.INK)
	_canvas.draw_circle(middle, 2.6, UiStyle.RED if gun.is_on_target else UiStyle.LIME)
	if _hit_left > 0.0:
		var out := radius * 0.05 * (1.0 + 1.0 - _hit_left / HIT_TIME)
		var color := UiStyle.GOLD if _is_strong_hit else UiStyle.PAPER
		for way: Vector2 in [Vector2(1, 1), Vector2(-1, 1), Vector2(1, -1), Vector2(-1, -1)]:
			_canvas.draw_line(middle + way * out, middle + way * (out + radius * 0.045), UiStyle.INK, 8.0)
			_canvas.draw_line(middle + way * out, middle + way * (out + radius * 0.045), color, 4.0)


## Two arcs close around the middle; closed, they turn lime and tighten.
func _draw_focus(middle: Vector2, radius: float) -> void:
	var focus := _combat.gunplay.focus
	if focus <= 0.0:
		return
	var is_full := focus >= 1.0
	var reach := radius * (0.2 if is_full else lerpf(0.34, 0.24, focus))
	var half := PI * 0.5 * focus
	for side: float in [0.0, PI]:
		_canvas.draw_arc(middle, reach, side - half, side + half, 40, UiStyle.INK, 8.0, true)
		_canvas.draw_arc(middle, reach, side - half, side + half, 40, UiStyle.LIME if is_full else UiStyle.VIOLET, 4.0, true)


func _draw_words(middle: Vector2, radius: float) -> void:
	var gun := _combat.gunplay
	var far := "%d M" % roundi(gun.aim_distance) if gun.aim_distance < _combat.weapon.shot_range - 1.0 else "--- M"
	UiStyle.write(_canvas, middle + Vector2(radius * 0.12, radius * 0.3), far, UiStyle.LEAD, UiStyle.PAPER, UiStyle.RIM, UiStyle.heavy())
	var zoom := "x%d" % roundi(_combat.camera_rig.scope_zoom())
	UiStyle.write(_canvas, middle + Vector2(-radius * 0.12 - UiStyle.text_width(zoom, UiStyle.LEAD, UiStyle.heavy()), radius * 0.3), zoom, UiStyle.LEAD, UiStyle.LIME, UiStyle.RIM, UiStyle.heavy())
	if gun.focus >= 1.0:
		UiStyle.write(_canvas, middle + Vector2(-UiStyle.text_width("FOCUSED", UiStyle.SMALL) * 0.5, -radius * 0.26), "FOCUSED", UiStyle.SMALL, UiStyle.LIME, UiStyle.RIM)
	var count := _combat.weapon.magazine_size
	for index in range(count):
		var pip := Rect2(middle + Vector2((index - count * 0.5) * 24.0, radius * 0.82), Vector2(24.0, 12.0))
		UiStyle.slab(_canvas, pip.grow(2.0), UiStyle.INK)
		UiStyle.slab(_canvas, pip, UiStyle.LIME if index < gun.rounds() else UiStyle.GRAY.darkened(0.5))
	var life := gun.aimed_at
	if not is_instance_valid(life) or not life.is_alive():
		return
	var bar := Rect2(middle + Vector2(-radius * 0.25, -radius * 0.42), Vector2(radius * 0.5, 9.0))
	UiStyle.slab(_canvas, bar.grow(3.0), UiStyle.INK)
	var share := life.health / life.maximum_health
	if share * bar.size.x > 6.0:
		UiStyle.slab(_canvas, Rect2(bar.position, Vector2(bar.size.x * share, bar.size.y)), UiStyle.RED)
