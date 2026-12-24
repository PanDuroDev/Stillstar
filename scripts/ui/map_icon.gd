class_name MapIcon
## Signs of the map, drawn in code: one plain picture for each kind of place, on a small
## leaning plate, and the shapes of the player's pins.

const REACH := 13.0


## A mark with its middle at a place. `lit` lifts the chosen or touched one.
static func draw(canvas: CanvasItem, mark: MapMark, at: Vector2, is_found: bool, lit: float = 0.0, reach: float = REACH) -> void:
	reach *= 1.0 + lit * 0.18
	if mark.is_pin():
		pin(canvas, mark.shape, at, reach * 0.95, mark.color())
		return
	var is_enemy := mark.group() == &"enemies"
	plate(canvas, at, reach, UiStyle.RED if is_enemy else UiStyle.PAPER, lit > 0.5, is_found)
	if is_found:
		sign_of(canvas, mark.kind, at, reach * 0.62, UiStyle.INK if lit > 0.5 or is_enemy else UiStyle.PAPER)
	else:
		var letters := roundi(reach * 1.35)
		var wide := UiStyle.text_width("?", letters)
		UiStyle.write(canvas, at + Vector2(-wide * 0.5 - reach * 0.06, letters * 0.36), "?", letters, UiStyle.INK if lit > 0.5 else UiStyle.GRAY)


static func plate(canvas: CanvasItem, at: Vector2, reach: float, tone: Color, is_lit: bool, is_found: bool) -> void:
	var box := Rect2(at - Vector2(reach * 1.18, reach), Vector2(reach * 2.36, reach * 2.0))
	UiStyle.slab(canvas, box.grow(2.5), Color(UiStyle.INK, 0.95))
	if is_lit:
		UiStyle.slab(canvas, box, UiStyle.LIME if tone != UiStyle.RED else tone)
	elif tone == UiStyle.RED:
		UiStyle.slab(canvas, box, tone)
	else:
		UiStyle.outline(canvas, box, Color(tone if is_found else UiStyle.GRAY, 0.9 if is_found else 0.6), 1.5)


## Each picture fits a circle of the given reach.
static func sign_of(canvas: CanvasItem, kind: StringName, at: Vector2, reach: float, color: Color) -> void:
	var on := func(points: Array) -> PackedVector2Array:
		var all := PackedVector2Array()
		for point: Vector2 in points:
			all.append(at + point * reach)
		return all
	var wide := maxf(reach * 0.24, 1.5)
	match kind:
		&"city":
			for house: Array in [[-1.0, -0.1, 0.52], [-0.36, -1.0, 0.62], [0.38, -0.45, 0.62]]:
				canvas.draw_rect(Rect2(at + Vector2(house[0], house[1]) * reach, Vector2(house[2], 0.9 - house[1]) * reach), color)
		&"beacon":
			canvas.draw_colored_polygon(on.call([Vector2(-0.22, -0.4), Vector2(0.22, -0.4), Vector2(0.42, 0.95), Vector2(-0.42, 0.95)]), color)
			canvas.draw_arc(at + Vector2(0.0, -0.5) * reach, reach * 0.62, -PI * 0.85, -PI * 0.15, 10, color, wide * 0.8, true)
		&"tower":
			canvas.draw_colored_polygon(on.call([Vector2(0.15, -1.0), Vector2(0.75, -0.8), Vector2(0.1, 0.8), Vector2(-0.6, 0.6)]), color)
			canvas.draw_line(at + Vector2(-1.0, 0.92) * reach, at + Vector2(0.9, 0.92) * reach, color, wide)
		&"crater":
			canvas.draw_arc(at, reach * 0.8, 0.0, TAU, 20, color, wide, true)
			canvas.draw_circle(at, reach * 0.3, color)
		&"house":
			canvas.draw_colored_polygon(on.call([Vector2(0.0, -1.0), Vector2(1.05, -0.05), Vector2(0.72, -0.05), Vector2(0.72, 0.9), Vector2(0.22, 0.9), Vector2(0.22, 0.25), Vector2(-0.22, 0.25), Vector2(-0.22, 0.9), Vector2(-0.72, 0.9), Vector2(-0.72, -0.05), Vector2(-1.05, -0.05)]), color)
		&"viewpoint":
			var lid := PackedVector2Array()
			for index in range(16):
				var x := cos(TAU * index / 16.0)
				lid.append(at + Vector2(x, sin(TAU * index / 16.0) * (1.0 - absf(x) * 0.4) * 0.62) * reach)
			lid.append(lid[0])
			canvas.draw_polyline(lid, color, wide * 0.8, true)
			canvas.draw_circle(at, reach * 0.28, color)
		&"summit":
			canvas.draw_colored_polygon(on.call([Vector2(-1.05, 0.85), Vector2(-0.2, -0.95), Vector2(0.18, -0.2), Vector2(0.42, -0.5), Vector2(1.05, 0.85)]), color)
		&"fall":
			for index in range(3):
				var x := (index - 1) * 0.55
				canvas.draw_line(at + Vector2(x, -0.95 + absf(x) * 0.5) * reach, at + Vector2(x, 0.5) * reach, color, wide)
			_wave(canvas, at + Vector2(0.0, 0.85) * reach, reach, color, wide)
		&"lake", &"mouth":
			for index in range(3):
				_wave(canvas, at + Vector2(0.0, (index - 1) * 0.6) * reach, reach * (1.0 if kind == &"lake" else 0.45 + index * 0.27), color, wide)
		&"ice":
			for index in range(3):
				var way := Vector2.from_angle(PI * index / 3.0 + PI * 0.5) * reach
				canvas.draw_line(at - way, at + way, color, wide * 0.85)
		&"island":
			canvas.draw_colored_polygon(on.call([Vector2(-0.8, 0.3), Vector2(-0.3, -0.45), Vector2(0.25, -0.65), Vector2(0.8, 0.3)]), color)
			_wave(canvas, at + Vector2(0.0, 0.75) * reach, reach, color, wide)
		&"bridge":
			canvas.draw_line(at + Vector2(-1.0, -0.25) * reach, at + Vector2(1.0, -0.25) * reach, color, wide * 1.2)
			canvas.draw_arc(at + Vector2(0.0, 0.75) * reach, reach * 0.62, PI, TAU, 12, color, wide, true)
			for side: float in [-0.9, 0.9]:
				canvas.draw_line(at + Vector2(side, -0.2) * reach, at + Vector2(side, 0.8) * reach, color, wide)
		&"start":
			canvas.draw_colored_polygon(on.call([Vector2(0.0, -1.0), Vector2(0.75, 0.0), Vector2(0.0, 1.0), Vector2(-0.75, 0.0)]), color)
		&"camp":
			canvas.draw_colored_polygon(on.call([Vector2(0.0, -0.85), Vector2(1.0, 0.8), Vector2(0.3, 0.8), Vector2(0.0, 0.1), Vector2(-0.3, 0.8), Vector2(-1.0, 0.8)]), color)
		&"leader":
			canvas.draw_colored_polygon(on.call([Vector2(-1.0, -0.7), Vector2(-0.45, 0.0), Vector2(0.0, -0.95), Vector2(0.45, 0.0), Vector2(1.0, -0.7), Vector2(0.75, 0.8), Vector2(-0.75, 0.8)]), color)
		_:
			canvas.draw_circle(at, reach * 0.6, color)


static func _wave(canvas: CanvasItem, at: Vector2, reach: float, color: Color, wide: float) -> void:
	var line := PackedVector2Array()
	for index in range(13):
		var x := index / 6.0 - 1.0
		line.append(at + Vector2(x * reach, sin(x * TAU) * reach * 0.17))
	canvas.draw_polyline(line, color, wide * 0.85, true)


## The player's own marks have no plate, so they are never taken for places of the world.
static func pin(canvas: CanvasItem, shape: int, at: Vector2, reach: float, color: Color) -> void:
	var points := PackedVector2Array()
	match MapMark.SHAPES[shape]:
		&"flag":
			points = PackedVector2Array([Vector2(-0.75, -1.0), Vector2(0.95, -0.5), Vector2(-0.45, 0.0), Vector2(-0.45, 1.0), Vector2(-0.75, 1.0)])
		&"star":
			for index in range(10):
				points.append(Vector2.UP.rotated(TAU * index / 10.0) * (1.05 if index % 2 == 0 else 0.46))
		&"cross":
			for index in range(4):
				var way := Vector2.UP.rotated(PI * 0.25 + PI * 0.5 * index)
				var side := way.orthogonal() * 0.24
				points.append_array([way + side, way - side, (way - way.orthogonal()).normalized() * 0.34])
		&"ring":
			for index in range(18):
				points.append(Vector2.UP.rotated(TAU * index / 18.0) * 0.85)
		&"drop":
			points.append(Vector2(0.0, 1.1))
			for index in range(13):
				points.append(Vector2(0.0, -0.3) + Vector2.from_angle(PI * 0.86 + PI * 1.28 * index / 12.0) * 0.68)
	for index in range(points.size()):
		points[index] = at + points[index] * reach
	UiStyle.rimmed(canvas, points, color, 5.0)
	if MapMark.SHAPES[shape] in [&"ring", &"drop"]:
		var hole := at if MapMark.SHAPES[shape] == &"ring" else at + Vector2(0.0, -0.3) * reach
		canvas.draw_circle(hole, reach * (0.45 if MapMark.SHAPES[shape] == &"ring" else 0.28), UiStyle.INK)


## A talk that opens a task or carries one on.
static func quest(canvas: CanvasItem, at: Vector2, reach: float) -> void:
	UiStyle.rimmed(canvas, HudMinimap.diamond(at, reach * 1.25), UiStyle.GOLD, 5.0)
	canvas.draw_line(at + Vector2(0.0, -reach * 0.8), at + Vector2(0.0, reach * 0.15), UiStyle.INK, reach * 0.3)
	canvas.draw_circle(at + Vector2(0.0, reach * 0.62), reach * 0.2, UiStyle.INK)


## Four strokes around the chosen target.
static func aim(canvas: CanvasItem, at: Vector2, reach: float, color: Color = UiStyle.LIME) -> void:
	for index in range(4):
		var way := Vector2.UP.rotated(PI * 0.5 * index)
		var side := way.orthogonal()
		var tip := at + way * reach
		UiStyle.rimmed(canvas, PackedVector2Array([tip, tip + way * reach * 0.42 + side * reach * 0.24, tip + way * reach * 0.42 - side * reach * 0.24]), color, 3.0)


## The player: an arrow head that looks along `angle`, clockwise from the top.
static func arrow(canvas: CanvasItem, at: Vector2, angle: float, reach: float) -> void:
	var points := PackedVector2Array([Vector2(0.0, -1.15), Vector2(0.78, 0.85), Vector2(0.0, 0.42), Vector2(-0.78, 0.85)])
	for index in range(points.size()):
		points[index] = at + points[index].rotated(angle) * reach
	UiStyle.rimmed(canvas, points, UiStyle.LIME, 5.0)


## Metres as people read them.
static func distance_text(metres: float) -> String:
	return "%.1f KM" % (metres / 1000.0) if metres >= 1000.0 else "%d M" % (roundi(metres / 5.0) * 5 if metres > 50.0 else roundi(metres))
