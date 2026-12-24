class_name HudTargets
extends HudPart
## Everything that belongs to a place in the world: bars over the machines, the mark on the
## chosen one, the crosshair, and the way a blow came from.

signal enemy_struck(amount: float, was_open: bool)

const RANGE := 28.0
const NEAR := 14.0
const PLATE := 156.0
const SMALL_PLATE := 92.0
const HIT_TIME := 0.16
const HURT_TIME := 1.0
## The leader's bar is this much wider.
const LEADER_PLATE := 1.6
## The chosen target's bar stays this far inside the screen.
const MARGIN := Vector2(120.0, 96.0)

## A scope draws its own mark in place of the crosshair.
var is_scoped: bool = false
var _late: Dictionary[int, float] = {}
var _hit_left: float = 0.0
var _is_strong_hit: bool = false
var _hurt_left: float = 0.0
var _hurt_from := Vector3.ZERO
var _was_drawn: bool = false


func _init() -> void:
	super()
	set_anchors_preset(Control.PRESET_FULL_RECT)


func mark_hit(is_strong: bool) -> void:
	_hit_left = HIT_TIME
	_is_strong_hit = is_strong


func mark_hurt(source: Node3D) -> void:
	if is_instance_valid(source):
		_hurt_left = HURT_TIME
		_hurt_from = source.global_position


## The nearest living enemy within a distance, or null.
func enemy_within(reach: float) -> Node3D:
	var best: Node3D = null
	for node: Node3D in get_tree().get_nodes_in_group(PlayerCombat.TARGET_GROUP):
		var gap := node.global_position.distance_to(combat.body.global_position)
		var life := Damageable.of(node)
		if gap < reach and life != null and life.is_alive():
			best = node
			reach = gap
	return best


func update(delta: float) -> void:
	_hit_left = maxf(_hit_left - delta, 0.0)
	_hurt_left = maxf(_hurt_left - delta, 0.0)
	var is_needed := _hurt_left > 0.0 or combat.weapon != null and combat.weapon.is_gun()
	for node: Node3D in get_tree().get_nodes_in_group(PlayerCombat.TARGET_GROUP):
		var life := Damageable.of(node)
		if life == null:
			continue
		var blow := _on_enemy_damaged.bind(life)
		if not life.damaged.is_connected(blow):
			life.damaged.connect(blow)
		var id := node.get_instance_id()
		var share := life.health / life.maximum_health
		_late[id] = maxf(move_toward(_late.get(id, share), share, delta * 0.45), share)
		is_needed = is_needed or _is_shown(node, life)
	presence = 1.0
	visible = is_needed or _was_drawn
	if visible:
		queue_redraw()
	_was_drawn = is_needed


func _on_enemy_damaged(hit: CombatHit, amount: float, life: Damageable) -> void:
	if hit.source == combat.body:
		enemy_struck.emit(amount, life.is_dazed())


func _is_chosen(node: Node3D) -> bool:
	return node == combat.target or node == combat.lock_target


func _is_shown(node: Node3D, life: Damageable) -> bool:
	if not life.is_alive():
		return false
	var gap := node.global_position.distance_to(combat.body.global_position)
	if gap > RANGE:
		return node == combat.lock_target
	return _is_chosen(node) or _is_warning(node) or life.health < life.maximum_health or gap < NEAR and combat.weapon != null


## An enemy that is about to strike.
func _is_warning(node: Node3D) -> bool:
	return node is Enemy and (node as Enemy).state == Enemy.State.WARNING and not (node as Enemy).attack.is_help()


func _draw() -> void:
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return
	var chosen: Node3D = null
	for node: Node3D in get_tree().get_nodes_in_group(PlayerCombat.TARGET_GROUP):
		var life := Damageable.of(node)
		if life == null or not _is_shown(node, life):
			continue
		if _is_chosen(node) and (chosen == null or node == combat.lock_target):
			if chosen != null:
				_draw_enemy(camera, chosen, false)
			chosen = node
		else:
			_draw_enemy(camera, node, false)
	# The chosen one lies over the others.
	if chosen != null:
		_draw_enemy(camera, chosen, true)
	if combat.weapon != null and combat.weapon.is_gun() and not is_scoped:
		_draw_crosshair(camera)
	if _hurt_left > 0.0:
		_draw_hurt(camera)
	for enemy: Node3D in get_tree().get_nodes_in_group(PlayerCombat.TARGET_GROUP):
		if _is_warning(enemy) and not camera.is_position_in_frustum(enemy.global_position + Vector3.UP):
			_draw_way(camera, enemy.global_position, 0.0, _warning_tone(enemy))


func _draw_enemy(camera: Camera3D, node: Node3D, is_chosen: bool) -> void:
	var life := Damageable.of(node)
	var above := node.global_position + Vector3.UP * (life.body_height + 0.7)
	if camera.is_position_behind(above):
		return
	var place := camera.unproject_position(above)
	if is_chosen:
		place = place.clamp(MARGIN, size - MARGIN)
	var wide := PLATE if is_chosen else SMALL_PLATE
	var enemy := node as Enemy
	if enemy != null and enemy.data.rank.has_boss_bar:
		wide *= LEADER_PLATE
	var high := 10.0 if is_chosen else 6.0
	var bar := Rect2(place.x - wide * 0.5, place.y - 16.0, wide, high)
	var share := life.health / life.maximum_health
	UiStyle.meter(self, bar, 1.0, UiStyle.SHADE)
	UiStyle.fill(self, bar, _late.get(node.get_instance_id(), share), UiStyle.PAPER)
	UiStyle.fill(self, bar, share, UiStyle.RED)
	if life.daze_limit > 0.0:
		var daze := life.daze / life.daze_limit
		var low := Rect2(bar.position + Vector2(-high * UiStyle.SLANT - 1.0, high + 5.0), Vector2(wide, high * 0.7))
		UiStyle.meter(self, low, 1.0, UiStyle.SHADE)
		UiStyle.fill(self, low, daze, UiStyle.GOLD)
		if is_chosen and daze > 0.0 and not life.is_dazed():
			UiStyle.write(self, Vector2(low.end.x + 8.0, low.end.y + 3.0), "%d%%" % roundi(daze * 100.0), 18, UiStyle.GOLD, 8)
	if enemy != null:
		_draw_rank(enemy, bar, is_chosen)
	if life.is_dazed():
		var text := "DAZED  x1.5" if is_chosen else "DAZED"
		var letters := 24 if is_chosen else 18
		UiStyle.write(self, Vector2(place.x - UiStyle.text_width(text, letters) * 0.5, bar.position.y - 8.0), text, letters, UiStyle.GOLD, 10)
	if is_chosen:
		var chest := node.global_position + Vector3.UP
		if not camera.is_position_behind(chest):
			_draw_mark(camera.unproject_position(chest), node == combat.lock_target)


## Gold can be parried, red can only be dodged; the same colours as the ring on the enemy.
func _warning_tone(enemy: Enemy) -> Color:
	return UiStyle.GOLD if enemy.attack.parry_time > 0.0 else UiStyle.RED


## The name of the chosen one, a stone for an elite, a crown for a leader, and a spike that
## fills until the blow falls.
func _draw_rank(enemy: Enemy, bar: Rect2, is_chosen: bool) -> void:
	var mark := Vector2(bar.position.x - 13.0, bar.position.y + bar.size.y * 0.5)
	if enemy.data.rank.has_boss_bar:
		UiStyle.rimmed(self, PackedVector2Array([
			mark + Vector2(-10, 7), mark + Vector2(-12, -7), mark + Vector2(-5, -1), mark + Vector2(0, -10),
			mark + Vector2(5, -1), mark + Vector2(12, -7), mark + Vector2(10, 7)
		]), UiStyle.GOLD)
	elif enemy.data.rank.budget_cost > 1:
		UiStyle.rimmed(self, PackedVector2Array([
			mark + Vector2.UP * 8.0, mark + Vector2.RIGHT * 6.0, mark + Vector2.DOWN * 8.0, mark + Vector2.LEFT * 6.0
		]), UiStyle.VIOLET_LIGHT)
	if is_chosen and not enemy.damageable.is_dazed():
		UiStyle.write(self, bar.position + Vector2(2.0, -9.0), enemy.data.display_name, 20, UiStyle.PAPER, 8)
	if _is_warning(enemy):
		var share := clampf(enemy.state_time / enemy.attack.warning, 0.0, 1.0)
		var top := Vector2(bar.end.x + 14.0, bar.position.y + bar.size.y * 0.5)
		var reach := 7.0 + 6.0 * share
		UiStyle.rimmed(self, PackedVector2Array([
			top + Vector2(-reach * 0.7, -reach), top + Vector2(reach * 0.7, -reach), top + Vector2(0.0, reach)
		]), _warning_tone(enemy))


## Four corners hold a locked target; a small diamond only suggests one.
func _draw_mark(place: Vector2, is_locked: bool) -> void:
	if not is_locked:
		if combat.weapon != null and not combat.weapon.is_gun():
			UiStyle.rimmed(self, PackedVector2Array([
				place + Vector2.UP * 6.0, place + Vector2.RIGHT * 6.0, place + Vector2.DOWN * 6.0, place + Vector2.LEFT * 6.0
			]), UiStyle.PAPER)
		return
	for turn in range(4):
		var way := Vector2.UP.rotated(turn * PI * 0.5)
		var side := Vector2(-way.y, way.x)
		var tip := place + way * 24.0
		var corner := PackedVector2Array([tip - way * 9.0 - side * 9.0, tip, tip - way * 9.0 + side * 9.0])
		draw_polyline(corner, UiStyle.INK, 7.0)
		draw_polyline(corner, UiStyle.LIME, 3.0, true)


func _draw_crosshair(camera: Camera3D) -> void:
	var gun := combat.gunplay
	var middle := size * 0.5
	if gun.is_reloading():
		draw_arc(middle, 21.0, 0.0, TAU, 40, UiStyle.SHADE, 7.0, true)
		draw_arc(middle, 21.0, -PI * 0.5, -PI * 0.5 + TAU * gun.reload_share(), 40, UiStyle.LIME, 3.5, true)
	else:
		var spread := Gunplay.spread_for(combat.weapon, gun.is_aiming, gun.added_spread)
		var gap := middle.y / tan(deg_to_rad(camera.fov * 0.5)) * tan(deg_to_rad(spread)) + 6.0
		var tone := UiStyle.RED if gun.is_raised() and gun.is_on_target else UiStyle.PAPER
		for way: Vector2 in [Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT]:
			draw_line(middle + way * (gap - 1.5), middle + way * (gap + 12.5), UiStyle.INK, 6.0)
			draw_line(middle + way * gap, middle + way * (gap + 11.0), tone, 2.5)
		draw_circle(middle, 4.0, UiStyle.INK)
		draw_circle(middle, 2.2, UiStyle.LIME)
	if _hit_left > 0.0:
		var reach := 10.0 + 8.0 * (1.0 - _hit_left / HIT_TIME)
		for way: Vector2 in [Vector2(1, 1), Vector2(-1, 1), Vector2(1, -1), Vector2(-1, -1)]:
			draw_line(middle + way * reach, middle + way * (reach + 9.0), UiStyle.INK, 7.0)
			draw_line(middle + way * reach, middle + way * (reach + 9.0), UiStyle.GOLD if _is_strong_hit else UiStyle.LIME, 3.5)


## A red splinter on a circle round the middle points at whoever struck the player.
func _draw_hurt(camera: Camera3D) -> void:
	_draw_way(camera, _hurt_from, 14.0 * (_hurt_left / HURT_TIME), Color(UiStyle.RED, minf(_hurt_left * 2.5, 1.0)))


func _draw_way(camera: Camera3D, place: Vector3, farther: float, tone: Color) -> void:
	var local := camera.global_basis.inverse() * (place - combat.body.global_position)
	var way := Vector2(local.x, local.z).normalized()
	if way == Vector2.ZERO:
		return
	var side := Vector2(-way.y, way.x)
	var middle := size * 0.5
	var near := 165.0 + farther
	draw_colored_polygon(PackedVector2Array([
		middle + way * (near + 34.0), middle + way * near + side * 46.0, middle + way * (near + 10.0), middle + way * near - side * 46.0
	]), tone)
