class_name MapBoard
extends Control
## The land with everything on it, for the large map. It moves under the mouse, the keys, and
## the sticks, and says what was touched; MapPage decides what that means.

## The player touched a mark, or bare ground where `mark` is null.
signal touched(mark: MapMark, place: Vector2)
## The player wants a pin at this place at once.
signal pin_wanted(place: Vector2)

const WHEEL := 1.22
const KEY_ZOOM := 3.2
const ZOOM_SPEED := 14.0
const PAN_SPEED := 1000.0
## A press that moves farther than this drags the map.
const DRAG_START := 6.0
const TOUCH_REACH := 24.0
const HOLD_REACH := 30.0
const OPENING_SCALE := 0.95

var atlas: WorldAtlas
var party: Party
var view := MapView.new()
var chosen: MapMark
## Bare ground that was touched, or INF.
var chosen_place := Vector2.INF
var hovered: MapMark
## Which way the player's view looked when the map was opened, in radians from north.
var heading: float = 0.0

var _land := ColorRect.new()
var _marks: Array[MapMark] = []
var _goal: MapMark
var _zoom_left: float = 0.0
var _zoom_at := Vector2.ZERO
var _glide: Tween
var _pressed_at := Vector2.INF
var _is_dragging: bool = false
## The cross in the middle chooses while keys or sticks move the map.
var _uses_cross: bool = false
var _time: float = 0.0
## Where names already stand in this picture; the next one looks for other room.
var _taken: Array[Rect2] = []
## Where plates of the page lie; no name goes under them.
var blocked: Array[Rect2] = []
## Where signs stand; names of wide areas keep off them.
var _icons: Array[Rect2] = []


func _init() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	focus_mode = Control.FOCUS_ALL
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_land.set_anchors_preset(Control.PRESET_FULL_RECT)
	_land.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_land.show_behind_parent = true
	add_child(_land)


func set_atlas(source: WorldAtlas) -> void:
	atlas = source
	view.world = atlas.land.world
	var paint := atlas.land.new_material()
	paint.set_shader_parameter(&"veil", atlas.veil)
	_land.material = paint


func open(room: Rect2) -> void:
	view.frame = room
	var camera := atlas.player.get_node(^"CameraRig/Camera3D") as Camera3D
	heading = deg_to_rad(HudCompass.heading_of(-camera.global_basis.z))
	view.scale = OPENING_SCALE
	view.middle = MapLand.place_of(atlas.player.global_position)
	view.settle()
	_zoom_left = 0.0
	_pressed_at = Vector2.INF
	_is_dragging = false
	_uses_cross = InputGlyph.is_gamepad
	view.is_loose = _uses_cross
	hovered = null
	refresh()


func refresh() -> void:
	_marks = atlas.marks().filter(atlas.is_shown)
	_goal = atlas.target()
	queue_redraw()


# --- Moving -------------------------------------------------------------------------


func zoom(factor: float, at: Vector2) -> void:
	_stop_glide()
	_zoom_left += log(factor)
	_zoom_at = at


## Slides to a place, and closer if the map is far away.
func glide_to(place: Vector2, least_scale: float = 0.0) -> void:
	_stop_glide()
	_zoom_left = 0.0
	_glide = create_tween().set_parallel().set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	_glide.tween_property(view, ^"middle", place, 0.35)
	_glide.tween_property(view, ^"scale", maxf(view.scale, least_scale), 0.35)


func _stop_glide() -> void:
	if _glide != null:
		_glide.kill()
	_glide = null


func centre_on_player() -> void:
	glide_to(MapLand.place_of(atlas.player.global_position), OPENING_SCALE)


## Where a choice would be made.
func cursor() -> Vector2:
	return view.frame.get_center() if _uses_cross else get_local_mouse_position()


func _process(delta: float) -> void:
	if not is_visible_in_tree() or atlas == null:
		return
	_time += delta
	if has_focus():
		_move_by_keys(delta)
	if absf(_zoom_left) > 0.0005:
		var part := _zoom_left * (1.0 - exp(-ZOOM_SPEED * delta))
		_zoom_left -= part
		view.zoom(exp(part), _zoom_at)
	view.settle()
	hovered = null if _is_dragging else mark_at(cursor())
	var paint := _land.material as ShaderMaterial
	paint.set_shader_parameter(&"middle", view.middle)
	paint.set_shader_parameter(&"heart", view.frame.get_center())
	paint.set_shader_parameter(&"extent", size)
	paint.set_shader_parameter(&"scale", view.scale)
	queue_redraw()


func _move_by_keys(delta: float) -> void:
	var push := Input.get_vector(&"move_left", &"move_right", &"move_forward", &"move_backward")
	var closer := Input.get_axis(&"map_zoom_out", &"map_zoom_in")
	if absf(closer) > 0.1:
		_stop_glide()
		view.zoom(exp(closer * KEY_ZOOM * delta), cursor())
	if push.length() > 0.1:
		_uses_cross = true
		view.is_loose = true
		_stop_glide()
		view.pan(-push * PAN_SPEED * delta)
	elif _uses_cross and InputGlyph.is_gamepad and _glide == null and absf(closer) < 0.1:
		# The cross settles on a mark that it stopped beside.
		var near := mark_at(view.frame.get_center(), HOLD_REACH)
		if near != null:
			view.middle = view.middle.lerp(near.place(), 1.0 - exp(-12.0 * delta))


func mark_at(point: Vector2, reach: float = TOUCH_REACH) -> MapMark:
	var best: MapMark = null
	for mark in _marks:
		var gap := view.to_screen(mark.place()).distance_to(point)
		if gap < reach and _is_drawn(mark):
			best = mark
			reach = gap
	return best


func _is_drawn(mark: MapMark) -> bool:
	return view.scale >= MapMark.NEEDS_SCALE.get(mark.kind, 0.0) or mark == chosen or mark == _goal


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		var motion := event as InputEventMouseMotion
		if motion.relative.length() > 1.0:
			_uses_cross = false
		if _pressed_at.is_finite():
			_is_dragging = _is_dragging or motion.position.distance_to(_pressed_at) > DRAG_START
			if _is_dragging:
				_stop_glide()
				_zoom_left = 0.0
				view.pan(motion.relative)
	elif event is InputEventMouseButton:
		_on_mouse(event as InputEventMouseButton)
	elif event.is_action_pressed(&"ui_accept"):
		touch(cursor())
		accept_event()
	elif event.is_action_pressed(&"interact"):
		pin_wanted.emit(view.to_world(cursor()))
		accept_event()
	elif event.is_action_pressed(&"camera_zoom_in") or event.is_action_pressed(&"camera_zoom_out"):
		zoom(WHEEL if event.is_action_pressed(&"camera_zoom_in") else 1.0 / WHEEL, cursor())
		accept_event()
	else:
		# The arrows move the map and not the focus.
		for action: StringName in [&"ui_up", &"ui_down", &"ui_left", &"ui_right", &"ui_focus_next", &"ui_focus_prev"]:
			if event.is_action(action):
				accept_event()


func _on_mouse(event: InputEventMouseButton) -> void:
	_uses_cross = false
	accept_event()
	match event.button_index:
		MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN:
			if event.pressed:
				zoom(WHEEL if event.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0 / WHEEL, event.position)
		MOUSE_BUTTON_LEFT:
			if event.pressed:
				grab_focus()
				_pressed_at = event.position
				_is_dragging = false
			else:
				if _pressed_at.is_finite() and not _is_dragging:
					touch(event.position)
				_pressed_at = Vector2.INF
				_is_dragging = false
		MOUSE_BUTTON_RIGHT:
			if event.pressed:
				pin_wanted.emit(view.to_world(event.position))


func touch(point: Vector2) -> void:
	var mark := mark_at(point)
	var place := mark.place() if mark != null else view.to_world(point)
	if atlas.land.limit.has_point(place):
		touched.emit(mark, place)


# --- Drawing ------------------------------------------------------------------------


func _draw() -> void:
	if atlas == null or atlas.land == null:
		return
	_taken.assign(blocked)
	_taken.append(Rect2(view.to_screen(MapLand.place_of(atlas.player.global_position)) - Vector2(32.0, 76.0), Vector2(64.0, 92.0)))
	_icons.clear()
	for mark in _marks:
		if _is_drawn(mark):
			var sign_box := Rect2(view.to_screen(mark.place()), Vector2.ZERO).grow(MapIcon.REACH + 4.0)
			if mark.kind == &"city":
				# Its name stands below or above it.
				sign_box = sign_box.grow_individual(48.0, 28.0, 48.0, 28.0)
			_icons.append(sign_box)
	_draw_areas()
	var last: MapMark = null
	for mark in _marks:
		if not _is_drawn(mark):
			continue
		if mark == hovered or mark == chosen:
			last = mark if mark == chosen or last == null else last
			if mark == hovered and mark != chosen:
				last = mark
			continue
		_draw_mark(mark, 0.0)
	_draw_player()
	if chosen != null and chosen in _marks and chosen != last:
		_draw_mark(chosen, 1.0)
	if last != null:
		_draw_mark(last, 1.0)
	_draw_story()
	_draw_names(last)
	if chosen_place.is_finite():
		var at := view.to_screen(chosen_place)
		draw_arc(at, 7.0, 0.0, TAU, 20, Color(UiStyle.INK, 0.9), 6.0, true)
		draw_arc(at, 7.0, 0.0, TAU, 20, UiStyle.LIME, 2.5, true)
	if _uses_cross and has_focus():
		_draw_cross(view.frame.get_center())


func _draw_mark(mark: MapMark, lit: float) -> void:
	var at := view.to_screen(mark.place())
	if not Rect2(Vector2.ZERO, size).grow(60.0).has_point(at):
		return
	var is_found := atlas.is_found(mark)
	# Far away the small places step back behind the cities.
	var reach := MapIcon.REACH if mark.kind == &"city" or lit > 0.0 else MapIcon.REACH * clampf(0.6 + view.scale * 0.5, 0.65, 1.0)
	MapIcon.draw(self, mark, at, is_found, lit, reach)
	if mark == _goal:
		MapIcon.aim(self, at, 22.0 + sin(_time * 5.0) * 2.0)


## Talks that wait, and the goal of the followed task, a little above their places.
func _draw_story() -> void:
	var story := StoryDirector.of(self)
	if story == null:
		return
	for point: Vector3 in story.signs():
		MapIcon.quest(self, view.to_screen(MapLand.place_of(point)) + Vector2(0.0, -24.0), 11.0)
	var goal := story.goal_of(story.record.followed)
	if goal.is_finite():
		var at := view.to_screen(MapLand.place_of(goal)) + Vector2(0.0, -24.0)
		if not goal in story.signs():
			UiStyle.rimmed(self, HudMinimap.diamond(at, 10.0), UiStyle.GOLD, 5.0)
		MapIcon.aim(self, at, 22.0 + sin(_time * 5.0) * 2.0, UiStyle.GOLD)


## The most wanted names come first; one that finds no room is left out until the map is
## closer.
func _draw_names(last: MapMark) -> void:
	var first: Array[MapMark] = []
	for mark in [last, chosen, _goal]:
		if mark != null and mark in _marks and not mark in first:
			first.append(mark)
	var lit_count := first.size()
	for mark in _marks:
		if mark.kind == &"city" and atlas.is_found(mark) and not mark in first:
			first.append(mark)
	if view.scale > 1.5:
		for mark in _marks:
			if atlas.is_found(mark) and not mark in first:
				first.append(mark)
	for index in range(first.size()):
		var mark := first[index]
		var letters := UiStyle.TEXT if index < lit_count else UiStyle.SMALL
		var name := mark.title.to_upper() if atlas.is_found(mark) else "NOT VISITED"
		var wide := UiStyle.text_width(name, letters)
		var at := view.to_screen(mark.place())
		if not Rect2(Vector2.ZERO, size).grow(60.0).has_point(at):
			continue
		for down: float in [34.0, -22.0]:
			var box := Rect2(at + Vector2(-wide * 0.5, down - letters), Vector2(wide, letters + 5.0))
			if index == 0 and lit_count > 0 or not _taken.any(box.intersects):
				_taken.append(box)
				var tone := UiStyle.LIME if mark == last or mark == chosen else UiStyle.PAPER
				UiStyle.write(self, at + Vector2(-wide * 0.5, down), name, letters, tone, UiStyle.RIM)
				break


## Names of the wide areas are spaced letters that fade in a close look. One that would run
## into another waits until the map is closer.
func _draw_areas() -> void:
	var clear := 0.85 * (1.0 - smoothstep(1.1, 2.0, view.scale))
	if clear <= 0.0:
		return
	for index in range(atlas.land.area_names.size()):
		var place := atlas.land.area_places[index]
		if not atlas.journal.is_open(place):
			continue
		var name := atlas.land.area_names[index].to_upper()
		var letters := UiStyle.TEXT
		var gap := UiStyle.UNIT
		var wide := UiStyle.text_width(name, letters, UiStyle.heavy()) + gap * (name.length() - 1)
		var box := _find_area_room(view.to_screen(place), Vector2(wide, letters + 5.0))
		if not box.has_area():
			continue
		_taken.append(box)
		var at := box.position + Vector2(0.0, letters)
		for letter in name:
			UiStyle.write(self, at, letter, letters, Color(UiStyle.PAPER, clear), UiStyle.RIM, UiStyle.heavy())
			at.x += UiStyle.text_width(letter, letters, UiStyle.heavy()) + gap


## A free box for a name near its place, whole on the screen, or an empty one.
func _find_area_room(at: Vector2, extent: Vector2) -> Rect2:
	var screen := Rect2(Vector2.ZERO, size).grow(-UiStyle.UNIT)
	for down: float in [0.0, 28.0, -28.0, 56.0, -56.0]:
		var box := Rect2(at + Vector2(-extent.x * 0.5, down - extent.y * 0.5), extent)
		if screen.encloses(box) and not _icons.any(box.intersects) and not _taken.any(box.grow(UiStyle.UNIT * 1.5).intersects):
			return box
	return Rect2()


## Her place, the way the view looks, and her face.
func _draw_player() -> void:
	var at := view.to_screen(MapLand.place_of(atlas.player.global_position))
	var cone := PackedVector2Array([at])
	var tones := PackedColorArray([Color(UiStyle.LIME, 0.42)])
	for index in range(9):
		cone.append(at + Vector2.UP.rotated(heading + deg_to_rad(-34.0 + index * 8.5)) * 74.0)
		tones.append(Color(UiStyle.LIME, 0.0))
	draw_polygon(cone, tones)
	MapIcon.arrow(self, at, heading, 14.0)
	var box := Rect2(at + Vector2(-27.0, -72.0), Vector2(54.0, 44.0))
	UiStyle.shape(self, PackedVector2Array([at + Vector2(-7.0, -27.0), at + Vector2(9.0, -27.0), at + Vector2(0.0, -18.0)]), UiStyle.LIME)
	UiStyle.slab(self, box.grow(2.5), UiStyle.LIME)
	UiStyle.slab(self, box, UiStyle.SHADE.lerp(UiStyle.PAPER, 0.35))
	var portrait := party.portraits[party.active] if party != null and party.active < party.portraits.size() else null
	if portrait != null:
		HudParty.draw_portrait(self, portrait, box, Color.WHITE)


func _draw_cross(at: Vector2) -> void:
	for way: Vector2 in [Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT]:
		draw_line(at + way * 9.0, at + way * 21.0, Color(UiStyle.INK, 0.9), 6.0)
		draw_line(at + way * 10.0, at + way * 20.0, UiStyle.PAPER, 2.5)
