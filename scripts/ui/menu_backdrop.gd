class_name MenuBackdrop
extends ColorRect
## Draws the world out of focus below the ink of an open page. It eases in and out with the
## page and costs nothing while the game is played.

const BLUR := preload("res://resources/shaders/menu_blur.gdshader")
const TIME := UiStyle.LONG

## 0 is the clear world.
var amount: float = 0.0

var _wanted: float = 0.0


func _init() -> void:
	name = "Backdrop"
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false
	var blur := ShaderMaterial.new()
	blur.shader = BLUR
	material = blur


func focus(wanted: float) -> void:
	_wanted = wanted


## The ink ends where this cut crosses the middle of the height.
func cut_at(edge: float) -> void:
	var blur := material as ShaderMaterial
	blur.set_shader_parameter(&"edge", edge / size.x)
	blur.set_shader_parameter(&"lean", size.y * UiStyle.SLANT / size.x)


func _process(delta: float) -> void:
	if amount == _wanted:
		return
	amount = move_toward(amount, _wanted, delta / TIME)
	visible = amount > 0.0
	(material as ShaderMaterial).set_shader_parameter(&"amount", smoothstep(0.0, 1.0, amount))
