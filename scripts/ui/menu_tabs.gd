class_name MenuTabs
extends Control
## The parts of a long page side by side. The shoulder buttons, or Q and E, step through
## them from anywhere on the page.

signal picked(index: int)

const LETTERS := 24
const HIGH := 44.0
const GAP := 34.0

var titles: PackedStringArray
var index: int = 0

var _spot: float = 0.0


func _init(names: PackedStringArray, takes_focus: bool = false) -> void:
	titles = names
	name = "Tabs"
	custom_minimum_size = Vector2(_place_of(titles.size()) + 40.0, HIGH)
	size = custom_minimum_size
	if takes_focus:
		focus_mode = Control.FOCUS_ALL


## Where a title starts; the hints of the two buttons stand at the ends.
func _place_of(tab: int) -> float:
	var x := 54.0
	for before in range(tab):
		x += UiStyle.text_width(titles[before], LETTERS) + GAP
	return x


func pick(wanted: int, is_silent: bool = false) -> void:
	index = posmod(wanted, titles.size())
	if is_silent:
		_spot = index
	else:
		picked.emit(index)
	queue_redraw()


func _process(delta: float) -> void:
	if _spot != index:
		_spot = move_toward(_spot, index, delta * 9.0 * maxf(absf(index - _spot), 0.4))
		queue_redraw()


func _unhandled_input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	for way: int in [-1, 1]:
		if event.is_action_pressed(&"menu_previous" if way < 0 else &"menu_next"):
			pick(index + way)
			get_viewport().set_input_as_handled()


func _gui_input(event: InputEvent) -> void:
	for way: int in [-1, 1]:
		if event.is_action_pressed(&"ui_left" if way < 0 else &"ui_right"):
			pick(index + way)
			accept_event()
	if event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
		for tab in range(titles.size()):
			var start := _place_of(tab) - GAP * 0.5
			var end := _place_of(tab + 1) - GAP * 0.5
			var x := (event as InputEventMouseButton).position.x
			if x >= start and x < end:
				pick(tab)


func _draw() -> void:
	InputGlyph.draw(self, Vector2(0.0, 8.0), &"menu_previous", 26.0)
	InputGlyph.draw(self, Vector2(_place_of(titles.size()) - 8.0, 8.0), &"menu_next", 26.0)
	for tab in range(titles.size()):
		var is_open := tab == index
		UiStyle.write(self, Vector2(_place_of(tab), 30.0), titles[tab], LETTERS, UiStyle.PAPER if is_open else UiStyle.GRAY)
	var low := floori(_spot)
	var next := mini(low + 1, titles.size() - 1)
	var start := lerpf(_place_of(low), _place_of(next), _spot - low)
	var wide := lerpf(UiStyle.text_width(titles[low], LETTERS), UiStyle.text_width(titles[next], LETTERS), _spot - low)
	UiStyle.fill(self, Rect2(start - 2.0, 38.0, wide + 4.0, 5.0), 1.0, UiStyle.LIME)
