class_name CharacterEnemy
extends Enemy
## An enemy that wears one of the characters. It plays their clips from its state, so that a
## blow of the clip lands when the blow of the attack does, and shows a weapon in the hand.
## Hair, coat, and clips cost more than the fight itself, so they rest where nobody looks.

const HAND_BONE := "Weapon"
const FRAME_RATE := AttackData.FRAME_RATE
const HURT_CLIP := &"Hit"
const DEATH_CLIP := &"Death"
## There is no clip for a dazed character yet, so it crouches.
const OPEN_CLIP := &"Crouch_Idle"
const HOP_CLIP := &"Dodge"
## Of the way to the blow: how far the first part of the warning goes, and how far the slow
## middle part. The rest is quick, so that the eye feels the blow coming.
const RAISED := 0.7
const HELD := 0.82
const RAISE_TIME := 0.45
const HOLD_TIME := 0.82
## Cloth and hair move up to this distance; farther on the clips also skip frames.
const CLOTH_RANGE := 16.0
const SMOOTH_RANGE := 24.0
const FAR_STEP := 1.0 / 20.0
const LOOK_INTERVAL := 0.25
## A walk to the side turns the body this much towards it.
const SIDE_TURN := deg_to_rad(50.0)
## The cutting part of a weapon, from the grip.
const BLADE := Vector2(0.2, 1.1)

static var _glow: StandardMaterial3D

var _look := Node3D.new()
var _model: Node3D
var _clips: AnimationPlayer
var _face: FaceLife
var _cloth: Array[SkeletonModifier3D] = []
var _meshes: Array[MeshInstance3D] = []
var _hand := BoneAttachment3D.new()
var _trail: SlashTrail
var _seen := VisibleOnScreenNotifier3D.new()
var _is_near: bool = true
var _look_left: float = 0.0
## Time that the clips have still to catch up with.
var _behind: float = 0.0
var _was_glowing: bool = false


func _ready() -> void:
	super()
	if data == null or data.model_path.is_empty() or not ResourceLoader.exists(data.model_path):
		return
	_look.name = "Look"
	add_child(_look)
	_wear()
	_look_left = randf() * LOOK_INTERVAL
	state_changed.connect(_show)


func _wear() -> void:
	_model = (load(data.model_path) as PackedScene).instantiate() as Node3D
	_look.add_child(_model)
	_clips = _model.get_node(^"AnimationPlayer") as AnimationPlayer
	_clips.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	_face = _model.get_node_or_null(^"FaceLife") as FaceLife
	var skeleton := _model.get_node(^"Skeleton3D") as Skeleton3D
	for part in skeleton.get_children():
		if part is SkeletonModifier3D:
			_cloth.append(part)
		elif part is MeshInstance3D:
			_meshes.append(part)
	_hand.bone_name = HAND_BONE
	skeleton.add_child(_hand)
	if data.weapon != null:
		_hand.add_child(data.weapon.instantiate())
	_seen.aabb = AABB(Vector3(-1.5, 0.0, -1.5), Vector3(3.0, 2.4, 3.0))
	add_child(_seen)


func start(place: Vector3, facing: Vector3 = Vector3.FORWARD) -> void:
	super(place, facing)
	if _model == null:
		return
	_look.rotation.y = _heading()
	_drop_trail()
	_express(&"")
	_clips.play(&"Idle")
	# A row of soldiers must not breathe as one.
	_clips.seek(randf() * _clips.current_animation_length, true)


func _exit_tree() -> void:
	super()
	_drop_trail()


# --- Pictures ---------------------------------------------------------------------


func _process(delta: float) -> void:
	if _model == null:
		return
	_look_left -= delta
	if _look_left <= 0.0:
		_look_left = LOOK_INTERVAL
		_mind_distance()
	delta *= CombatClock.enemy_scale() if _stop_left <= 0.0 else 0.0
	_glow_when_hurt()
	_look.rotation.y = lerp_angle(_look.rotation.y, _heading(), 1.0 - exp(-12.0 * delta))
	_behind += delta
	# Out of view the clips wait, and catch up in one step when somebody looks again.
	if _behind <= 0.0 or not _seen.is_on_screen() or (not _is_near and _behind < FAR_STEP):
		return
	match state:
		State.WARNING:
			_wind_up()
		State.STRIKING, State.DEAD:
			_clips.speed_scale = 1.0
		State.STAGGERED:
			_clips.speed_scale = _clips.current_animation_length / data.stagger_time if _clips.is_playing() else 1.0
		State.RECOVERING:
			_clips.speed_scale = 1.0
			if _is_blow_over():
				_walk()
		State.OPEN:
			_play(OPEN_CLIP, 0.2)
			_clips.speed_scale = 1.0
		_:
			_walk()
	_clips.advance(_behind)
	if _trail != null:
		_draw_trail(_behind)
	_behind = 0.0


## Begins the clip of a new state.
func _show(next: State) -> void:
	if _model == null:
		return
	_drop_trail()
	_behind = 0.0
	match next:
		State.WARNING:
			if not attack.animation.is_empty():
				_clips.play(attack.animation, 0.12)
				_clips.seek(attack.clip_start / FRAME_RATE)
		State.STRIKING:
			_begin_blow()
		State.STAGGERED:
			_clips.play(HURT_CLIP, 0.05)
			_clips.seek(0.0)
		State.DEAD:
			_clips.play(DEATH_CLIP, 0.1)
			_clips.seek(0.0)
		State.NOTICING, State.CHASING:
			_express(data.expression)
		State.RETURNING:
			_express(&"")


## The clip runs to its blow in three parts: up, a slow threat, and a quick end.
func _wind_up() -> void:
	if attack.animation.is_empty():
		return
	var share := clampf(state_time / maxf(attack.warning, 0.01), 0.0, 1.0)
	var wanted := (attack.clip_start + (attack.clip_strike - attack.clip_start) * wind_up_share(share)) / FRAME_RATE
	# The pace is set rather than the place, so that the blend from the last clip goes on.
	_clips.speed_scale = clampf((wanted - _clips.current_animation_position) / _behind, 0.0, 8.0)


## How far the clip is on its way to the blow, for a share of the warning.
static func wind_up_share(share: float) -> float:
	if share < RAISE_TIME:
		return RAISED * sin(share / RAISE_TIME * PI * 0.5)
	if share < HOLD_TIME:
		return lerpf(RAISED, HELD, (share - RAISE_TIME) / (HOLD_TIME - RAISE_TIME))
	return lerpf(HELD, 1.0, (share - HOLD_TIME) / (1.0 - HOLD_TIME))


func _begin_blow() -> void:
	if attack.animation.is_empty():
		return
	_clips.seek(attack.clip_strike / FRAME_RATE)
	if data.weapon != null and (attack.shape == EnemyAttack.Shape.FAN or attack.shape == EnemyAttack.Shape.LINE):
		_trail = SlashTrail.new(data.color)
		add_child(_trail)


## The rest of the clip belongs to the recovery, and a hop back has a clip of its own.
func _is_blow_over() -> bool:
	if attack.hop_back > 0.0 and state_time < HOP_TIME * 2.0:
		_play(HOP_CLIP, 0.08)
		return false
	return (
		_clips.current_animation != attack.animation
		or _clips.current_animation_position >= attack.clip_end / FRAME_RATE
	)


func _walk() -> void:
	var ground := Vector2(velocity.x, velocity.z)
	var speed := ground.length()
	var clip := PlayerAnimator.select_animation(speed, false, false)
	var pace := PlayerAnimator.playback_speed(clip, speed)
	if clip == &"Idle":
		clip = data.idle_clip if is_engaged() or state == State.NOTICING else &"Idle"
	elif clip == &"Jog_Fwd":
		clip = data.run_clip
	_play(clip, 0.2)
	var is_backwards := speed > PlayerAnimator.IDLE_LIMIT and ground.dot(Vector2(_aim.x, _aim.z)) < -0.2 * speed
	_clips.speed_scale = -pace if is_backwards else pace


func _play(clip: StringName, blend: float) -> void:
	if _clips.current_animation != clip:
		_clips.play(clip, blend)


## Where the body turns: to its aim, and in part to the side it walks to.
func _heading() -> float:
	var turn := atan2(_aim.x, _aim.z)
	var level := Vector3(velocity.x, 0.0, velocity.z)
	if state != State.CIRCLING or level.length() < 0.4:
		return turn
	return turn + clampf(_aim.signed_angle_to(level, Vector3.UP), -SIDE_TURN, SIDE_TURN)


func _express(face: StringName) -> void:
	if _face != null:
		_face.show_expression(face)


func _draw_trail(delta: float) -> void:
	var held := _hand.global_transform.orthonormalized()
	_trail.add_blade(held * Vector3(0.0, BLADE.x, 0.0), held * Vector3(0.0, BLADE.y, 0.0))
	_trail.advance(delta)


func _drop_trail() -> void:
	if is_instance_valid(_trail):
		_trail.close()
	_trail = null


func _glow_when_hurt() -> void:
	var is_glowing := hurt_glow > 0.35
	if is_glowing == _was_glowing:
		return
	_was_glowing = is_glowing
	if _glow == null:
		_glow = StandardMaterial3D.new()
		_glow.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_glow.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_glow.albedo_color = Color(1.0, 1.0, 1.0, 0.55)
	for part in _meshes:
		part.material_overlay = _glow if is_glowing else null


func _mind_distance() -> void:
	var camera := get_viewport().get_camera_3d()
	var distance := camera.global_position.distance_to(global_position) if camera != null else 0.0
	_is_near = distance < SMOOTH_RANGE
	var moves := distance < CLOTH_RANGE and _seen.is_on_screen()
	for part in _cloth:
		part.active = moves
	if _face != null:
		_face.set_process(moves)
