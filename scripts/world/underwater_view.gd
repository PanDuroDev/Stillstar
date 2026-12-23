class_name UnderwaterView
extends MeshInstance3D
## Fills the screen with water while the active camera is below a water surface.

## The effect starts this far above the surface, so the waterline crosses the screen.
const MARGIN := 0.4


func _ready() -> void:
	visible = false


func _process(_delta: float) -> void:
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		visible = false
		return
	var level := WaterSurface.highest_level_at(get_tree(), camera.global_position)
	visible = camera.global_position.y < level + MARGIN
	if visible:
		(material_override as ShaderMaterial).set_shader_parameter("water_level", level)


func is_submerged() -> bool:
	return visible
