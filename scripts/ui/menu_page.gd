class_name MenuPage
extends Control
## One screen of the menu. Its entries snap in one after another, and the first takes focus.
## To add a page, extend this or ListPage, give it to GameMenu.add_page() with a name, and
## send that name with `chosen` from wherever it should open.

## The player wants another page, by its name, or &"back", &"resume", &"start", &"leave".
signal chosen(target: StringName)

const STAGGER := 0.03
const SLIDE_TIME := 0.18
const SLIDE_FROM := -60.0
const FOOT := 58.0
const SWEEP := 240.0

## 0 to 1 while the page opens; drawings may move with it.
var arrival: float = 1.0:
	set(value):
		arrival = value
		_on_arrival()
		queue_redraw()

## How soft the land behind the character is, 0 to 1.
var blur: float = 1.0

var _entries: Array[Control] = []
var _last_focus: Control
var _tween: Tween


func _init() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false
	resized.connect(_relayout)


## Puts everything in its place for the size of the screen.
func _layout() -> void:
	pass


func _relayout() -> void:
	_layout()
	queue_redraw()


func _on_arrival() -> void:
	pass


## Where the page's cut comes to rest at the middle of the height.
func edge() -> float:
	return size.x


## Where it is now: the ink sweeps in from the left.
func cut() -> float:
	return edge() - (1.0 - arrival) * SWEEP


## The middle of the free room beside the cut, -1 to 1 across the screen. It leans to the
## right with the cut, which passes her head there and not her feet.
func free_middle() -> float:
	var middle := (edge() + size.x) * 0.5 + size.y * UiStyle.SLANT * 0.12
	return minf(middle / size.x, 0.86) * 2.0 - 1.0


## Entries are chosen with up and down, in the order they are added.
func add_entry(entry: Control) -> void:
	add_child(entry)
	_entries.append(entry)


## Up and down go round the list; left and right stay with the entry.
func link_entries() -> void:
	for index in range(_entries.size()):
		var entry := _entries[index]
		var above := entry.get_path_to(_entries[index - 1])
		var below := entry.get_path_to(_entries[(index + 1) % _entries.size()])
		entry.focus_neighbor_top = above
		entry.focus_previous = above
		entry.focus_neighbor_bottom = below
		entry.focus_next = below
		entry.focus_neighbor_left = ^"."
		entry.focus_neighbor_right = ^"."


func open() -> void:
	visible = true
	_layout()
	arrival = 0.0
	_enter_entries()
	_tween.tween_property(self, ^"arrival", 1.0, SLIDE_TIME * 1.3).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	take_focus()


func _enter_entries() -> void:
	if _tween != null:
		_tween.kill()
	_tween = create_tween().set_parallel()
	for index in range(_entries.size()):
		var entry := _entries[index]
		entry.set(&"slide", SLIDE_FROM)
		entry.modulate.a = 0.0
		var delay := index * STAGGER
		if &"slide" in entry:
			_tween.tween_property(entry, ^"slide", 0.0, SLIDE_TIME).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC).set_delay(delay)
		_tween.tween_property(entry, ^"modulate:a", 1.0, SLIDE_TIME * 0.6).set_delay(delay)


func take_focus() -> void:
	var first := _last_focus if _last_focus in _entries else (_entries[0] if not _entries.is_empty() else null)
	if first != null:
		first.grab_focus()


## Coming back to the page returns to the entry it was left from.
func close(does_remember: bool) -> void:
	var focused := get_viewport().gui_get_focus_owner()
	_last_focus = focused if does_remember and focused in _entries else null
	visible = false


## A page with steps of its own goes back by one and returns true.
func step_back() -> bool:
	return false


## Hints along the lower edge: pairs of actions and a word.
func hints() -> Array[Array]:
	return [[[&"ui_accept"], "Select"], [[&"ui_cancel"], "Back"]]


func draw_hints(left: float) -> void:
	var at := Vector2(left, size.y - FOOT)
	for hint in hints():
		at.x += InputGlyph.draw_row(self, at, hint[0], 26.0) + 10.0
		UiStyle.write(self, at + Vector2(0.0, 20.0), hint[1], 20, UiStyle.PAPER, 0, UiStyle.plain())
		at.x += UiStyle.text_width(hint[1], 20, UiStyle.plain()) + 34.0
