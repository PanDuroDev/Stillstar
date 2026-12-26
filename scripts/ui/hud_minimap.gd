class_name HudMinimap
extends HudPart
## The land around the player on a small leaning plate in the upper left corner. It does the
## work of the compass strip too: north, the target, and its distance stand on its rim.
##
## The land is a finished picture that a shader moves; nothing of the world is drawn again.
## The signs above it are drawn again only when one of them has moved by a pixel.

const EXTENT := Vector2(336.0, 160.0)
const PLATE := Rect2(0.0, 0.0, 176.0, 128.0)
## Pixels for each metre.
const SCALE := 0.8
const LEAN := PLATE.size.y * UiStyle.SLANT
const RIM := 11.0
## Which marks lie near is looked up again after this long; hundreds lie in the world.
const SEARCH_TIME := 0.25
const SEARCH_REACH := PLATE.size.x / SCALE

enum Mode { OFF, NORTH_UP, TURNING }

var mode: Mode = Mode.TURNING
var area: String = ""
var atlas: WorldAtlas

var _land := ColorRect.new()
var _heading: float = 0.0
var _here := Vector2.ZERO
var _signs: Array[Array] = []
var _near: Array[MapMark] = []
var _until_search: float = 0.0
var _goal: MapMark
## Where the followed task goes on, or INF.
var _quest_at := Vector2.INF
var _talks: Array[Vector2] = []


func _init() -> void:
	super()
	pin(Vector2.ZERO, Vector2.ONE * UiStyle.MARGIN, EXTENT)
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
		_until_search -= delta
		if _until_search <= 0.0:
			_until_search = SEARCH_TIME
			_goal = atlas.target()
			_near = atlas.marks().filter(_is_near)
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


func _is_near(mark: MapMark) -> bool:
	return mark != _goal and mark.place().distance_to(_here) < SEARCH_REACH and SCALE >= MapMark.NEEDS_SCALE.get(mark.kind, 0.0) * 0.8 and atlas.is_shown(mark)


## Everything in reach, as pairs of a mark or an enemy's life and its place on the plate.
func _gather() -> void:
	_signs.clear()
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
	for mark in _near:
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
	for found in _signs:
		if found[2]:
			draw_circle(found[1], 5.5, UiStyle.INK)
			draw_circle(found[1], 3.8, UiStyle.RED)
		else:
			MapIcon.draw(self, found[0], found[1], found[3], 0.0, 9.0)
	var half := PLATE.size * 0.5
	var north := to_rim(half + Vector2.UP.rotated(-_turn()) * 400.0, 9.0)
	UiStyle.write(self, north + Vector2(-UiStyle.text_width("N", UiStyle.SMALL) * 0.5, 6.0), "N", UiStyle.SMALL, UiStyle.PAPER, UiStyle.RIM)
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
	var words := area.to_upper()
	var line := PLATE.end.y + 24.0
	UiStyle.write(self, Vector2(0.0, line), words, UiStyle.SMALL, UiStyle.PAPER, UiStyle.RIM)
	if _goal != null:
		var start := UiStyle.text_width(words, UiStyle.SMALL) + UiStyle.UNIT * 2.0
		UiStyle.write(self, Vector2(start, line), MapIcon.distance_text(_here.distance_to(_goal.place())), UiStyle.SMALL, UiStyle.LIME, UiStyle.RIM)


static func diamond(at: Vector2, reach: float) -> PackedVector2Array:
	return PackedVector2Array([at + Vector2(0.0, -reach * 1.2), at + Vector2(reach, 0.0), at + Vector2(0.0, reach * 1.2), at + Vector2(-reach, 0.0)])
