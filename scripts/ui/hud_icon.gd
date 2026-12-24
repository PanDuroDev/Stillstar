class_name HudIcon
## Pictures of the skills, drawn in code. Each fits a circle of the given reach.


static func draw(canvas: CanvasItem, id: StringName, middle: Vector2, reach: float, color: Color) -> void:
	match id:
		&"light":
			_crescent(canvas, middle, reach, color, -0.6, 0.62)
		&"heavy":
			_crescent(canvas, middle + Vector2(0.0, -reach * 0.1), reach, color, 0.15, 0.36)
			_fan(canvas, middle + Vector2(reach * 0.1, reach * 0.62), reach * 0.75, color)
		&"fire":
			for index in range(3):
				_bullet(canvas, middle + Vector2((index - 1) * reach * 0.62, (1 - index) * reach * 0.16), reach * 0.74, color)
		&"aim":
			canvas.draw_arc(middle, reach * 0.62, 0.0, TAU, 32, color, reach * 0.16, true)
			for way: Vector2 in [Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT]:
				canvas.draw_line(middle + way * reach * 0.42, middle + way * reach, color, reach * 0.16)
			canvas.draw_circle(middle, reach * 0.12, color)
		&"dodge":
			for index in range(2):
				_chevron(canvas, middle + Vector2((index - 0.2) * reach * 0.6, 0.0), reach * 0.78, color)
			for index in range(3):
				var y := middle.y + (index - 1) * reach * 0.42
				canvas.draw_line(Vector2(middle.x - reach, y), Vector2(middle.x - reach * (0.55 if index != 1 else 0.35), y), color, reach * 0.12)
		&"reload":
			for turn: float in [0.0, PI]:
				canvas.draw_arc(middle, reach * 0.68, turn + 0.35, turn + PI - 0.5, 16, color, reach * 0.2, true)
				var tip := middle + Vector2.from_angle(turn + PI - 0.2) * reach * 0.68
				var way := Vector2.from_angle(turn + PI * 1.5 - 0.3)
				var side := Vector2(-way.y, way.x)
				canvas.draw_colored_polygon(PackedVector2Array([
					tip + way * reach * 0.26, tip + side * reach * 0.34 - way * reach * 0.2, tip - side * reach * 0.34 - way * reach * 0.2
				]), color)
		&"ultimate":
			_cut_star(canvas, middle, reach, color)


## A blade's path: thick in the middle and nothing at its ends.
static func _crescent(canvas: CanvasItem, middle: Vector2, reach: float, color: Color, turn: float, thick: float) -> void:
	var outer := PackedVector2Array()
	var inner := PackedVector2Array()
	for index in range(17):
		var share := index / 16.0
		var angle := turn - PI * 0.72 + share * PI * 1.1
		var way := Vector2.from_angle(angle)
		outer.append(middle + way * reach)
		inner.append(middle + way * reach * (1.0 - thick * sin(share * PI) * 0.75) + Vector2(0.001, 0.0))
	inner.reverse()
	outer.append_array(inner.slice(1, 16))
	canvas.draw_colored_polygon(outer, color)


## Splinters that a heavy blow throws from the ground.
static func _fan(canvas: CanvasItem, foot: Vector2, reach: float, color: Color) -> void:
	for turn: float in [-0.95, -0.3, 0.4, 1.0]:
		var way := Vector2.UP.rotated(turn)
		var side := Vector2(-way.y, way.x) * reach * 0.13
		canvas.draw_colored_polygon(PackedVector2Array([
			foot + way * reach * 0.28 - side, foot + way * reach, foot + way * reach * 0.28 + side
		]), color)


static func _bullet(canvas: CanvasItem, middle: Vector2, reach: float, color: Color) -> void:
	var half := reach * 0.26
	canvas.draw_colored_polygon(PackedVector2Array([
		middle + Vector2(-half, reach * 0.55), middle + Vector2(-half, -reach * 0.35), middle + Vector2(-half * 0.4, -reach),
		middle + Vector2(half * 0.4, -reach), middle + Vector2(half, -reach * 0.35), middle + Vector2(half, reach * 0.55),
	]), color)
	canvas.draw_rect(Rect2(middle + Vector2(-half, reach * 0.7), Vector2(half * 2.0, reach * 0.28)), color)


static func _chevron(canvas: CanvasItem, middle: Vector2, reach: float, color: Color) -> void:
	var thick := Vector2(reach * 0.42, 0.0)
	canvas.draw_colored_polygon(PackedVector2Array([
		middle + Vector2(-reach * 0.4, -reach), middle + Vector2(-reach * 0.4, -reach) + thick,
		middle + Vector2(reach * 0.3, 0.0) + thick, middle + Vector2(-reach * 0.4, reach) + thick,
		middle + Vector2(-reach * 0.4, reach), middle + Vector2(reach * 0.3, 0.0),
	]), color)


## A star in two halves, cut the same way as the headlines.
static func _cut_star(canvas: CanvasItem, middle: Vector2, reach: float, color: Color) -> void:
	var star := PackedVector2Array()
	for index in range(8):
		star.append(middle + Vector2.UP.rotated(TAU * index / 8.0) * reach * (1.0 if index % 2 == 0 else 0.34))
	var along := Vector2.from_angle(-0.62)
	var across := Vector2(-along.y, along.x)
	for side: float in [-1.0, 1.0]:
		var near := middle + across * side * reach * 0.07
		var half := PackedVector2Array([
			near - along * reach * 2.0, near + along * reach * 2.0,
			near + along * reach * 2.0 + across * side * reach * 2.0, near - along * reach * 2.0 + across * side * reach * 2.0,
		])
		for piece in Geometry2D.intersect_polygons(star, half):
			for index in range(piece.size()):
				piece[index] += along * side * reach * 0.1
			canvas.draw_colored_polygon(piece, color)
