class_name UiStyle
## The look shared by the menus and the fight's interface: slanted slabs in ink and white with
## one lime accent, heavy narrow letters, printed dots, and stripes. Everything is drawn in
## code from the engine's own font, so there is nothing to download or license.

const INK := Color(0.045, 0.045, 0.06)
const PAPER := Color(0.96, 0.96, 0.93)
const LIME := Color(0.72, 1.0, 0.1)
const VIOLET := Color(0.55, 0.3, 1.0)
const GOLD := Color(1.0, 0.8, 0.25)
const RED := Color(1.0, 0.28, 0.3)
const GRAY := Color(0.62, 0.62, 0.66)
## Sideways shift of an edge for each pixel of its height.
const SLANT := 0.28
const DOT_CELL := 10

static var _heavy: FontVariation
static var _plain: FontVariation
static var _dots: ImageTexture
static var _stripes: ImageTexture


## Headlines and labels: bold, narrow, and leaning.
static func heavy() -> FontVariation:
	if _heavy == null:
		_heavy = _vary(1.25, 0.84, 0.2)
	return _heavy


## Small text that has to be read.
static func plain() -> FontVariation:
	if _plain == null:
		_plain = _vary(0.55, 0.92, 0.0)
	return _plain


static func _vary(weight: float, width: float, lean: float) -> FontVariation:
	var font := FontVariation.new()
	font.base_font = ThemeDB.fallback_font
	font.variation_embolden = weight
	font.variation_transform = Transform2D(Vector2(width, lean), Vector2(0.0, 1.0), Vector2.ZERO)
	return font


## Corners of a slab inside a rectangle; its sides lean to the right.
static func corners(rect: Rect2, slant: float = SLANT) -> PackedVector2Array:
	var shift := rect.size.y * slant
	return PackedVector2Array([
		rect.position + Vector2(shift, 0.0), rect.position + Vector2(rect.size.x, 0.0),
		rect.end - Vector2(shift, 0.0), rect.position + Vector2(0.0, rect.size.y),
	])


static func slab(canvas: CanvasItem, rect: Rect2, color: Color, slant: float = SLANT) -> void:
	shape(canvas, corners(rect, slant), color)


## A filled shape with smooth edges.
static func shape(canvas: CanvasItem, points: PackedVector2Array, color: Color) -> void:
	canvas.draw_colored_polygon(points, color)
	if color.a < 1.0:
		return
	var edge := points.duplicate()
	edge.append(points[0])
	canvas.draw_polyline(edge, color, 1.0, true)


static func outline(canvas: CanvasItem, rect: Rect2, color: Color, width: float = 2.0) -> void:
	var edge := corners(rect)
	edge.append(edge[0])
	canvas.draw_polyline(edge, color, width, true)


## Printed dots that grow from nothing at the left of the shape to a full tone at the right;
## `is_flipped` turns that round. The canvas must repeat its textures.
static func dots(canvas: CanvasItem, points: PackedVector2Array, color: Color, is_flipped: bool = false) -> void:
	var bounds := Rect2(points[0], Vector2.ZERO)
	for point in points:
		bounds = bounds.expand(point)
	var uvs := PackedVector2Array()
	var picture := _dot_picture()
	for index in range(points.size()):
		# Along the shape's own left and right sides the tone stays even.
		var across := 0.0 if index == 0 or index == points.size() - 1 else 1.0
		var tone := 1.0 - across if is_flipped else across
		uvs.append(Vector2(lerpf(0.004, 0.996, tone), (points[index].y - bounds.position.y) / picture.get_height()))
	canvas.draw_colored_polygon(points, color, uvs, picture)


static func stripes(canvas: CanvasItem, points: PackedVector2Array, color: Color, shift: float = 0.0) -> void:
	var picture := _stripe_picture()
	var uvs := PackedVector2Array()
	for point in points:
		uvs.append((point + Vector2(shift, 0.0)) / picture.get_width())
	canvas.draw_colored_polygon(points, color, uvs, picture)


## Dots on a leaning grid. Each column has one size, so the picture repeats downwards.
static func _dot_picture() -> ImageTexture:
	if _dots == null:
		var width := DOT_CELL * 24
		var height := DOT_CELL * 2
		var image := Image.create_empty(width, height, false, Image.FORMAT_RGBA8)
		for y in range(height):
			for x in range(width):
				var column := floori(float(x) / DOT_CELL)
				var lifted := y + (DOT_CELL / 2.0 if column % 2 == 1 else 0.0)
				var at := Vector2(fposmod(x, DOT_CELL), fposmod(lifted, DOT_CELL)) - Vector2.ONE * (DOT_CELL * 0.5 - 0.5)
				var reach := (column + 0.5) / 24.0 * DOT_CELL * 0.78
				image.set_pixel(x, y, Color(1.0, 1.0, 1.0, clampf(reach - at.length() + 0.5, 0.0, 1.0)))
		_dots = ImageTexture.create_from_image(image)
	return _dots


static func _stripe_picture() -> ImageTexture:
	if _stripes == null:
		var image := Image.create_empty(32, 32, false, Image.FORMAT_RGBA8)
		for y in range(32):
			for x in range(32):
				var along := fposmod(x + y, 32.0)
				var alpha := clampf(minf(along, 16.0 - along) + 0.5, 0.0, 1.0)
				image.set_pixel(x, y, Color(1.0, 1.0, 1.0, alpha))
		_stripes = ImageTexture.create_from_image(image)
	return _stripes


static func text_width(text: String, size: int, font: Font = null) -> float:
	var chosen := font if font != null else heavy()
	return chosen.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x


## Text whose baseline starts at a place. A rim keeps it readable over the world.
static func write(
	canvas: CanvasItem, place: Vector2, text: String, size: int, color: Color,
	rim: int = 0, font: Font = null
) -> void:
	var chosen := font if font != null else heavy()
	if rim > 0:
		canvas.draw_string_outline(
			chosen, place, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, rim, Color(INK, color.a)
		)
	canvas.draw_string(chosen, place, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, color)


## A key cap with its name; returns its width.
static func key(canvas: CanvasItem, place: Vector2, text: String, is_dark: bool = false) -> float:
	var width := maxf(text_width(text, 16, plain()) + 18.0, 28.0)
	var rect := Rect2(place, Vector2(width, 26.0))
	var back := INK if is_dark else PAPER
	canvas.draw_rect(rect, back)
	canvas.draw_rect(Rect2(place + Vector2(0.0, 26.0), Vector2(width, 3.0)), GRAY)
	if is_dark:
		canvas.draw_rect(rect, LIME, false, 1.5)
	var start := (width - text_width(text, 16, plain())) * 0.5
	write(canvas, place + Vector2(start, 19.0), text, 16, LIME if is_dark else INK, 0, plain())
	return width


## A strip of tape with running words, laid at an angle through a point.
static func tape(
	canvas: CanvasItem, middle: Vector2, angle: float, length: float, words: String,
	shift: float, back: Color, front: Color
) -> void:
	const HEIGHT := 34.0
	canvas.draw_set_transform(middle, angle)
	canvas.draw_rect(Rect2(-length * 0.5, -HEIGHT * 0.5, length, HEIGHT), back)
	var step := maxf(text_width(words, 20), 1.0)
	var start := -length * 0.5 - fposmod(shift, step)
	while start < length * 0.5:
		write(canvas, Vector2(start, 7.0), words, 20, front)
		start += step
	canvas.draw_set_transform(Vector2.ZERO)


## The name on the key, button, or stick that an action is bound to first.
static func binding(action: StringName, is_gamepad: bool) -> String:
	for event in InputMap.action_get_events(action):
		if is_gamepad:
			if event is InputEventJoypadButton:
				return PAD_BUTTONS.get((event as InputEventJoypadButton).button_index, "PAD")
			if event is InputEventJoypadMotion:
				return PAD_AXES.get((event as InputEventJoypadMotion).axis, "STICK")
		elif event is InputEventKey:
			var pressed := event as InputEventKey
			var name := OS.get_keycode_string(pressed.physical_keycode).to_upper()
			return "CTRL + " + name if pressed.ctrl_pressed else name
		elif event is InputEventMouseButton:
			return MOUSE_BUTTONS.get((event as InputEventMouseButton).button_index, "MOUSE")
	return ""


const PAD_BUTTONS := {
	JOY_BUTTON_A: "A", JOY_BUTTON_B: "B", JOY_BUTTON_X: "X", JOY_BUTTON_Y: "Y",
	JOY_BUTTON_START: "START", JOY_BUTTON_LEFT_STICK: "L3", JOY_BUTTON_RIGHT_STICK: "R3",
	JOY_BUTTON_LEFT_SHOULDER: "LB", JOY_BUTTON_RIGHT_SHOULDER: "RB",
	JOY_BUTTON_DPAD_UP: "D-UP", JOY_BUTTON_DPAD_DOWN: "D-DOWN",
	JOY_BUTTON_DPAD_LEFT: "D-LEFT", JOY_BUTTON_DPAD_RIGHT: "D-RIGHT",
}
const PAD_AXES := {
	JOY_AXIS_LEFT_X: "L STICK", JOY_AXIS_LEFT_Y: "L STICK", JOY_AXIS_RIGHT_X: "R STICK",
	JOY_AXIS_RIGHT_Y: "R STICK", JOY_AXIS_TRIGGER_LEFT: "LT", JOY_AXIS_TRIGGER_RIGHT: "RT",
}
const MOUSE_BUTTONS := {
	MOUSE_BUTTON_LEFT: "LMB", MOUSE_BUTTON_RIGHT: "RMB", MOUSE_BUTTON_MIDDLE: "MMB",
	MOUSE_BUTTON_WHEEL_UP: "WHEEL +", MOUSE_BUTTON_WHEEL_DOWN: "WHEEL -",
}
