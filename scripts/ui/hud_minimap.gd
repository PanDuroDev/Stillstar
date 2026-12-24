class_name HudMinimap
extends HudPart
## The land around the player on a small leaning plate in the upper right corner. It does the
## work of the compass strip too: north, the target, and its distance stand on its rim.
##
## The land is a finished picture that a shader moves; nothing of the world is drawn again.
## The signs above it are drawn again only when one of them has moved by a pixel.

const EXTENT := Vector2(176.0, 158.0)
const PLATE := Rect2(0.0, 0.0, 176.0, 128.0)
## Pixels for each metre.
const SCALE := 0.8
const LEAN := PLATE.size.y * UiStyle.SLANT
const RIM := 11.0

enum Mode { OFF, NORTH_UP, TURNING }

var mode: Mode = Mode.TURNING
var area: String = ""
var atlas: WorldAtlas

var _land := ColorRect.new()
var _heading: float = 0.0
var _here := Vector2.ZERO
var _signs: Array[Array] = []
var _goal: MapMark
## Where the followed task goes on, or INF.
var _quest_at := Vector2.INF
var _talks: Array[Vector2] = []


func _init() -> void:
	super()
	pin(Vector2(1.0, 0.0), Vector2(-EXTENT.x - 34.0, 22.0), EXTENT)
	_land.position = PLATE.position
	_land.size = PLATE.size
	_land.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_land.show_behind_parent = true
	add_child(_land)


func _find_atlas() -> void:
	atlas = WorldAtlas.of(self)
	if atlas == null:
		return
	var paint := atlas.land.new_material()
	paint.set_shader_parameter(&"veil", atlas.veil)
	paint.set_shader_parameter(&"heart", PLATE.size * 0.5)
	paint.set_shader_parameter(&"extent", PLATE.size)
	paint.set_shader_parameter(&"scale", SCALE)
	paint.set_shader_parameter(&"lean", LEAN)
	_land.material = paint


func is_off() -> bool:
	return mode == Mode.OFF


## `heading` is where the view looks, in degrees from north.
func update(delta: float, wanted: float, heading: float) -> void:
	if atlas == null:
		_find_atlas()
	if atlas == null or is_off():
		hide_now()
		return
	_heading = deg_to_rad(heading)
	_here = MapLand.place_of(atlas.player.global_position)
	if wanted > 0.0 or presence > 0.0:
		var paint := _land.material as ShaderMaterial
		paint.set_shader_parameter(&"middle", _here)
		paint.set_shader_parameter(&"turn", _turn())
		_gather()
	var facts: Array = [area, roundi(heading), InputGlyph.is_gamepad]
	for found in _signs:
		facts.append_array([found[0], Vector2i((found[1] as Vector2).round()), found[3]])
	if _goal != null:
		facts.append(roundi(_here.distance_to(_goal.place())))
	facts.append_array([Vector2i(_quest_at.round()) if _quest_at.is_finite() else Vector2i.ZERO, _talks.map(func(at: Vector2) -> Vector2i: return Vector2i(at.round()))])
	refresh(delta, wanted, facts)


func _turn() -> float:
	return _heading if mode == Mode.TURNING else 0.0


func _on_plate(place: Vector2) -> Vector2:
	return PLATE.size * 0.5 + (place - _here).rotated(-_turn()) * SCALE


## Everything in reach, as pairs of a mark or an enemy's life and its place on the plate.
func _gather() -> void:
	_signs.clear()
	_goal = atlas.target()
	var story := StoryDirector.of(self)
	_quest_at = Vector2.INF
	_talks.clear()
	if story != null:
		var next := story.goal_of(story.record.followed)
		if next.is_finite():
			_quest_at = to_rim(_on_plate(MapLand.place_of(next)), RIM)
		for point: Vector3 in story.signs():
			var at := _on_plate(MapLand.place_of(point))
			if holds(at, RIM):
				_talks.append(at)
	for mark in atlas.marks():
		if mark != _goal and atlas.is_shown(mark) and SCALE >= MapMark.NEEDS_SCALE.get(mark.kind, 0.0) * 0.8:
			var at := _on_plate(mark.place())
			# The arrow in the middle stays free.
			if holds(at, RIM) and at.distance_to(PLATE.size * 0.5) > 14.0:
				_signs.append([mark, at, false, atlas.is_found(mark)])
	for enemy in atlas.enemies_near():
		var at := _on_plate(MapLand.place_of(enemy.global_position))
		if holds(at, 5.0):
			_signs.append([enemy.get_instance_id(), at, true, true])


## True where the leaning plate has room for a sign.
static func holds(at: Vector2, room: float) -> bool:
	return at.is_equal_approx(to_rim(at, room))


## The nearest point to `at` on the line from the middle that is still on the plate.
static func to_rim(at: Vector2, room: float) -> Vector2:
	var half := PLATE.size * 0.5
	var way := at - half
	# Seen without the lean, the plate is a plain rectangle.
	var straight := Vector2(way.x + way.y * UiStyle.SLANT, way.y)
	var limit := Vector2(half.x - LEAN * 0.5 - room, half.y - room)
	var share := minf(limit.x / maxf(absf(straight.x), 0.001), limit.y / maxf(absf(straight.y), 0.001))
	return half + way * minf(share, 1.0)


func _draw() -> void:
	if atlas == null:
		return
	UiStyle.outline(self, PLATE, UiStyle.INK, 5.0)
	UiStyle.blade(self, PLATE.grow(1.0), true, UiStyle.LIME)
	for found in _signs:
		if found[2]:
			draw_circle(found[1], 5.5, UiStyle.INK)
			draw_circle(found[1], 3.8, UiStyle.RED)
		else:
			MapIcon.draw(self, found[0], found[1], found[3], 0.0, 9.0)
	var half := PLATE.size * 0.5
	var north := to_rim(half + Vector2.UP.rotated(-_turn()) * 400.0, 9.0)
	UiStyle.write(self, north + Vector2(-UiStyle.text_width("N", 18) * 0.5, 6.0), "N", 18, UiStyle.PAPER, 7)
	for at in _talks:
		MapIcon.quest(self, at, 7.0)
	if _quest_at.is_finite():
		UiStyle.rimmed(self, diamond(_quest_at, 6.0), UiStyle.GOLD)
	if _goal != null:
		var at := to_rim(_on_plate(_goal.place()), RIM)
		if _goal.is_pin():
			MapIcon.draw(self, _goal, at, true, 0.0, 8.0)
		else:
			UiStyle.rimmed(self, diamond(at, 6.0), UiStyle.LIME)
	MapIcon.arrow(self, half, _heading - _turn(), 7.5)
	var below := area.to_upper()
	var tone := UiStyle.PAPER
	if _goal != null:
		below = MapIcon.distance_text(_here.distance_to(_goal.place()))
		tone = UiStyle.LIME
	var letters := letters_for(below)
	UiStyle.write(self, Vector2((PLATE.size.x - LEAN - UiStyle.text_width(below, letters)) * 0.5, PLATE.end.y + 22.0), below, letters, tone, 7)


## The words under the plate stay as wide as the plate, so they never leave the screen.
static func letters_for(words: String) -> int:
	var letters := 18
	while letters > 9 and UiStyle.text_width(words, letters) > PLATE.size.x - LEAN:
		letters -= 1
	return letters


static func diamond(at: Vector2, reach: float) -> PackedVector2Array:
	return PackedVector2Array([at + Vector2(0.0, -reach * 1.2), at + Vector2(reach, 0.0), at + Vector2(0.0, reach * 1.2), at + Vector2(-reach, 0.0)])
