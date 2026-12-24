class_name CombatHud
extends CanvasLayer
## Shows what the player needs in the world: health, energy, the weapons and their rounds, a
## crosshair for guns, bars over the machines nearby, and the name of a new area.

const LIME := UiStyle.LIME
const VIOLET := UiStyle.VIOLET
const GOLD := UiStyle.GOLD
const RED := UiStyle.RED
const INK := Color(0.07, 0.05, 0.12, 0.82)
const BAR_RANGE := 28.0
const NOTICE_TIME := 0.9
const SLOT_SPEED := 7.0
## Outlines of the weapons, about 76 by 20 pixels.
static var ICONS: Dictionary[StringName, PackedVector2Array] = {
	&"sword": PackedVector2Array([
		Vector2(0, -2), Vector2(14, -2), Vector2(14, -7), Vector2(18, -7), Vector2(18, -3),
		Vector2(66, -3), Vector2(74, 3), Vector2(18, 3), Vector2(18, 7), Vector2(14, 7), Vector2(14, 2), Vector2(0, 2),
	]),
	&"greatsword": PackedVector2Array([
		Vector2(0, -2), Vector2(16, -2), Vector2(16, -9), Vector2(64, -9), Vector2(76, 1),
		Vector2(68, 8), Vector2(22, 8), Vector2(16, 3), Vector2(0, 3),
	]),
	&"pistol": PackedVector2Array([
		Vector2(16, -8), Vector2(58, -8), Vector2(58, 0), Vector2(36, 0), Vector2(33, 4),
		Vector2(29, 4), Vector2(26, 11), Vector2(16, 11), Vector2(20, 0), Vector2(16, -2),
	]),
	&"sniper": PackedVector2Array([
		Vector2(0, -4), Vector2(14, -5), Vector2(17, -12), Vector2(38, -12), Vector2(38, -7), Vector2(76, -5),
		Vector2(76, -1), Vector2(36, 0), Vector2(33, 9), Vector2(27, 9), Vector2(28, 1), Vector2(22, 1),
		Vector2(20, 8), Vector2(14, 8), Vector2(15, 0), Vector2(0, 6),
	]),
	&"rifle": PackedVector2Array([
		Vector2(0, -4), Vector2(18, -5), Vector2(24, -9), Vector2(48, -9), Vector2(50, -5),
		Vector2(76, -5), Vector2(76, -1), Vector2(50, 0), Vector2(44, 9), Vector2(37, 9),
		Vector2(38, 1), Vector2(28, 1), Vector2(25, 8), Vector2(19, 8), Vector2(20, 1), Vector2(0, 7),
	]),
}

@export var combat_path: NodePath = ^"../Combat"

var _canvas: Control
var _notice: String = ""
var _notice_left: float = 0.0
var _notice_color := Color.WHITE
var _shown_health: float = 1.0
var _tint: float = 0.0
var _hit_left: float = 0.0
var _slot_lit := PackedFloat32Array()
var _banner := AreaBanner.new()

@onready var _combat: PlayerCombat = get_node(combat_path) as PlayerCombat


func _ready() -> void:
	_canvas = Control.new()
	_canvas.set_anchors_preset(Control.PRESET_FULL_RECT)
	_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_canvas.texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED
	add_child(_canvas)
	add_child(_banner)
	_slot_lit.resize(_combat.weapons.size())
	_canvas.draw.connect(_draw_hud)
	_combat.dodged_perfectly.connect(func() -> void: _say("PERFECT DODGE", VIOLET.lightened(0.35)))
	_combat.parried.connect(func() -> void: _say("PARRY", GOLD))
	_combat.fell.connect(func() -> void: _say("DOWN", RED))
	_combat.strike.landed.connect(_mark_hit)
	_combat.gunplay.landed.connect(_mark_hit)
	_watch_area.call_deferred()


## A world without named areas has no tracker.
func _watch_area() -> void:
	var tracker := get_tree().get_first_node_in_group(AreaTracker.GROUP) as AreaTracker
	if tracker != null:
		tracker.entered.connect(announce)


func announce(area: String) -> void:
	_banner.announce(area)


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
	for index in range(_slot_lit.size()):
		var is_held := _combat.weapons[index] == _combat.weapon
		_slot_lit[index] = move_toward(_slot_lit[index], 1.0 if is_held else 0.0, delta * SLOT_SPEED)
	_canvas.queue_redraw()


func _draw_hud() -> void:
	var size := _canvas.size
	if _tint > 0.0:
		_canvas.draw_rect(Rect2(Vector2.ZERO, size), Color(VIOLET, 0.16 * _tint))
	_draw_targets()
	_draw_vitals(Vector2(52.0, size.y - 132.0))
	_draw_weapons(size)
	if _combat.weapon != null and _combat.weapon.is_gun():
		_draw_crosshair(size * 0.5)
	if _notice_left > 0.0:
		_draw_notice(Vector2(size.x * 0.5, size.y * 0.3))


## A short word on a slab that snaps open and thins away.
func _draw_notice(middle: Vector2) -> void:
	var age := NOTICE_TIME - _notice_left
	var width := (UiStyle.text_width(_notice, 40) + 110.0) * (1.0 - pow(1.0 - minf(age * 9.0, 1.0), 3.0))
	var height := 58.0 * minf(_notice_left * 7.0, 1.0)
	if height < 6.0 or width < 40.0:
		return
	var slab := Rect2(middle - Vector2(width, height) * 0.5, Vector2(width, height))
	UiStyle.slab(_canvas, Rect2(slab.position + Vector2(8.0, 7.0), slab.size), _notice_color)
	UiStyle.slab(_canvas, slab, UiStyle.INK)
	if height > 50.0 and age > 0.06:
		var start := middle - Vector2(UiStyle.text_width(_notice, 40) * 0.5, -14.0)
		UiStyle.write(_canvas, start, _notice, 40, _notice_color)


## A slanted bar, the way the rest of the interface leans.
func _bar(place: Vector2, extent: Vector2, value: float, color: Color) -> void:
	UiStyle.slab(_canvas, Rect2(place - Vector2(3.0, 2.0), extent + Vector2(6.0, 4.0)), INK)
	var length := extent.x * clampf(value, 0.0, 1.0)
	if length > extent.y * UiStyle.SLANT * 2.0 + 1.0:
		UiStyle.slab(_canvas, Rect2(place, Vector2(length, extent.y)), color)


func _draw_vitals(place: Vector2) -> void:
	var plate := Rect2(place, Vector2(474.0, 92.0))
	UiStyle.slab(_canvas, Rect2(place + Vector2(-9.0, 9.0), plate.size), Color(LIME, 1.0))
	UiStyle.slab(_canvas, plate, Color(UiStyle.INK, 0.94))
	UiStyle.dots(_canvas, UiStyle.corners(Rect2(plate.end.x - 210.0, place.y, 210.0, 92.0)), Color(1.0, 1.0, 1.0, 0.1))
	var life := _combat.damageable
	var is_low := life.health < life.maximum_health * 0.3
	var tab := Rect2(place, Vector2(128.0, 92.0))
	UiStyle.slab(_canvas, tab, RED if is_low else UiStyle.PAPER)
	var count := str(ceili(life.health))
	var width := UiStyle.text_width(count, 46)
	UiStyle.write(_canvas, place + Vector2(66.0 - width * 0.5, 58.0), count, 46, UiStyle.INK)
	UiStyle.write(_canvas, place + Vector2(34.0, 80.0), "HP", 16, UiStyle.INK)

	# The pale part behind the bar is what the last blow took.
	var bar := place + Vector2(142.0, 20.0)
	var extent := Vector2(300.0, 22.0)
	_bar(bar, extent, _shown_health, RED.lerp(UiStyle.PAPER, 0.35))
	var now := life.health / life.maximum_health
	if now * extent.x > 14.0:
		UiStyle.slab(_canvas, Rect2(bar, Vector2(extent.x * now, extent.y)), RED if is_low else UiStyle.PAPER)

	var is_full := _combat.energy >= PlayerCombat.MAXIMUM_ENERGY
	var energy := _combat.energy / PlayerCombat.MAXIMUM_ENERGY
	const CELLS := 5
	for index in range(CELLS):
		var cell := Rect2(place + Vector2(132.0 + index * 35.0, 57.0), Vector2(36.0, 14.0))
		UiStyle.slab(_canvas, cell, Color(1.0, 1.0, 1.0, 0.16))
		var share := clampf(energy * CELLS - index, 0.0, 1.0)
		if share * cell.size.x > 9.0:
			UiStyle.slab(_canvas, Rect2(cell.position, Vector2(cell.size.x * share, 14.0)), LIME if is_full else VIOLET)
	var glow := 0.6 + 0.4 * sin(Time.get_ticks_msec() * 0.012) if is_full else 0.35
	var ready := place + Vector2(318.0, 52.0)
	var key := UiStyle.binding(&"ultimate", GameMenu.is_gamepad_in_use)
	if is_full:
		ready.x += UiStyle.key(_canvas, ready + Vector2(0.0, -1.0), key) + 8.0
	UiStyle.write(_canvas, ready + Vector2(0.0, 19.0), "ULTIMATE", 18, Color(LIME if is_full else UiStyle.PAPER, glow))


func _draw_weapons(size: Vector2) -> void:
	const ROW := 42.0
	var count := _combat.weapons.size()
	var bottom := size.y - 40.0
	for index in range(count):
		var data := _combat.weapons[index]
		var lit := _slot_lit[index]
		var extent := Vector2(lerpf(150.0, 296.0, lit), 36.0)
		var place := Vector2(size.x - 40.0 - extent.x, bottom - (count - index) * ROW)
		var slab := Rect2(place, extent)
		if lit > 0.0:
			UiStyle.slab(_canvas, Rect2(place + Vector2(-7.0, 6.0), extent), Color(UiStyle.PAPER, lit))
		UiStyle.slab(_canvas, slab, Color(UiStyle.INK, 0.86).lerp(LIME, lit))
		var tone := Color(UiStyle.PAPER, 0.8).lerp(UiStyle.INK, lit)
		UiStyle.write(_canvas, place + Vector2(18.0, 26.0), str(index + 1), 20, tone)
		_draw_icon(data.id, place + Vector2(44.0, 18.0), tone)
		if lit > 0.3:
			var ink := Color(UiStyle.INK, (lit - 0.3) / 0.7)
			UiStyle.write(_canvas, place + Vector2(132.0, 26.0), data.display_name.to_upper(), 20, ink)
	if _combat.weapon != null and _combat.weapon.is_gun():
		_draw_rounds(Vector2(size.x - 40.0, bottom - count * ROW - 22.0))


func _draw_rounds(corner: Vector2) -> void:
	var gun := _combat.gunplay
	var tone := RED if gun.rounds() == 0 or gun.is_reloading() else UiStyle.PAPER
	var rest := "/ %d" % _combat.weapon.magazine_size
	var left := "RELOADING" if gun.is_reloading() else str(gun.rounds())
	var letters := 34 if gun.is_reloading() else 58
	if gun.is_reloading():
		rest = ""
	var width := UiStyle.text_width(left, letters)
	var tail := UiStyle.text_width(rest, 24) + 14.0 if not rest.is_empty() else 0.0
	UiStyle.write(_canvas, corner - Vector2(width + tail + 14.0, 0.0), left, letters, tone, 12)
	if not rest.is_empty():
		UiStyle.write(_canvas, corner - Vector2(tail + 4.0, 0.0), rest, 24, UiStyle.PAPER, 8)


## A small silhouette of the weapon, drawn from its middle left.
func _draw_icon(id: StringName, place: Vector2, tone: Color) -> void:
	var points := ICONS.get(id, PackedVector2Array()) as PackedVector2Array
	if points.is_empty():
		return
	_canvas.draw_set_transform(place)
	_canvas.draw_colored_polygon(points, tone)
	_canvas.draw_set_transform(Vector2.ZERO)


func _draw_crosshair(middle: Vector2) -> void:
	var gun := _combat.gunplay
	var camera := _canvas.get_viewport().get_camera_3d()
	if gun.is_reloading() or camera == null or _combat.camera_rig.scope_blend() > 0.0:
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
			var half := UiStyle.text_width("DAZED", 20) * 0.5
			UiStyle.write(_canvas, place - Vector2(half, 9.0), "DAZED", 20, GOLD, 8)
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
