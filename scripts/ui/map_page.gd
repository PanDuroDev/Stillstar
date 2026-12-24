class_name MapPage
extends MenuPage
## The map of the world: the land over the whole screen, the legend on the ink at the left,
## and a card at the right for whatever was touched. See docs/world_map.md.

## The player wants to go to a found place.
signal travel_wanted(mark: MapMark)

const LEFT := 64.0
const CARD := 372.0
const CARD_PITCH := 54.0
const CARD_HEAD := 100.0
const NOTE_TIME := 2.6
const LEGEND: Array[Array] = [
	[&"cities", "CITIES", &"city"], [&"summits", "SUMMITS", &"summit"], [&"water", "WATERS", &"lake"],
	[&"ways", "WAYS", &"bridge"], [&"enemies", "CAMPS", &"camp"], [&"pins", "PINS", &"start"],
]
const SHAPE_NAMES: PackedStringArray = ["FLAG", "STAR", "CROSS", "RING", "DROP"]
const COLOR_NAMES: PackedStringArray = ["WHITE", "BLUE", "ORANGE", "PINK", "VIOLET"]

var atlas: WorldAtlas
var board := MapBoard.new()

var _word := CutWord.new(["MAP"], 92)
var _filters: Array[MapFilter] = []
var _card: Array[Control] = []
var _card_mark: MapMark
var _card_place := Vector2.INF
var _card_area: String = ""
var _paint := Control.new()
var _note: String = ""
var _note_left: float = 0.0
var _shown_scale: float = 0.0


func _init() -> void:
	super()
	board.touched.connect(_on_touched)
	board.pin_wanted.connect(_on_pin_wanted)
	add_child(board)
	# What is written on the ink lies over the land.
	_paint.set_anchors_preset(Control.PRESET_FULL_RECT)
	_paint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_paint.draw.connect(_draw_paint)
	add_child(_paint)
	add_child(_word)
	for row in LEGEND:
		var filter := MapFilter.new(row[0], row[1], row[2])
		filter.switched.connect(_on_filter)
		_filters.append(filter)
		add_child(filter)


func _ready() -> void:
	for index in range(_filters.size()):
		var above := _filters[index].get_path_to(_filters[index - 1])
		var below := _filters[index].get_path_to(_filters[(index + 1) % _filters.size()])
		_filters[index].focus_neighbor_top = above
		_filters[index].focus_neighbor_bottom = below
		_filters[index].focus_neighbor_left = ^"."
		_filters[index].focus_neighbor_right = ^"."
		_filters[index].focus_previous = above
		_filters[index].focus_next = below


func set_atlas(source: WorldAtlas, party: Party) -> void:
	atlas = source
	board.party = party
	board.set_atlas(source)
	atlas.changed.connect(_on_changed)


# --- The page -----------------------------------------------------------------------


func edge() -> float:
	return clampf(size.x * 0.24, 350.0, 420.0)


func _room() -> Rect2:
	return Rect2(edge(), 0.0, size.x - edge(), size.y - FOOT)


func _layout() -> void:
	board.view.frame = _room()
	_word.position = Vector2(LEFT, 34.0)
	for index in range(_filters.size()):
		# The lines follow the lean of the cut.
		_filters[index].position = Vector2(LEFT - 26.0, 218.0 + index * 44.0)
		_filters[index].size = Vector2(minf(edge() - 80.0, 270.0), MapFilter.HIGH)
	_place_card()


func _on_arrival() -> void:
	_word.open = arrival
	board.modulate.a = arrival
	_paint.queue_redraw()


func open() -> void:
	atlas.look_around()
	_close_card()
	_note_left = 0.0
	for filter in _filters:
		filter.is_shown = not filter.group in atlas.journal.hidden
	super()
	board.open(_room())
	_on_changed()


func close(does_remember: bool) -> void:
	_close_card()
	super(does_remember)
	atlas.save()


func take_focus() -> void:
	if is_card_open():
		_card[0].grab_focus()
	else:
		board.grab_focus()


## One step back inside the page. False when the page itself should close.
func step_back() -> bool:
	if is_card_open():
		_close_card()
		return true
	if not board.has_focus():
		board.grab_focus()
		return true
	return false


func is_typing() -> bool:
	return get_viewport().gui_get_focus_owner() is LineEdit


func say(text: String) -> void:
	_play(&"ui_deny")
	_note = text
	_note_left = NOTE_TIME
	_paint.queue_redraw()


func _on_changed() -> void:
	if not visible:
		return
	board.refresh()
	for filter in _filters:
		var known := 0
		var all := 0
		for mark in atlas.marks():
			if mark.group() == filter.group:
				all += 1
				known += 1 if atlas.is_found(mark) else 0
		filter.count = "%d / %d" % [known, all] if filter.group in [&"cities", &"summits", &"water", &"ways"] else str(all)
		filter.queue_redraw()
	_paint.queue_redraw()


func _on_filter(group: StringName, is_shown: bool) -> void:
	_play(&"ui_change")
	atlas.journal.hide_group(group, not is_shown)
	atlas.touch()


func _process(delta: float) -> void:
	if not visible:
		return
	if _note_left > 0.0 or board.view.scale != _shown_scale:
		_note_left -= delta
		_shown_scale = board.view.scale
		_paint.queue_redraw()


func _input(event: InputEvent) -> void:
	if not visible or is_typing():
		return
	if event.is_action_pressed(&"camera_reset"):
		board.centre_on_player()
	elif event.is_action_pressed(&"menu_previous"):
		if board.has_focus():
			_filters[0].grab_focus()
		else:
			_close_card()
			board.grab_focus()
	else:
		return
	get_viewport().set_input_as_handled()


# --- The card -----------------------------------------------------------------------


func is_card_open() -> bool:
	return not _card.is_empty()


func _on_touched(mark: MapMark, place: Vector2) -> void:
	# A touch beside an open card first puts the card away.
	if mark == null and is_card_open():
		_play(&"ui_back")
		_close_card()
		return
	_play(&"ui_accept")
	_open_card(mark, place)


func _on_pin_wanted(place: Vector2) -> void:
	if not atlas.land.limit.has_point(place):
		say("Nobody can go there")
	else:
		_open_card(_new_pin(place), place)


func _new_pin(place: Vector2) -> MapMark:
	var pin := atlas.journal.add_pin(atlas.ground_at(place))
	if pin == null:
		say("There is no room for more pins")
	else:
		_play(&"pin_place")
		atlas.touch()
	return pin


func _open_card(mark: MapMark, place: Vector2) -> void:
	_close_card()
	if mark == null and not place.is_finite():
		return
	_card_mark = mark
	_card_place = place
	_card_area = atlas.area_of(mark.point if mark != null else Vector3(place.x, atlas.player.ground_height_at(Vector3(place.x, 0.0, place.y)), place.y))
	board.chosen = mark
	board.chosen_place = place if mark == null else Vector2.INF
	if mark == null:
		_add_button("PLACE A PIN", func() -> void: _on_pin_wanted(place))
		_add_button("GO THERE", _aim_at_ground.bind(place))
	else:
		if not mark.is_pin() and mark.node == null and atlas.is_found(mark):
			_add_button("TRAVEL", travel_wanted.emit.bind(mark))
		var is_goal := atlas.journal.target == mark.id
		_add_button("CLEAR TARGET" if is_goal else "SET TARGET", _aim.bind(null if is_goal else mark))
		if mark.is_pin():
			_add_pin_rows(mark)
	for index in range(_card.size()):
		var row := _card[index]
		var above := row.get_path_to(_card[index - 1])
		var below := row.get_path_to(_card[(index + 1) % _card.size()])
		row.focus_neighbor_top = above
		row.focus_previous = above
		row.focus_neighbor_bottom = below
		row.focus_next = below
		row.focus_neighbor_left = ^"."
		row.focus_neighbor_right = ^"."
	_place_card()
	_card[0].grab_focus()
	_paint.queue_redraw()


func _add_button(label: String, action: Callable) -> void:
	var button := SlantButton.new(label)
	button.pressed.connect(action)
	_add_row(button)


func _add_pin_rows(pin: MapMark) -> void:
	var title := MapName.new()
	title.text = pin.title
	title.text_changed.connect(func(text: String) -> void:
		atlas.journal.rename(pin, text)
		atlas.touch()
	)
	title.text_submitted.connect(func(_text: String) -> void: _card[0].grab_focus())
	_add_row(title)
	var shape := SlantChoice.new("SHAPE", "", SHAPE_NAMES)
	shape.value = pin.shape
	var tint := SlantChoice.new("COLOR", "", COLOR_NAMES)
	tint.value = pin.tint
	for row: SlantChoice in [shape, tint]:
		row.changed.connect(func() -> void:
			_play(&"ui_change")
			atlas.journal.change_pin(pin, shape.value, tint.value)
			atlas.touch()
		)
		_add_row(row)
	_add_button("DELETE", func() -> void:
		_play(&"pin_remove")
		atlas.journal.remove_pin(pin)
		_close_card()
		atlas.touch()
	)


func _play(sound: StringName) -> void:
	InterfaceSound.of(self).play(sound)


func _add_row(row: Control) -> void:
	row.custom_minimum_size = Vector2(CARD - 40.0, minf(row.custom_minimum_size.y, 50.0))
	add_child(row)
	_card.append(row)


func _aim(mark: MapMark) -> void:
	_play(&"target_set" if mark != null else &"target_clear")
	atlas.aim_for(mark)
	_close_card()


func _aim_at_ground(place: Vector2) -> void:
	var pin := _new_pin(place)
	if pin != null:
		_aim(pin)


func _close_card() -> void:
	var had_focus := is_card_open()
	for row in _card:
		row.queue_free()
		remove_child(row)
	_card.clear()
	_card_mark = null
	board.chosen = null
	board.chosen_place = Vector2.INF
	if had_focus and visible:
		board.grab_focus()
	_paint.queue_redraw()


func card_box() -> Rect2:
	var high := CARD_HEAD + _card.size() * CARD_PITCH + 26.0
	return Rect2(size.x - CARD - 36.0, maxf((size.y - FOOT - high) * 0.5, 16.0), CARD, high)


func _place_card() -> void:
	var box := card_box()
	for index in range(_card.size()):
		_card[index].position = box.position + Vector2(20.0, CARD_HEAD + index * CARD_PITCH)
		_card[index].size = _card[index].custom_minimum_size


# --- Drawing ------------------------------------------------------------------------


func hints() -> Array[Array]:
	if is_card_open() or not board.has_focus():
		return [[[&"ui_accept"], "Select"], [[&"ui_cancel"], "Back"]]
	var select: StringName = &"ui_accept" if InputGlyph.is_gamepad else &"primary_action"
	var closer: Array = [&"map_zoom_out", &"map_zoom_in"] if InputGlyph.is_gamepad else [&"camera_zoom_in"]
	var pin: StringName = &"interact" if InputGlyph.is_gamepad else &"secondary_action"
	return [
		[[select], "Select"], [closer, "Zoom"], [[pin], "Pin"], [[&"camera_reset"], "My place"],
		[[&"menu_previous"], "Legend"], [[&"ui_cancel"], "Back"],
	]


## The land needs no ink behind it; everything is written on the layer above it.
func _draw() -> void:
	_paint.queue_redraw()


func _draw_paint() -> void:
	UiStyle.great_cut(_paint, size, cut())
	_paint.draw_rect(Rect2(0.0, size.y - FOOT - 12.0, size.x, FOOT + 12.0), Color(UiStyle.INK, 0.88 * arrival))
	_write_hints()
	if atlas == null:
		return
	var tone := Color(UiStyle.PAPER, arrival)
	UiStyle.write(_paint, Vector2(LEFT + 4.0, 156.0), atlas.area_of(atlas.player.global_position).to_upper(), 24, tone)
	UiStyle.write(_paint, Vector2(LEFT + 4.0, 184.0), "%d%% of the land seen" % floori(atlas.journal.open_share() * 100.0), 18, Color(UiStyle.PAPER, 0.75 * arrival), 0, UiStyle.plain())
	_draw_scale()
	if is_card_open():
		_draw_card()
	if _note_left > 0.0:
		var wide := UiStyle.text_width(_note, 24) + 60.0
		var middle := _room().get_center().x
		UiStyle.slab(_paint, Rect2(middle - wide * 0.5, 40.0, wide, 44.0), UiStyle.INK)
		UiStyle.write(_paint, Vector2(middle - wide * 0.5 + 32.0, 70.0), _note, 24, UiStyle.PAPER)


func _write_hints() -> void:
	var at := Vector2(LEFT, size.y - FOOT + 4.0)
	for hint in hints():
		at.x += InputGlyph.draw_row(_paint, at, hint[0], 26.0) + 10.0
		UiStyle.write(_paint, at + Vector2(0.0, 20.0), hint[1], 20, UiStyle.PAPER, 0, UiStyle.plain())
		at.x += UiStyle.text_width(hint[1], 20, UiStyle.plain()) + 30.0


## North and a measure of distance, at the lower right.
func _draw_scale() -> void:
	var metres := 1000.0
	while metres * board.view.scale > 170.0:
		metres = {1000.0: 500.0, 500.0: 200.0, 200.0: 100.0, 100.0: 50.0}.get(metres, metres * 0.5)
	var wide := metres * board.view.scale
	var right := Vector2(size.x - 40.0, size.y - FOOT * 0.5 - 2.0)
	var points := PackedVector2Array([right + Vector2(-wide, -7.0), right + Vector2(-wide, 3.0), right + Vector2(0.0, 3.0), right + Vector2(0.0, -7.0)])
	_paint.draw_polyline(points, UiStyle.PAPER, 2.5, true)
	var text := "%d M" % int(metres)
	UiStyle.write(_paint, right + Vector2(-wide - 14.0 - UiStyle.text_width(text, 17, UiStyle.plain()), 5.0), text, 17, UiStyle.PAPER, 0, UiStyle.plain())
	var north := Vector2(size.x - 52.0, 50.0)
	UiStyle.rimmed(_paint, PackedVector2Array([north + Vector2(0.0, -22.0), north + Vector2(9.0, 2.0), north + Vector2(0.0, -4.0), north + Vector2(-9.0, 2.0)]), UiStyle.LIME)
	UiStyle.write(_paint, north + Vector2(-UiStyle.text_width("N", 24) * 0.5, 24.0), "N", 24, UiStyle.PAPER, 7)


func _draw_card() -> void:
	var box := card_box()
	_paint.draw_rect(box, Color(UiStyle.INK, 0.93))
	UiStyle.stroke(_paint, box.position + Vector2(0.0, 2.0), box.position + Vector2(CARD, 2.0), 4.0, UiStyle.LIME)
	var place := _card_mark.place() if _card_mark != null else _card_place
	var is_known := _card_mark == null or atlas.is_found(_card_mark)
	var title := "OPEN GROUND" if _card_mark == null else _card_mark.title.to_upper() if is_known else "NOT VISITED"
	var letters := 32
	while UiStyle.text_width(title, letters) > CARD - 60.0 and letters > 16:
		letters -= 1
	UiStyle.write(_paint, box.position + Vector2(28.0, 50.0), title, letters, UiStyle.PAPER)
	var gap := MapLand.place_of(atlas.player.global_position).distance_to(place)
	var below := MapIcon.distance_text(gap) + " away"
	if not _card_area.is_empty() and not _card_area.to_upper() == title:
		below = _card_area + ", " + below
	UiStyle.write(_paint, box.position + Vector2(28.0, 78.0), below, 18, Color(UiStyle.PAPER, 0.75), 0, UiStyle.plain())
