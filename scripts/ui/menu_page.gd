class_name MenuPage
extends Control
## One screen of the menu. Its entries snap in one after another, and the first takes focus.

const STAGGER := 0.045
const SLIDE_TIME := 0.24
const SLIDE_FROM := -140.0

## The running words of the tapes.
var clock: float = 0.0
## 0 to 1 while the page opens; drawings may move with it.
var arrival: float = 1.0

var _entries: Array[Control] = []
var _last_focus: Control


func _init() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED
	visible = false


## Adds an entry at a fixed offset from a point of the screen given in shares of its size.
func add_entry(entry: Control, anchor: Vector2, offset: Vector2) -> void:
	add_child(entry)
	entry.anchor_left = anchor.x
	entry.anchor_right = anchor.x
	entry.anchor_top = anchor.y
	entry.anchor_bottom = anchor.y
	entry.offset_left = offset.x
	entry.offset_top = offset.y
	entry.offset_right = offset.x + entry.custom_minimum_size.x
	entry.offset_bottom = offset.y + entry.custom_minimum_size.y
	_entries.append(entry)


## Up and down go round the list; left and right stay with sliders.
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
	arrival = 0.0
	var tween := create_tween().set_parallel()
	tween.tween_property(self, ^"arrival", 1.0, SLIDE_TIME * 1.4).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	for index in range(_entries.size()):
		var entry := _entries[index]
		entry.set(&"slide", SLIDE_FROM)
		entry.modulate.a = 0.0
		var delay := 0.05 + index * STAGGER
		tween.tween_property(entry, ^"slide", 0.0, SLIDE_TIME).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_BACK).set_delay(delay)
		tween.tween_property(entry, ^"modulate:a", 1.0, SLIDE_TIME * 0.5).set_delay(delay)
	var first := _last_focus if _last_focus != null else (_entries[0] if not _entries.is_empty() else null)
	if first != null:
		first.grab_focus()


## Coming back to the page returns to the entry it was left from.
func close(does_remember: bool) -> void:
	var focused := get_viewport().gui_get_focus_owner()
	_last_focus = focused if does_remember and focused in _entries else null
	visible = false


func _process(delta: float) -> void:
	if visible:
		clock += delta
		queue_redraw()


## Key hints along the bottom edge.
func draw_hints(place: Vector2, can_go_back: bool) -> void:
	var is_gamepad := GameMenu.is_gamepad_in_use
	var hints := [["D-PAD" if is_gamepad else "UP / DOWN", "CHOOSE"], ["A" if is_gamepad else "ENTER", "SELECT"]]
	if can_go_back:
		hints[0] = ["B" if is_gamepad else "ESC", "BACK"]
	var at := place
	for hint: Array in hints:
		at.x += UiStyle.key(self, at, hint[0]) + 10.0
		UiStyle.write(self, at + Vector2(0.0, 20.0), hint[1], 18, UiStyle.PAPER, 6)
		at.x += UiStyle.text_width(hint[1], 18) + 30.0
