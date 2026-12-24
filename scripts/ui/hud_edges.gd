class_name HudEdges
extends HudPart
## Danger at the sides of the screen: red cuts that flash with a blow and beat while the
## health is low. The middle of the picture stays clear.

const WIDTH := 96.0

var _struck: float = 0.0
var _clock: float = 0.0


func _init() -> void:
	super()
	set_anchors_preset(Control.PRESET_FULL_RECT)


func strike() -> void:
	_struck = 1.0


func update(delta: float, health: float) -> void:
	_struck = move_toward(_struck, 0.0, delta * 2.4)
	var is_low := health > 0.0 and health < HudVitals.LOW
	_clock = _clock + delta if is_low else 0.0
	var beat := 0.6 + 0.25 * cos(_clock * 5.0) if is_low else 0.0
	presence = maxf(_struck * 0.9, beat)
	visible = presence > 0.01
	modulate.a = presence
	if visible and _facts != [size]:
		_facts = [size]
		queue_redraw()


func _draw() -> void:
	var lean := size.y * UiStyle.SLANT * 0.34
	for side in range(2):
		var edge := size.x * side
		var inwards := 1.0 - 2.0 * side
		# Two splinters, a wide one at the corner and a thin one inside it.
		var tall := size.y if side == 0 else 0.0
		draw_colored_polygon(PackedVector2Array([
			Vector2(edge, tall), Vector2(edge + inwards * WIDTH, tall), Vector2(edge, absf(tall - lean * 2.6))
		]), UiStyle.RED)
		draw_colored_polygon(PackedVector2Array([
			Vector2(edge + inwards * (WIDTH + 16.0), tall), Vector2(edge + inwards * (WIDTH + 26.0), tall),
			Vector2(edge, absf(tall - lean * 3.6)), Vector2(edge, absf(tall - lean * 3.2)),
		]), UiStyle.RED)
