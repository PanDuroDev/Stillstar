class_name ScreenWipe
extends Control
## Leaning slabs that cross the screen and hide a change of scene behind them.

const TIME := UiStyle.LONG
const BANDS: Array[Color] = [UiStyle.LIME, UiStyle.PAPER, UiStyle.INK]
const GAP := 0.14

## 0 open, 1 closed, 2 open again on the other side.
var _place: float = 0.0


func _init() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func is_busy() -> bool:
	return _place > 0.0 and _place < 2.0


func cover_now() -> void:
	_place = 1.0
	queue_redraw()


func close() -> void:
	await _run(0.0, 1.0)


func open() -> void:
	await _run(1.0, 2.0)


func _run(from: float, to: float) -> void:
	# Busy from the first moment, so nothing else can start.
	_move(maxf(from, 0.001))
	var tween := create_tween()
	tween.tween_method(_move, from, to, TIME).set_ease(
		Tween.EASE_OUT if to < 1.5 else Tween.EASE_IN
	).set_trans(Tween.TRANS_CUBIC)
	await tween.finished


func _move(place: float) -> void:
	_place = place
	queue_redraw()


func _draw() -> void:
	if not is_busy():
		return
	var lean := size.y * UiStyle.SLANT
	var span := size.x + lean * 2.0
	for index in range(BANDS.size()):
		var late := index * GAP
		var front := clampf(_place * (1.0 + GAP * 2.0) - late, 0.0, 1.0) * span
		# The last slab leaves first, so the colours trail behind it.
		var back := clampf((_place - 1.0) * (1.0 + GAP * 2.0) - (BANDS.size() - 1 - index) * GAP * 0.6, 0.0, 1.0) * span
		if front - back < 1.0:
			continue
		draw_colored_polygon(PackedVector2Array([
			Vector2(back, 0.0), Vector2(front, 0.0), Vector2(front - lean, size.y), Vector2(back - lean, size.y)
		]), BANDS[index])
