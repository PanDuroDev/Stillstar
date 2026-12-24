class_name UiStyle
## The look shared by the menus and the interface in the world. One idea carries it: the cut.
## A blade's stroke, always at the same lean, parts ink from the picture and leaves a thin
## lime trim, like the trims of the heroine's coat.
##
## Colours have one meaning each: lime is yours to use now, violet is energy on its way, gold
## is an opening in the enemy or in the story, red is danger, and white is everything that is simply read.
## Everything is drawn in code from the engine's own font.

const INK := Color(0.045, 0.045, 0.06)
const PAPER := Color(0.96, 0.96, 0.93)
const LIME := Color(0.72, 1.0, 0.1)
const VIOLET := Color(0.55, 0.3, 1.0)
const GOLD := Color(1.0, 0.8, 0.25)
const RED := Color(1.0, 0.28, 0.3)
const VIOLET_LIGHT := Color(0.72, 0.56, 1.0)
const GRAY := Color(0.62, 0.62, 0.66)
## Ink below things in the world: dark enough for white text over snow.
const SHADE := Color(0.045, 0.045, 0.06, 0.78)
## Sideways shift of an edge for each pixel of its height.
const SLANT := 0.28
## How much of the soft world the ink of a menu hides.
const INK_COVER := 0.84
## The blade of the great cut ends, and its splinter starts, at these shares of the height.
const BLADE_END := 0.78
const SPLINTER_START := 0.34

static var _heavy: FontVariation
static var _plain: FontVariation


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
	# What has run empty has no shape to fill.
	if rect.size.y > 0.1 and rect.size.x > rect.size.y * slant + 0.1:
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


## A straight stroke between two points with ends cut level, as a slab's sides are.
static func stroke(canvas: CanvasItem, from: Vector2, to: Vector2, width: float, color: Color) -> void:
	var is_upright := absf(to.y - from.y) > absf(to.x - from.x)
	var half := Vector2(width * 0.5, 0.0) if is_upright else Vector2(0.0, width * 0.5)
	if from.distance_squared_to(to) > 1.0:
		canvas.draw_colored_polygon(PackedVector2Array([from - half, to - half, to + half, from + half]), color)


## A small filled shape with an ink rim, readable over any ground.
static func rimmed(canvas: CanvasItem, points: PackedVector2Array, color: Color, rim: float = 4.0) -> void:
	var edge := points.duplicate()
	edge.append(points[0])
	canvas.draw_polyline(edge, Color(INK, 0.9 * color.a), rim, true)
	canvas.draw_colored_polygon(points, color)


## The empty part of a bar, a little larger than what fills it.
static func meter(canvas: CanvasItem, bar: Rect2, share: float, color: Color, rim: float = 2.5) -> void:
	fill(canvas, Rect2(bar.position - Vector2(rim + rim * SLANT, rim), bar.size + Vector2(rim * (1.0 + SLANT) * 2.0, rim * 2.0)), share, color)


## The full part of a bar. Its end keeps the lean, however short it is.
static func fill(canvas: CanvasItem, bar: Rect2, share: float, color: Color) -> void:
	var lean := bar.size.y * SLANT
	var length := (bar.size.x - lean) * clampf(share, 0.0, 1.0)
	if length < 0.5:
		return
	var foot := bar.position + Vector2(0.0, bar.size.y)
	canvas.draw_colored_polygon(PackedVector2Array([
		bar.position + Vector2(lean, 0.0), bar.position + Vector2(lean + length, 0.0),
		foot + Vector2(length, 0.0), foot,
	]), color)


## The lime edge of a plate: a small blade along its left or right side, like the one of the
## menus. It is widest at the outer end and thins to a point.
static func blade(canvas: CanvasItem, plate: Rect2, is_right: bool, color: Color) -> void:
	var lean := plate.size.y * SLANT
	if is_right:
		var top := Vector2(plate.end.x + 5.0, plate.position.y)
		canvas.draw_colored_polygon(PackedVector2Array([top, top + Vector2(3.0, 0.0), Vector2(top.x - lean + 9.0, plate.end.y), Vector2(top.x - lean, plate.end.y)]), color)
	else:
		var top := Vector2(plate.position.x + lean - 5.0, plate.position.y)
		canvas.draw_colored_polygon(PackedVector2Array([top - Vector2(9.0, 0.0), top, Vector2(top.x - lean, plate.end.y), Vector2(top.x - lean - 3.0, plate.end.y)]), color)


## The great cut of a menu: ink left of a leaning edge. Along it lies the stroke that made it:
## a lime blade that enters full at the top and thins to a point, and a splinter of ink that
## starts as a point beside it and leaves full at the foot. The gaps between them stay even.
## `edge` is where the cut crosses the middle of the height.
static func great_cut(canvas: CanvasItem, area: Vector2, edge: float) -> void:
	var lean := area.y * SLANT
	# A place along the cut: a share of the height, and pixels to its right.
	var at := func(down: float, right: float) -> Vector2:
		return Vector2(maxf(edge + (0.5 - down) * lean + right, 0.0), down * area.y)
	canvas.draw_colored_polygon(PackedVector2Array([
		Vector2.ZERO, at.call(0.0, 0.0) + Vector2(1.0, 0.0), at.call(1.0, 0.0) + Vector2(1.0, 0.0), Vector2(0.0, area.y)
	]), Color(INK, INK_COVER))
	if edge < lean:
		return
	var gap := 9.0
	var blade := area.y / 900.0 * 20.0
	shape(canvas, PackedVector2Array([at.call(0.0, gap), at.call(0.0, gap + blade), at.call(BLADE_END, gap)]), LIME)
	var meet := gap * 2.0 + blade * (1.0 - SPLINTER_START / BLADE_END)
	shape(canvas, PackedVector2Array([
		at.call(SPLINTER_START, meet), at.call(1.0, gap + blade * 2.1), at.call(1.0, gap), at.call(BLADE_END, gap * 2.0),
	]), INK)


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
