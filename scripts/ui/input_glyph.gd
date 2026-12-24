class_name InputGlyph
## The key, mouse button, or gamepad part that an action is bound to, drawn in code. What is
## drawn follows the device that was used last.

const PAD_LETTERS := {JOY_BUTTON_A: "A", JOY_BUTTON_B: "B", JOY_BUTTON_X: "X", JOY_BUTTON_Y: "Y"}
const PAD_SHOULDERS := {JOY_BUTTON_LEFT_SHOULDER: "LB", JOY_BUTTON_RIGHT_SHOULDER: "RB"}
const PAD_STICKS := {JOY_BUTTON_LEFT_STICK: "L3", JOY_BUTTON_RIGHT_STICK: "R3"}
const PAD_ARROWS := {
	JOY_BUTTON_DPAD_UP: Vector2.UP, JOY_BUTTON_DPAD_DOWN: Vector2.DOWN,
	JOY_BUTTON_DPAD_LEFT: Vector2.LEFT, JOY_BUTTON_DPAD_RIGHT: Vector2.RIGHT,
}
const PAD_TRIGGERS := {JOY_AXIS_TRIGGER_LEFT: "LT", JOY_AXIS_TRIGGER_RIGHT: "RT"}
const SHORT_NAMES := {"ESCAPE": "ESC", "PAGEUP": "PG UP", "PAGEDOWN": "PG DN"}

## Changes when hints must be drawn again.
static var is_gamepad: bool = false


## The first event of an action that belongs to a device, or null.
static func event_for(action: StringName, for_gamepad: bool) -> InputEvent:
	if not InputMap.has_action(action):
		return null
	for event in InputMap.action_get_events(action):
		var is_pad := event is InputEventJoypadButton or event is InputEventJoypadMotion
		if is_pad == for_gamepad:
			return event
	return null


## Two actions with the same picture need it only once, such as the four ways of a stick.
static func signature(action: StringName, for_gamepad: bool) -> String:
	var event := event_for(action, for_gamepad)
	if event == null:
		return ""
	if event is InputEventJoypadMotion:
		return "axis %d" % ((event as InputEventJoypadMotion).axis / 2 if not is_trigger(event) else (event as InputEventJoypadMotion).axis + 100)
	return event.as_text()


static func is_trigger(event: InputEvent) -> bool:
	return event is InputEventJoypadMotion and (event as InputEventJoypadMotion).axis in PAD_TRIGGERS


## Draws the hint with its top left at a place and returns its width; 0 if nothing is bound.
## Without a canvas it only measures.
static func draw(
	canvas: CanvasItem, place: Vector2, action: StringName, high: float = 28.0,
	for_gamepad: bool = is_gamepad
) -> float:
	var event := event_for(action, for_gamepad)
	if event is InputEventKey:
		return _key(canvas, place, key_name(event as InputEventKey), high)
	if event is InputEventMouseButton:
		return _mouse(canvas, place, (event as InputEventMouseButton).button_index, high)
	if event is InputEventJoypadButton:
		return _pad_button(canvas, place, (event as InputEventJoypadButton).button_index, high)
	if event is InputEventJoypadMotion:
		var axis := (event as InputEventJoypadMotion).axis
		if axis in PAD_TRIGGERS:
			return _shoulder(canvas, place, PAD_TRIGGERS[axis], high, true)
		return _stick(canvas, place, "L" if axis <= JOY_AXIS_LEFT_Y else "R", high)
	return 0.0


## All the different hints of several actions in one row.
static func draw_row(
	canvas: CanvasItem, place: Vector2, actions: Array, high: float = 28.0,
	for_gamepad: bool = is_gamepad
) -> float:
	var seen: Array[String] = []
	var width := 0.0
	# Several arms of the cross are lit in one picture of it.
	var arrows: Array[Vector2] = []
	for action: StringName in actions:
		var button := event_for(action, for_gamepad) as InputEventJoypadButton
		if button != null and button.button_index in PAD_ARROWS:
			arrows.append(PAD_ARROWS[button.button_index])
	if not arrows.is_empty():
		if canvas != null:
			_cross(canvas, place + Vector2.ONE * high * 0.5, high * 0.5, arrows)
		width = high
	for action: StringName in actions:
		var mark := signature(action, for_gamepad)
		if mark.is_empty() or mark in seen or not arrows.is_empty():
			continue
		seen.append(mark)
		width += (5.0 if width > 0.0 else 0.0)
		width += draw(canvas, place + Vector2(width, 0.0), action, high, for_gamepad)
	return width


static func key_name(event: InputEventKey) -> String:
	var name := OS.get_keycode_string(event.physical_keycode if event.physical_keycode != 0 else event.keycode).to_upper()
	name = SHORT_NAMES.get(name, name)
	return "CTRL + " + name if event.ctrl_pressed else name


## A cap with one cut corner.
static func _key(canvas: CanvasItem, place: Vector2, text: String, high: float) -> float:
	var letters := roundi(high * 0.62)
	var width := maxf(UiStyle.text_width(text, letters, UiStyle.plain()) + high * 0.6, high)
	if canvas == null:
		return width
	var cut := high * 0.24
	var points := PackedVector2Array([
		place, place + Vector2(width - cut, 0.0), place + Vector2(width, cut),
		place + Vector2(width, high), place + Vector2(0.0, high),
	])
	UiStyle.rimmed(canvas, points, UiStyle.PAPER)
	_letter(canvas, Rect2(place, Vector2(width, high)), text, letters, UiStyle.INK)
	return width


static func _letter(canvas: CanvasItem, box: Rect2, text: String, letters: int, color: Color) -> void:
	var start := box.position.x + (box.size.x - UiStyle.text_width(text, letters, UiStyle.plain())) * 0.5
	var base := box.get_center().y + letters * 0.36
	UiStyle.write(canvas, Vector2(start, base), text, letters, color, 0, UiStyle.plain())


static func _mouse(canvas: CanvasItem, place: Vector2, button: int, high: float) -> float:
	var is_wheel := button == MOUSE_BUTTON_WHEEL_UP or button == MOUSE_BUTTON_WHEEL_DOWN
	var body := Vector2(high * 0.74, high)
	var width := body.x + (high * 0.5 if is_wheel else 0.0)
	if canvas == null:
		return width
	var middle := place + body * 0.5
	var shell := _capsule(middle, body * 0.5)
	UiStyle.rimmed(canvas, shell, UiStyle.PAPER)
	var split := high * 0.46
	if button == MOUSE_BUTTON_LEFT or button == MOUSE_BUTTON_RIGHT:
		var side := Rect2(place + Vector2(0.0 if button == MOUSE_BUTTON_LEFT else body.x * 0.5, 0.0), Vector2(body.x * 0.5, split))
		for piece in Geometry2D.intersect_polygons(shell, _box(side)):
			canvas.draw_colored_polygon(piece, UiStyle.LIME)
	else:
		var wheel := Rect2(Vector2(middle.x - high * 0.1, place.y + high * 0.12), Vector2(high * 0.2, high * 0.36))
		canvas.draw_rect(wheel.grow(1.5), UiStyle.INK)
		canvas.draw_rect(wheel, UiStyle.LIME)
	if not is_wheel and button != MOUSE_BUTTON_MIDDLE:
		canvas.draw_line(place + Vector2(1.0, split), place + Vector2(body.x - 1.0, split), UiStyle.INK, 1.5)
		canvas.draw_line(Vector2(middle.x, place.y + 1.0), Vector2(middle.x, place.y + split), UiStyle.INK, 1.5)
	if is_wheel:
		var way := -1.0 if button == MOUSE_BUTTON_WHEEL_UP else 1.0
		var tip := place + Vector2(body.x + high * 0.3, high * 0.5 + way * high * 0.2)
		var arrow := PackedVector2Array([
			tip, tip + Vector2(high * 0.2, -way * high * 0.36), tip + Vector2(-high * 0.2, -way * high * 0.36)
		])
		UiStyle.rimmed(canvas, arrow, UiStyle.PAPER)
	return width


static func _pad_button(canvas: CanvasItem, place: Vector2, button: int, high: float) -> float:
	if button in PAD_SHOULDERS:
		return _shoulder(canvas, place, PAD_SHOULDERS[button], high, false)
	if button in PAD_STICKS:
		return _stick(canvas, place, PAD_STICKS[button], high)
	if canvas == null:
		return high
	var middle := place + Vector2.ONE * high * 0.5
	if button in PAD_ARROWS:
		_cross(canvas, middle, high * 0.5, [PAD_ARROWS[button]])
		return high
	UiStyle.rimmed(canvas, _capsule(middle, Vector2.ONE * high * 0.5), UiStyle.PAPER)
	if button in PAD_LETTERS:
		_letter(canvas, Rect2(place, Vector2.ONE * high), PAD_LETTERS[button], roundi(high * 0.64), UiStyle.INK)
	else:
		for index in range(3):
			var y := middle.y + (index - 1) * high * 0.18
			canvas.draw_line(Vector2(middle.x - high * 0.22, y), Vector2(middle.x + high * 0.22, y), UiStyle.INK, high * 0.09)
	return high


## A bumper leans in at the top; a trigger hangs down like a hook.
static func _shoulder(canvas: CanvasItem, place: Vector2, text: String, high: float, is_low: bool) -> float:
	var width := high * 1.34
	if canvas == null:
		return width
	var cut := high * 0.34
	var is_left := text.begins_with("L")
	var points := PackedVector2Array([
		place + Vector2(cut if is_left else 0.0, 0.0), place + Vector2(width if is_left else width - cut, 0.0),
		place + Vector2(width, 0.0 if is_left else cut), place + Vector2(width, high),
		place + Vector2(0.0, high), place + Vector2(0.0, cut if is_left else 0.0),
	])
	UiStyle.rimmed(canvas, points, UiStyle.PAPER)
	if is_low:
		canvas.draw_line(place + Vector2(3.0, high - 2.5), place + Vector2(width - 3.0, high - 2.5), UiStyle.INK, 2.0)
	_letter(canvas, Rect2(place, Vector2(width, high)), text, roundi(high * 0.6), UiStyle.INK)
	return width


static func _stick(canvas: CanvasItem, place: Vector2, text: String, high: float) -> float:
	if canvas == null:
		return high
	var middle := place + Vector2.ONE * high * 0.5
	UiStyle.rimmed(canvas, _capsule(middle, Vector2.ONE * high * 0.5), UiStyle.PAPER)
	if text.length() < 2:
		canvas.draw_arc(middle, high * 0.39, 0.0, TAU, 24, UiStyle.INK, 1.5, true)
	_letter(canvas, Rect2(place, Vector2.ONE * high), text, roundi(high * (0.54 if text.length() < 2 else 0.52)), UiStyle.INK)
	return high


static func _cross(canvas: CanvasItem, middle: Vector2, reach: float, lit: Array[Vector2]) -> void:
	var arm := reach * 0.36
	var points := PackedVector2Array([
		Vector2(-arm, -reach), Vector2(arm, -reach), Vector2(arm, -arm), Vector2(reach, -arm),
		Vector2(reach, arm), Vector2(arm, arm), Vector2(arm, reach), Vector2(-arm, reach),
		Vector2(-arm, arm), Vector2(-reach, arm), Vector2(-reach, -arm), Vector2(-arm, -arm),
	])
	for index in range(points.size()):
		points[index] += middle
	UiStyle.rimmed(canvas, points, UiStyle.PAPER)
	for way in lit:
		var tip := middle + way * reach * 0.62
		canvas.draw_rect(Rect2(tip - Vector2.ONE * arm * 0.95, Vector2.ONE * arm * 1.9), UiStyle.INK)
		canvas.draw_rect(Rect2(tip - Vector2.ONE * arm * 0.7, Vector2.ONE * arm * 1.4), UiStyle.LIME)


static func _box(box: Rect2) -> PackedVector2Array:
	return PackedVector2Array([
		box.position, Vector2(box.end.x, box.position.y), box.end, Vector2(box.position.x, box.end.y)
	])


## A round-ended shape; with equal sides it is a circle.
static func _capsule(middle: Vector2, half: Vector2) -> PackedVector2Array:
	var points := PackedVector2Array()
	var straight := maxf(half.y - half.x, 0.0)
	for index in range(24):
		var way := Vector2.from_angle(TAU * index / 24.0 + TAU / 48.0)
		points.append(middle + way * half.x + Vector2(0.0, signf(way.y) * straight))
	return points
