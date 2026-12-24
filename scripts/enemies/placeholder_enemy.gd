class_name PlaceholderEnemy
extends Enemy
## A plain grey body with a label, to try enemy data before there is a model. Large ones are
## boxes, the rest capsules, and a small block shows which way it looks.

const GREY := Color(0.62, 0.62, 0.64)
const STATE_COLORS: Dictionary[State, Color] = {
	State.WARNING: Color(0.95, 0.6, 0.2), State.STRIKING: Color(0.95, 0.25, 0.2),
	State.OPEN: Color(0.95, 0.85, 0.3), State.STAGGERED: Color(0.85, 0.85, 0.9),
}

var _paint := StandardMaterial3D.new()
var _look := Node3D.new()


func _ready() -> void:
	super()
	if data == null or data.size == null:
		return
	var size := data.size
	_paint.albedo_color = GREY
	add_child(_look)
	var body := MeshInstance3D.new()
	if size.height > 2.2:
		var box := BoxMesh.new()
		box.size = Vector3(size.radius * 1.7, size.height, size.radius * 1.7)
		body.mesh = box
	else:
		var capsule := CapsuleMesh.new()
		capsule.radius = size.radius
		capsule.height = size.height
		body.mesh = capsule
	body.position.y = size.height * 0.5
	body.material_override = _paint
	_look.add_child(body)
	var nose := MeshInstance3D.new()
	var block := BoxMesh.new()
	block.size = Vector3(size.radius, size.radius * 0.4, size.radius * 0.9)
	nose.mesh = block
	nose.position = Vector3(0.0, size.height * 0.82, -size.radius)
	nose.material_override = _paint
	_look.add_child(nose)
	var label := Label3D.new()
	label.text = "%s\n%s / %s / %s" % [data.display_name, data.rank.display_name, data.role.display_name, data.family.display_name]
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.pixel_size = 0.006
	label.outline_size = 10
	label.position.y = size.height + 0.75
	add_child(label)
	state_changed.connect(func(next: State) -> void: _paint.albedo_color = STATE_COLORS.get(next, GREY))


func _process(delta: float) -> void:
	_look.rotation.y = lerp_angle(_look.rotation.y, atan2(-_aim.x, -_aim.z), 1.0 - exp(-10.0 * delta))
	_paint.emission_enabled = hurt_glow > 0.0
	_paint.emission = Color.WHITE * hurt_glow
	_look.rotation.x = lerpf(_look.rotation.x, -1.3 if state == State.DEAD else 0.0, 1.0 - exp(-8.0 * delta))
