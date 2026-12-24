class_name CombatHud
extends CanvasLayer
## Shows only what the fight needs: health, energy, the weapon and its rounds, a crosshair
## for guns, and bars over the machines nearby. It hides when no weapon is out and nobody is hurt.

const LIME := Color(0.72, 1.0, 0.1)
const VIOLET := Color(0.55, 0.3, 1.0)
const GOLD := Color(1.0, 0.8, 0.25)
const RED := Color(1.0, 0.28, 0.3)
const INK := Color(0.07, 0.05, 0.12, 0.82)
const BAR_RANGE := 28.0
const NOTICE_TIME := 0.9

@export var combat_path: NodePath = ^"../Combat"

var _canvas: Control
var _notice: String = ""
var _notice_left: float = 0.0
var _notice_color := Color.WHITE
var _shown_health: float = 1.0
var _tint: float = 0.0
var _hit_left: float = 0.0

@onready var _combat: PlayerCombat = get_node(combat_path) as PlayerCombat


func _ready() -> void:
	_canvas = Control.new()
	_canvas.set_anchors_preset(Control.PRESET_FULL_RECT)
	_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_canvas)
	_canvas.draw.connect(_draw_hud)
	_combat.dodged_perfectly.connect(func() -> void: _say("PERFECT DODGE", VIOLET.lightened(0.35)))
	_combat.parried.connect(func() -> void: _say("PARRY", GOLD))
	_combat.fell.connect(func() -> void: _say("DOWN", RED))
	_combat.strike.landed.connect(_mark_hit)
	_combat.gunplay.landed.connect(_mark_hit)


func _say(text: String, color: Color) -> void:
	_notice = text
	_notice_color = color
	_notice_left = NOTICE_TIME


func _mark_hit(_hit: CombatHit, result: Damageable.Result) -> void:
	if result == Damageable.Result.LANDED:
		_hit_left = 0.12


func _process(delta: float) -> void:
	_notice_left = maxf(_notice_left - delta, 0.0)
	_hit_left = maxf(_hit_left - delta, 0.0)
	var life := _combat.damageable
	_shown_health = lerpf(_shown_health, life.health / life.maximum_health, 1.0 - exp(-9.0 * delta))
	_tint = move_toward(_tint, 1.0 if CombatClock.enemy_scale() < 1.0 else 0.0, delta * 5.0)
	_canvas.queue_redraw()


func _draw_hud() -> void:
	var size := _canvas.size
	if _tint > 0.0:
		_canvas.draw_rect(Rect2(Vector2.ZERO, size), Color(VIOLET, 0.16 * _tint))
	var is_hurt := _shown_health < 0.995
	if _combat.weapon == null and not is_hurt and _notice_left <= 0.0:
		return
	_draw_targets()
	_draw_vitals(size)
	if _combat.weapon != null:
		_draw_weapons(size)
		if _combat.weapon.is_gun():
			_draw_crosshair(size * 0.5)
	if _notice_left > 0.0:
		var fade := minf(_notice_left * 3.0, 1.0)
		_text(Vector2(size.x * 0.5, size.y * 0.3), _notice, 34, Color(_notice_color, fade), true)


## A slanted bar, the way the rest of the interface leans.
func _bar(place: Vector2, extent: Vector2, value: float, color: Color) -> void:
	var slant := Vector2(extent.y * 0.6, 0.0)
	var outline := PackedVector2Array([
		place + slant, place + Vector2(extent.x, 0.0) + slant, place + extent, place + Vector2(0.0, extent.y)
	])
	_canvas.draw_colored_polygon(outline, INK)
	var length := extent.x * clampf(value, 0.0, 1.0)
	if length < 1.0:
		return
	_canvas.draw_colored_polygon(PackedVector2Array([
		place + slant, place + Vector2(length, 0.0) + slant,
		place + Vector2(length, extent.y), place + Vector2(0.0, extent.y),
	]), color)


func _text(
	place: Vector2, text: String, font_size: int, color: Color, is_centered: bool = false
) -> void:
	var font := ThemeDB.fallback_font
	var start := place
	if is_centered:
		start.x -= font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x * 0.5
	var edge := Color(INK, color.a)
	_canvas.draw_string_outline(font, start, text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, 8, edge)
	_canvas.draw_string(font, start, text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, color)


func _draw_vitals(size: Vector2) -> void:
	var width := minf(size.x * 0.34, 380.0)
	var place := Vector2((size.x - width) * 0.5, size.y - 58.0)
	_bar(place, Vector2(width, 14.0), _shown_health, RED if _shown_health < 0.3 else Color.WHITE)
	var is_full := _combat.energy >= PlayerCombat.MAXIMUM_ENERGY
	var energy := _combat.energy / PlayerCombat.MAXIMUM_ENERGY
	_bar(place + Vector2(0.0, 20.0), Vector2(width * 0.7, 7.0), energy, LIME if is_full else VIOLET)
	if is_full:
		_text(place + Vector2(width * 0.74, 31.0), "Q  READY", 16, LIME)


func _draw_weapons(size: Vector2) -> void:
	var right := size.x - 36.0
	var top := size.y - 176.0
	for index in range(_combat.weapons.size()):
		var data := _combat.weapons[index]
		var is_held := data == _combat.weapon
		var width := 210.0 if is_held else 150.0
		var place := Vector2(right - width, top + index * 34.0)
		_bar(place, Vector2(width, 28.0), 1.0 if is_held else 0.0, LIME)
		var ink := Color(0.07, 0.05, 0.12) if is_held else Color(1.0, 1.0, 1.0, 0.75)
		var font := ThemeDB.fallback_font
		var label := "%d  %s" % [index + 1, data.display_name]
		_canvas.draw_string(font, place + Vector2(24.0, 20.0), label, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, ink)
	if _combat.weapon.is_gun():
		var gun := _combat.gunplay
		var count := "RELOADING" if gun.is_reloading() else "%d / %d" % [gun.rounds(), _combat.weapon.magazine_size]
		_text(Vector2(right - 210.0, top - 14.0), count, 26, RED if gun.rounds() == 0 else Color.WHITE)


func _draw_crosshair(middle: Vector2) -> void:
	var gun := _combat.gunplay
	var camera := _canvas.get_viewport().get_camera_3d()
	if gun.is_reloading() or camera == null:
		return
	var spread := Gunplay.spread_for(_combat.weapon, gun.is_aiming, gun.added_spread)
	var pixels := middle.y / tan(deg_to_rad(camera.fov * 0.5)) * tan(deg_to_rad(spread))
	var gap := pixels + 5.0
	var tone := RED if gun.is_raised() and gun.is_on_target else Color.WHITE
	for way: Vector2 in [Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT]:
		_canvas.draw_line(middle + way * gap, middle + way * (gap + 9.0), INK, 5.0)
		_canvas.draw_line(middle + way * gap, middle + way * (gap + 9.0), tone, 2.0)
	_canvas.draw_circle(middle, 2.0, LIME)
	if _hit_left > 0.0:
		for way: Vector2 in [Vector2(1, 1), Vector2(-1, 1), Vector2(1, -1), Vector2(-1, -1)]:
			_canvas.draw_line(middle + way * 7.0, middle + way * 14.0, LIME, 3.0)


func _draw_targets() -> void:
	var camera := _canvas.get_viewport().get_camera_3d()
	if camera == null:
		return
	for node: Node3D in _canvas.get_tree().get_nodes_in_group(PlayerCombat.TARGET_GROUP):
		var life := Damageable.of(node)
		var above := node.global_position + Vector3.UP * 2.45
		var distance := node.global_position.distance_to(_combat.body.global_position)
		if life == null or not life.is_alive() or distance > BAR_RANGE or camera.is_position_behind(above):
			continue
		var is_chosen := node == _combat.target or node == _combat.lock_target
		if not is_chosen and life.health >= life.maximum_health and distance > 14.0:
			continue
		var place := camera.unproject_position(above)
		var width := 104.0
		var start := place - Vector2(width * 0.5, 0.0)
		_bar(start, Vector2(width, 7.0), life.health / life.maximum_health, RED)
		if life.daze_limit > 0.0:
			var tone := LIME if life.is_dazed() else GOLD
			_bar(start + Vector2(0.0, 10.0), Vector2(width, 5.0), life.daze / life.daze_limit, tone)
		if life.is_dazed():
			_text(place - Vector2(0.0, 8.0), "DAZED", 16, GOLD, true)
		if is_chosen:
			_draw_mark(camera.unproject_position(node.global_position + Vector3.UP), node == _combat.lock_target)


func _draw_mark(place: Vector2, is_locked: bool) -> void:
	var reach := 15.0 if is_locked else 7.0
	var corners := PackedVector2Array([
		place + Vector2.UP * reach, place + Vector2.RIGHT * reach,
		place + Vector2.DOWN * reach, place + Vector2.LEFT * reach, place + Vector2.UP * reach,
	])
	_canvas.draw_polyline(corners, INK, 5.0)
	_canvas.draw_polyline(corners, LIME if is_locked else Color(1.0, 1.0, 1.0, 0.8), 2.0)
