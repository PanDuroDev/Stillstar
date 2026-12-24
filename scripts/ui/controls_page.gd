class_name ControlsPage
extends MenuPage
## Every action with its key and its gamepad button, read from the Input Map.

signal back_chosen

const LEFT: Array[Array] = [
	["Move", [&"move_forward", &"move_left", &"move_backward", &"move_right"]],
	["Jump", [&"jump"]],
	["Dodge, hold to sprint", [&"sprint"]],
	["Crouch, dive", [&"crouch"]],
	["Zoom", [&"camera_zoom_in", &"camera_zoom_out"]],
	["Reset the view", [&"camera_reset"]],
	["Pause", [&"pause_game"]],
]
const RIGHT: Array[Array] = [
	["Draw a weapon", [&"weapon_1", &"weapon_2", &"weapon_3", &"weapon_4"]],
	["Next weapon", [&"next_weapon"]],
	["Light attack, fire", [&"primary_action"]],
	["Heavy attack, aim", [&"secondary_action"]],
	["Ultimate", [&"ultimate"]],
	["Reload", [&"reload"]],
	["Lock on", [&"lock_on"]],
]
const ROW := 68.0


func _init() -> void:
	super()
	var back := SlantButton.new("BACK", 1)
	back.pressed.connect(back_chosen.emit)
	add_entry(back, Vector2(0.5, 0.5), Vector2(-700.0, 306.0))


func _ready() -> void:
	link_entries()


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color(UiStyle.INK, 0.62 * arrival))
	var middle := size * 0.5 + Vector2((1.0 - arrival) * -260.0, 0.0)
	draw_header(self, middle, "CONTROLS")
	for column in range(2):
		var rows := LEFT if column == 0 else RIGHT
		var corner := middle + Vector2(-740.0 + column * 740.0, -232.0)
		for index in range(rows.size()):
			_draw_row(corner + Vector2(-index * ROW * UiStyle.SLANT * 0.3, index * ROW), rows[index], index)
	draw_hints(Vector2(size.x * 0.5 + 440.0, size.y * 0.5 + 330.0), true)


static func draw_header(canvas: CanvasItem, middle: Vector2, title: String) -> void:
	var panel := Rect2(middle - Vector2(780.0, 262.0), Vector2(1560.0, 540.0))
	UiStyle.slab(canvas, panel, Color(UiStyle.INK, 0.93), 0.08)
	UiStyle.stripes(canvas, UiStyle.corners(panel, 0.08), Color(1.0, 1.0, 1.0, 0.03))
	canvas.draw_set_transform(middle + Vector2(-730.0, -300.0), deg_to_rad(-3.0))
	var width := UiStyle.text_width(title, 76) + 96.0
	UiStyle.slab(canvas, Rect2(9.0, -73.0, width, 96.0), UiStyle.PAPER)
	UiStyle.slab(canvas, Rect2(0.0, -82.0, width, 96.0), UiStyle.LIME)
	UiStyle.write(canvas, Vector2(42.0, -6.0), title, 76, UiStyle.INK)
	canvas.draw_set_transform(Vector2.ZERO)


func _draw_row(corner: Vector2, row: Array, index: int) -> void:
	var rect := Rect2(corner, Vector2(726.0, ROW - 10.0))
	UiStyle.slab(self, rect, Color(1.0, 1.0, 1.0, 0.09 if index % 2 == 0 else 0.04))
	UiStyle.write(self, corner + Vector2(30.0, 37.0), (row[0] as String).to_upper(), 22, UiStyle.PAPER)
	var at := corner + Vector2(328.0, 15.0)
	var pads: Array[String] = []
	for action: StringName in row[1]:
		var key := UiStyle.binding(action, false)
		if not key.is_empty():
			at.x += UiStyle.key(self, at, key) + 6.0
		var pad := UiStyle.binding(action, true)
		if not pad.is_empty() and pad not in pads:
			pads.append(pad)
	at.x = corner.x + 690.0
	pads.reverse()
	for pad in pads:
		at.x -= maxf(UiStyle.text_width(pad, 16, UiStyle.plain()) + 18.0, 28.0)
		UiStyle.key(self, at, pad, true)
		at.x -= 6.0
