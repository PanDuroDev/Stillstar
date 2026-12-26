class_name HudTargets
extends HudPart
## Everything that belongs to a place in the world: bars over the machines, the mark on the
## chosen one, the crosshair, and the way a blow came from.

signal enemy_struck(amount: float, was_open: bool)

const RANGE := 28.0
const NEAR := 14.0
const PLATE := 160.0
const SMALL_PLATE := 88.0
const HIT_TIME := 0.16
const HURT_TIME := 1.0
## A leader's life stands at the top of the screen instead, and does not move.
const LEADER := Vector2(560.0, 12.0)
## An enemy who has noticed something, or looks for the player, shows it this far.
const SIGN_RANGE := 60.0
## By name, so that a state which does not exist yet is only never met.
const SIGNS: Dictionary[StringName, String] = {&"NOTICING": "?", &"SEARCHING": "?", &"ALARMED": "!"}
## The chosen target's bar stays this far inside the screen.
const MARGIN := Vector2(120.0, 96.0)

## A scope draws its own mark in place of the crosshair.
var is_scoped: bool = false
var _late: Dictionary[int, float] = {}
## The letter for each state that has one.
var _signs: Dictionary[int, String] = {}
## Where bars already stand in this picture.
var _taken: Array[Rect2] = []
var _hit_left: float = 0.0
var _is_strong_hit: bool = false
var _hurt_left: float = 0.0
var _hurt_from := Vector3.ZERO
var _was_drawn: bool = false


func _init() -> void:
	super()
	set_anchors_preset(Control.PRESET_FULL_RECT)
	for state in SIGNS:
		if Enemy.State.has(state):
			_signs[Enemy.State[state]] = SIGNS[state]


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
		var id := node.get_instance_id()
		if not id in _late:
			life.damaged.connect(_on_enemy_damaged.bind(life))
		var share := life.health / life.maximum_health
		_late[id] = maxf(move_toward(_late.get(id, share), share, delta * 0.45), share)
		is_needed = is_needed or _is_shown(node, life) or not _sign_of(node).is_empty()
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


## What an enemy who does not fight yet makes of the player, or nothing.
func _sign_of(node: Node3D) -> String:
	if not node is Enemy or node.global_position.distance_to(combat.body.global_position) > SIGN_RANGE:
		return ""
	return _signs.get((node as Enemy).state, "")


static func _is_leader(node: Node3D) -> bool:
	return node is Enemy and (node as Enemy).data.rank.has_boss_bar


## An enemy that is about to strike.
func _is_warning(node: Node3D) -> bool:
	return node is Enemy and (node as Enemy).state == Enemy.State.WARNING and not (node as Enemy).attack.is_help()


func _draw() -> void:
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return
	# Under the bars, so that it never hides a name.
	if _hurt_left > 0.0:
		_draw_hurt(camera)
	var chosen: Node3D = null
	var leader: Node3D = null
	var others: Array[Node3D] = []
	for node: Node3D in get_tree().get_nodes_in_group(PlayerCombat.TARGET_GROUP):
		var life := Damageable.of(node)
		if life == null or not _is_shown(node, life):
			if life != null and life.is_alive():
				_draw_sign(camera, node, life)
			continue
		if _is_leader(node) and (leader == null or _is_chosen(node)):
			leader = node
		if _is_chosen(node) and (chosen == null or node == combat.lock_target):
			if chosen != null:
				others.append(chosen)
			chosen = node
		else:
			others.append(node)
	_taken.clear()
	if leader != null:
		_draw_leader(leader as Enemy)
	# The chosen one takes its place first; the others make room.
	if chosen != null:
		_draw_enemy(camera, chosen, true, chosen == leader)
	for node in others:
		_draw_enemy(camera, node, false, node == leader)
	if combat.weapon != null and combat.weapon.is_gun() and not is_scoped:
		_draw_crosshair(camera)
	for enemy: Node3D in get_tree().get_nodes_in_group(PlayerCombat.TARGET_GROUP):
		if _is_warning(enemy) and not camera.is_position_in_frustum(enemy.global_position + Vector3.UP):
			_draw_way(camera, enemy.global_position, 0.0, _warning_tone(enemy))


## The life of a leader, wide and still at the top, with the name above it.
func _draw_leader(enemy: Enemy) -> void:
	var bar := Rect2((size.x - LEADER.x) * 0.5, UiStyle.MARGIN + 32.0, LEADER.x, LEADER.y)
	var title := enemy.data.display_name.to_upper()
	var tone := UiStyle.PAPER
	if enemy.damageable.is_dazed():
		title += "   DAZED"
		tone = UiStyle.GOLD
	UiStyle.write(self, Vector2((size.x - UiStyle.text_width(title, UiStyle.LEAD, UiStyle.heavy())) * 0.5, bar.position.y - 12.0), title, UiStyle.LEAD, tone, UiStyle.RIM, UiStyle.heavy())
	_draw_life(enemy, enemy.damageable, bar)
	_taken.append(Rect2(bar.position - Vector2(0.0, 40.0), bar.size + Vector2(0.0, 64.0)))


## Health, what the last blow took, and the daze below it.
func _draw_life(node: Node3D, life: Damageable, bar: Rect2) -> void:
	var share := life.health / life.maximum_health
	UiStyle.meter(self, bar, 1.0, UiStyle.SHADE)
	UiStyle.fill(self, bar, _late.get(node.get_instance_id(), share), UiStyle.PAPER)
	UiStyle.fill(self, bar, share, UiStyle.RED)
	if life.daze_limit > 0.0:
		var low := Rect2(bar.position + Vector2(-bar.size.y * UiStyle.SLANT - 1.0, bar.size.y + 5.0), Vector2(bar.size.x, roundf(bar.size.y * 0.6)))
		UiStyle.meter(self, low, 1.0, UiStyle.SHADE)
		UiStyle.fill(self, low, life.daze / life.daze_limit, UiStyle.GOLD)


func _draw_enemy(camera: Camera3D, node: Node3D, is_chosen: bool, is_on_top: bool) -> void:
	var life := Damageable.of(node)
	var above := node.global_position + Vector3.UP * (life.body_height + 0.7)
	if camera.is_position_behind(above):
		return
	if is_chosen:
		var chest := node.global_position + Vector3.UP * life.body_height * 0.55
		_draw_mark(camera.unproject_position(chest), node == combat.lock_target)
	var place := camera.unproject_position(above)
	if is_chosen:
		place = place.clamp(MARGIN, size - MARGIN)
	var enemy := node as Enemy
	var wide := PLATE if is_chosen else SMALL_PLATE
	var high := 8.0 if is_chosen else 6.0
	var bar := _find_room(Rect2(place.x - wide * 0.5, place.y - 16.0, wide, high), is_chosen and not is_on_top)
	if not is_on_top:
		_draw_life(node, life, bar)
		var text := "DAZED" if life.is_dazed() else enemy.data.display_name if is_chosen and enemy != null else ""
		var letters := UiStyle.TEXT if is_chosen else UiStyle.SMALL
		UiStyle.write(self, Vector2(place.x - UiStyle.text_width(text, letters) * 0.5, bar.position.y - 10.0), text, letters, UiStyle.GOLD if life.is_dazed() else UiStyle.PAPER, UiStyle.RIM)
	if enemy != null:
		_draw_rank(enemy, bar, is_on_top)


## Moves a bar up until it covers no other; a name needs room above it.
func _find_room(bar: Rect2, has_name: bool) -> Rect2:
	var over := 32.0 if has_name else 4.0
	for _step in range(6):
		var room := Rect2(bar.position - Vector2(20.0, over), bar.size + Vector2(40.0, over + 14.0))
		var other := _taken.filter(room.intersects)
		if other.is_empty():
			_taken.append(room)
			break
		bar.position.y = (other[0] as Rect2).position.y - bar.size.y - 14.0
	return bar


## One letter over the head of somebody who has not begun to fight.
func _draw_sign(camera: Camera3D, node: Node3D, life: Damageable) -> void:
	var letter := _sign_of(node)
	var above := node.global_position + Vector3.UP * (life.body_height + 0.5)
	if letter.is_empty() or camera.is_position_behind(above):
		return
	var plate := Rect2(camera.unproject_position(above) - Vector2(16.0, 32.0), Vector2(32.0, 28.0))
	UiStyle.slab(self, plate, UiStyle.INK)
	UiStyle.write(self, Vector2(plate.get_center().x - UiStyle.text_width(letter, UiStyle.TEXT) * 0.5, UiStyle.baseline(plate.position.y, plate.size.y, UiStyle.TEXT)), letter, UiStyle.TEXT, UiStyle.PAPER)


## Gold can be parried, red can only be dodged; the same colours as the ring on the enemy.
func _warning_tone(enemy: Enemy) -> Color:
	return UiStyle.GOLD if enemy.attack.parry_time > 0.0 else UiStyle.RED


## A stone for an elite, and a spike that fills until the blow falls.
func _draw_rank(enemy: Enemy, bar: Rect2, is_on_top: bool) -> void:
	if enemy.data.rank.budget_cost > 1 and not is_on_top:
		UiStyle.rimmed(self, HudMinimap.diamond(Vector2(bar.position.x - 14.0, bar.get_center().y), 6.0), UiStyle.VIOLET_LIGHT)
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
	# Outside the room where the enemy in front stands with its name.
	var near := size.y * 0.3 + farther
	draw_colored_polygon(PackedVector2Array([
		middle + way * (near + 28.0), middle + way * near + side * 32.0, middle + way * (near + 8.0), middle + way * near - side * 32.0
	]), tone)
