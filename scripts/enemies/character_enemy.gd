class_name CharacterEnemy
extends Enemy
## An enemy that wears one of the characters. It plays their clips from its state, so that a
## blow of the clip lands when the blow of the attack does, and shows a weapon in the hand.
## Hair, coat, and clips cost more than the fight itself, so they rest where nobody looks.

const FRAME_RATE := EnemyWeaponAttack.FRAME_RATE
## A fall on the back, one on the front, and one of a body that is thrown off its feet.
const DEATH_CLIP := &"Death"
const DEATH_FRONT_CLIP := &"Death_Front"
const DEATH_THROWN_CLIP := &"Knockdown"
## States in which a body that stands holds its weapon ready, beside every state of a fight. They go
## by name, so that a state may be missing.
const READY_STATES: Array[StringName] = [&"NOTICING", &"SEARCHING", &"ALARMED", &"TAKING_COVER", &"FLANKING"]
## What a standing body shows for each gesture that its mind asks for. "guard" is not among them,
## since whoever waits for its turn stands in its weapon's stance anyway.
const GESTURES: Dictionary[StringName, StringName] = {
	&"look_about": &"Wait_Look", &"stretch": &"arms/Stretch", &"chat": &"arms/Chat",
	&"call": &"arms/Call", &"duck": &"Crouch_Idle", &"shrink": &"arms/Shrink", &"taunt": &"arms/Taunt",
}
const STATE_GESTURES: Dictionary[StringName, StringName] = {&"TAUNTING": &"taunt"}
## These keep the weapon in its stance while the body does something else.
const READY_GESTURES: Array[StringName] = [&"duck"]
## The arms finish these while the legs already run.
const RUNNING_CLIPS: Array[StringName] = [&"arms/Call", &"arms/Shrink"]
## Whoever has a name mocks in a manner of their own.
const TAUNTS: Dictionary[StringName, StringName] = {
	&"sovra": &"arms/Taunt_Dismiss", &"thorn": &"arms/Taunt_Dismiss", &"vesk": &"arms/Taunt_Laugh", &"noct": &"arms/Taunt_Laugh",
	&"wisp": &"arms/Taunt_Laugh", &"cinder": &"arms/Taunt_Laugh", &"rook": &"arms/Stretch",
}
const GESTURE_PACE := Vector2(0.8, 1.5)
const OPEN_CLIP := &"arms/Dazed"
const HOP_CLIP := &"Dodge_Back"
## The weapon is up after this share of the wait before the blow; then the pose is held.
const RAISE_SHARE := 0.6
## Cloth and hair move up to this distance, and only on the nearest few: one body's cost
## about as much as twenty troopers. Farther on the clips also skip frames.
const CLOTH_RANGE := 14.0
const CLOTH_BODIES := 2
const SMOOTH_RANGE := 24.0
const FAR_STEP := 1.0 / 20.0
const LOOK_INTERVAL := 0.25
## A walk to the side turns the body this much towards it.
const SIDE_TURN := deg_to_rad(50.0)
const FLAME_GAP := 0.05
## Steps are heard this near to the camera.
const STEP_RANGE := 18.0
const STEP_PITCH := 0.87
const STEP_LEVEL := -2.0
const DRUM_STEP := deg_to_rad(60.0)
## A thrown weapon comes back from this far, turning this often in a second.
const RETURN_FROM := 7.0
const RETURN_SPIN := 5.0

static var _glow: StandardMaterial3D

var _look := Node3D.new()
var _model: Node3D
var _clips: AnimationPlayer
var _face: FaceLife
var _inertia := PoseInertia.new()
var _body_motion := BodyMotion.new()
## Keeps the arms on the weapon in clips that were made without one.
var _arms := PoseOverlay.new()
var _cloth: Array[SkeletonModifier3D] = []
var _meshes: Array[MeshInstance3D] = []
## One for each hand that holds something, right first.
var _hands: Array[BoneAttachment3D] = []
var _trails: Array[SlashTrail] = []
## Parts of a weapon that a shot moves: the bolt that leaves it, and the drum that turns.
var _bolt: Node3D
var _drum: Node3D
var _drum_turn: float = 0.0
var _flame_left: float = 0.0
var _seen := VisibleOnScreenNotifier3D.new()
var _is_near: bool = true
var _is_close: bool = true
var _travelled: float = 0.0
var _look_left: float = 0.0
## Time that the clips have still to catch up with.
var _behind: float = 0.0
var _was_glowing: bool = false
## The last blow taken, which decides how the body reacts.
var _blow_taken: CombatHit
## Where the body looks as it falls.
var _fall_heading: float = 0.0
var _gesture_clip: StringName
var _gesture_clip_left: float = 0.0
var _keeps_arms: bool = false
var _has_shown_gesture: bool = false
## The way back to the guard after its own blow was shown.
var _has_rested: bool = false
## A blow that the shield took is shown until this has run out.
var _block_left: float = 0.0
## The weapon on its way back to the hand, and where that began.
var _returning: Node3D
var _returns_from: Vector3


func _ready() -> void:
	super()
	if data == null or data.model_path.is_empty() or not ResourceLoader.exists(data.model_path):
		return
	_look.name = "Look"
	add_child(_look)
	_wear()
	_look_left = randf() * LOOK_INTERVAL
	state_changed.connect(_show)
	cut_began.connect(_on_cut)
	landed.connect(_on_landed)
	struck.connect(_on_struck)
	if has_signal(&"gestured"):
		connect(&"gestured", _on_gestured)


func _on_struck(hit: CombatHit, _amount: float, _answer: Answer) -> void:
	_blow_taken = hit
	if was_shielded() and _model != null and data.weapon != null and state not in [State.STAGGERED, State.OPEN, State.DEAD]:
		_change(data.weapon.block_clip, 0.04)
		_clips.seek(0.0)
		_block_left = _clips.current_animation_length
	_body_motion.strike(hit.knockback if hit.knockback.length() > 0.05 else hit.sweep, 6.0 + 3.0 * hit.impact)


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
	EnemyWeapon.teach(_clips)
	if data.weapon != null:
		_hands = data.weapon.hold(skeleton)
		_bolt = _hands[0].find_child("bolt_*", true, false) as Node3D
		_drum = _hands[0].find_child("drum_*", true, false) as Node3D
	skeleton.add_child(_inertia)
	skeleton.move_child(_inertia, 0)
	_inertia.setup(_clips)
	_body_motion.body = self
	skeleton.add_child(_body_motion)
	skeleton.move_child(_body_motion, 1)
	_arms.active = false
	skeleton.add_child(_arms)
	skeleton.move_child(_arms, 1)
	_seen.aabb = AABB(Vector3(-1.5, 0.0, -1.5), Vector3(3.0, 2.4, 3.0))
	add_child(_seen)


func start(place: Vector3, facing: Vector3 = Vector3.FORWARD) -> void:
	super(place, facing)
	if _model == null:
		return
	_look.position = Vector3.ZERO
	_look.rotation.y = _heading()
	_end_gesture()
	_arms.active = false
	_drop_trails()
	_show_weapon()
	_express(&"")
	_end_return()
	_block_left = 0.0
	_inertia.cut()
	_body_motion.reset()
	_clips.play(&"Idle")
	# A row of soldiers must not breathe as one.
	_clips.seek(randf() * _clips.current_animation_length, true)


func _exit_tree() -> void:
	super()
	_drop_trails()


func muzzle() -> Vector3:
	# Out of view the hands do not follow the clip.
	if _hands.is_empty() or not data.weapon.is_gun() or not _seen.is_on_screen():
		return super()
	return _hands[0].global_transform * data.weapon.muzzle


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
	_hear_steps(delta)
	_body_motion.velocity = velocity
	_body_motion.is_grounded = _is_close and is_on_floor() and state != State.DEAD
	_body_motion.freedom = 0.0 if state in [State.WARNING, State.STRIKING, State.RECOVERING, State.STAGGERED, State.OPEN, State.DEAD] else 1.0
	_body_motion.is_walking = false
	_look.rotation.y = lerp_angle(_look.rotation.y, _heading(), 1.0 - exp(-12.0 * delta))
	_behind += delta
	# Out of view the clips wait, and catch up in one step when somebody looks again.
	if _behind <= 0.0 or not _seen.is_on_screen() or (not _is_near and _behind < FAR_STEP):
		return
	match state:
		State.WARNING:
			_wind_up()
		State.STRIKING when attack.is_help():
			_wind_up()
		State.STRIKING:
			_clips.speed_scale = 1.0
		State.DEAD:
			_clips.speed_scale = 1.0
			# A body that is thrown goes as far as its clip does.
			_look.position = Basis(Vector3.UP, _look.rotation.y) * ClipSampler.travel_at(_clips.get_animation(_clips.current_animation), _clips.current_animation_position) if _clips.is_playing() else _look.position
		State.STAGGERED:
			# A light flinch fills the stagger; a heavy one runs on into the next walk.
			var is_heavy := _clips.current_animation.begins_with(HitReaction.HEAVY)
			_clips.speed_scale = _clips.current_animation_length / data.stagger_time if _clips.is_playing() and not is_heavy else 1.2
		State.RECOVERING when _is_gesturing():
			_gesture_clip_left -= _behind
		State.RECOVERING:
			_clips.speed_scale = 1.0
			if not _is_catching() and _is_blow_over() and not _is_resting():
				_walk()
		State.OPEN:
			_play(OPEN_CLIP if data.weapon == null or data.weapon.dazed_clip.is_empty() else data.weapon.dazed_clip, 0.2)
			_clips.speed_scale = 1.0
		_ when _block_left > 0.0:
			_block_left -= _behind
			_clips.speed_scale = 1.0
		_ when _is_state(&"DODGING"):
			_play(_hop_clip(velocity), 0.08)
			_clips.speed_scale = 1.0
		_ when _is_gesturing():
			_gesture_clip_left -= _behind
		_:
			_walk()
	_clips.advance(_behind)
	if not _trails.is_empty():
		_draw_trails(_behind)
	if state == State.STRIKING:
		_breathe(_behind)
	if _drum != null:
		_drum.rotation.y = lerp_angle(_drum.rotation.y, _drum_turn, 1.0 - exp(-18.0 * _behind))
	_behind = 0.0


## Begins the clip of a new state.
func _show(next: State) -> void:
	if _model == null:
		return
	_drop_trails()
	_behind = 0.0
	_has_rested = false
	_end_gesture()
	var own_gesture: StringName = STATE_GESTURES.get(State.find_key(next), &"")
	if not own_gesture.is_empty():
		_on_gestured(own_gesture, 0.0)
	if next in [State.WARNING, State.STAGGERED, State.OPEN, State.DEAD]:
		_block_left = 0.0
	if next != State.STRIKING and next != State.RECOVERING:
		_end_return()
		_show_weapon()
	match next:
		State.WARNING:
			var swing := data.swing_of(attack)
			if swing != null:
				_sound(data.weapon.ready_sound, Damageable.middle_of(self))
				_change(swing.clip, 0.12)
				_clips.seek(swing.start_frame / FRAME_RATE)
		State.STRIKING:
			_begin_blow()
		State.STAGGERED:
			_change(HitReaction.of_hit(_blow_taken, _aim) if _blow_taken != null else HitReaction.LIGHT, 0.05)
			_clips.seek(0.0)
		State.DEAD:
			_change(_fall(), 0.1)
			_clips.seek(0.0)
		State.NOTICING, State.CHASING:
			_express(data.expression)
		State.RETURNING:
			_express(&"")


## Which fall fits the last blow. The body turns so that it falls the way it was struck.
func _fall() -> StringName:
	_fall_heading = _heading()
	if _blow_taken == null:
		return DEATH_CLIP
	var push := HitReaction.push_of(_blow_taken)
	if Vector2(push.x, push.z).length() < 0.01:
		return DEATH_CLIP
	var is_from_behind := HitReaction.clip_for(push, _aim, false) == &"Hit_Back"
	_fall_heading = atan2(push.x, push.z) if is_from_behind else atan2(-push.x, -push.z)
	return DEATH_FRONT_CLIP if is_from_behind else DEATH_THROWN_CLIP if _blow_taken.impact > 1 else DEATH_CLIP


func _is_state(wanted: StringName) -> bool:
	return State.find_key(state) == wanted


func _hop_clip(way: Vector3) -> StringName:
	var side := way.dot(Vector3(_aim.z, 0.0, -_aim.x))
	if absf(side) <= absf(way.dot(_aim)):
		return HOP_CLIP if way.dot(_aim) <= 0.0 else &"Dodge"
	return &"Dodge_Left" if side > 0.0 else &"Dodge_Right"


## Shows what the mind asks of a body that stands. An empty name ends it; one without a clip is not shown.
func _on_gestured(gesture: StringName, seconds: float) -> void:
	_end_gesture()
	var clip: StringName = TAUNTS.get(data.id, GESTURES[gesture]) if gesture == &"taunt" else GESTURES.get(gesture, &"")
	if gesture == &"reload" and data.weapon != null:
		clip = data.weapon.reload_clip
	if _model == null or clip.is_empty() or not _clips.has_animation(clip):
		return
	_gesture_clip = clip
	var animation := _clips.get_animation(clip)
	_gesture_clip_left = seconds if seconds > 0.0 else animation.length
	_has_shown_gesture = false
	# A second weapon or a shield takes the hand that would speak.
	_keeps_arms = data.weapon != null and (gesture in READY_GESTURES or _has_full_hands())
	_arms.time = 0.0
	if _is_standing():
		_begin_gesture()


func _begin_gesture() -> void:
	_has_shown_gesture = true
	var animation := _clips.get_animation(_gesture_clip)
	_change(_gesture_clip, 0.25)
	var is_loop := animation.loop_mode != Animation.LOOP_NONE
	_clips.speed_scale = 1.0 if is_loop else clampf(animation.length / _gesture_clip_left, GESTURE_PACE.x, GESTURE_PACE.y)
	if _keeps_arms:
		_arms.active = true
		_arms.show_clip(_clips.get_animation(data.weapon.idle_clip), PoseOverlay.Part.ARMS, 0.2)


func _is_standing() -> bool:
	return Vector2(velocity.x, velocity.z).length() <= PlayerAnimator.IDLE_LIMIT


## Two weapons, or one and a shield.
func _has_full_hands() -> bool:
	return data.weapon != null and data.weapon.hands in [EnemyWeapon.Hands.PAIR, EnemyWeapon.Hands.SHIELD]


## Whether the whole body shows a gesture. One that is asked for in the last steps of a run waits
## until the body stands. A step, the end of its time, or the end of its clip ends it.
func _is_gesturing() -> bool:
	if _gesture_clip.is_empty():
		return false
	var is_running_on := _gesture_clip in RUNNING_CLIPS and not _has_full_hands()
	if _gesture_clip_left > 0.0 and not _is_standing() and (is_running_on or not _has_shown_gesture):
		if is_running_on:
			_arms.active = true
			_arms.show_clip(_clips.get_animation(_gesture_clip), PoseOverlay.Part.ARMS, 0.15)
			_arms.time += _behind
		_gesture_clip_left -= _behind
		return false
	if _gesture_clip_left > 0.0 and _is_standing():
		if not _has_shown_gesture:
			_begin_gesture()
		if _clips.is_playing() and _clips.current_animation == _gesture_clip:
			if is_running_on:
				_arms.time = _clips.current_animation_position
			return true
	_end_gesture()
	return false


func _end_gesture() -> void:
	_gesture_clip = &""
	_arms.hide_clip(0.2)


func _wind_up() -> void:
	var swing := data.swing_of(attack)
	if swing == null:
		return
	var time := state_time if state == State.WARNING else attack.warning
	var wanted := frame_at(swing, time, attack.warning, attack.is_help()) / FRAME_RATE
	# The blend from the last clip needs time to pass even while a pose is held, so the clip
	# goes back by the step that it is about to take.
	_clips.speed_scale = 1.0
	_clips.seek(maxf(wanted - _behind, 0.0))


## The frame to show in a warning: up to the pose, wait there, and strike so that the first
## cut begins exactly when the warning ends. An order stays in the pose.
static func frame_at(swing: EnemyWeaponAttack, time: float, warning: float, is_order: bool = false) -> float:
	var strike := swing.cuts[0].x + (time - warning) * FRAME_RATE
	var room := warning - (swing.cuts[0].x - swing.hold_frame) / FRAME_RATE
	var raise := maxf((swing.hold_frame - swing.start_frame) / FRAME_RATE, room * RAISE_SHARE)
	var pose := lerpf(swing.start_frame, swing.hold_frame, sin(clampf(time / raise, 0.0, 1.0) * PI * 0.5)) if raise > 0.0 else swing.hold_frame
	return pose if is_order else clampf(maxf(pose, strike), swing.start_frame, swing.end_frame)


func _begin_blow() -> void:
	var swing := data.swing_of(attack)
	if swing == null or attack.is_help():
		return
	_clips.seek(swing.cuts[0].x / FRAME_RATE)
	_flame_left = 0.0
	if not swing.is_contact or not _seen.is_on_screen():
		return
	var weapon := data.weapon
	for index in range(_hands.size()):
		if weapon.hands == EnemyWeapon.Hands.SHIELD and (index == 1) != swing.is_left:
			continue
		var trail := SlashTrail.new(data.tone())
		trail.set_meta(&"hand", index)
		_trails.append(trail)
		add_child(trail)


func _on_cut(blow: EnemyAttack, _count: int) -> void:
	var swing := data.swing_of(blow) if _model != null else null
	if swing == null:
		return
	_sound(data.weapon.swing_sound if swing.is_contact else swing.strike_sound, muzzle())
	if blow.shape != EnemyAttack.Shape.SHOT:
		_sound(swing.blast_sound, _spot if blow.shape == EnemyAttack.Shape.SPOT else global_position + _aim * minf(blow.reach, 1.5))
	if swing.empties_hand:
		_hands[0].visible = false
	if data.weapon.is_gun() and _seen.is_on_screen():
		HitEffects.shot(CombatEffects.of(self), muzzle(), muzzle() + _aim * 1.5, data.tone(), 1)
	if swing.is_contact and blow.shape == EnemyAttack.Shape.LINE and _seen.is_on_screen():
		EnemyEffects.thrust(CombatEffects.of(self), muzzle(), _aim, blow.reach, data.tone(), blow.impact > 1)
	if _bolt != null:
		_bolt.visible = false
	_drum_turn += DRUM_STEP


func _on_landed(blow: EnemyAttack) -> void:
	var swing := data.swing_of(blow) if _model != null else null
	if swing != null and swing.is_contact:
		_sound(swing.strike_sound, director.player.global_position + Vector3.UP)


func _sound(sound: StringName, place: Vector3) -> void:
	if not sound.is_empty():
		CombatEffects.of(self).play_sound(sound, place, 0.0, SoundBank.Rank.ENEMY)


## The ground under a heavier foot than the player's, and what the body wears.
func _hear_steps(delta: float) -> void:
	var speed := Vector2(velocity.x, velocity.z).length()
	if not _is_close or speed < StepDust.SHUFFLE_SPEED or mover.hover > 0.0 or state == State.DEAD or data.sound_for(&"step").is_empty():
		_travelled = 0.0
		return
	_travelled += speed * delta
	if _travelled < (StepDust.WALK_STRIDE if speed < StepDust.RUN_SPEED else StepDust.RUN_STRIDE):
		return
	_travelled = 0.0
	var level := STEP_LEVEL if speed > StepDust.RUN_SPEED else STEP_LEVEL + StepDust.WALK_LEVEL
	var effects := CombatEffects.of(self)
	if effects.play_sound(data.sound_for(&"step"), global_position, level, SoundBank.Rank.STEP) == null:
		return
	var ground := GroundKind.below(self, global_position + Vector3.UP * 0.4, 0.9)
	if ground.is_empty():
		return
	var kind := GroundKind.of_surface(get_tree(), ground["collider"], ground["position"])
	var is_wet := GroundKind.is_under_water(get_tree(), ground["position"])
	effects.play_sound(&"step_water" if is_wet else StepDust.STEP_SOUNDS[kind], global_position, level, SoundBank.Rank.STEP, STEP_PITCH)


## A thrown weapon or a shot bolt is back in its place.
func _show_weapon() -> void:
	if not _hands.is_empty():
		_hands[0].visible = true
	if _bolt != null:
		_bolt.visible = true


## Fire and wind fill the place that they strike.
func _breathe(delta: float) -> void:
	var swing := data.swing_of(attack)
	var is_blown := attack.shape == EnemyAttack.Shape.FAN or attack.shape == EnemyAttack.Shape.LINE
	if swing == null or swing.is_contact or not is_blown:
		return
	_flame_left -= delta
	if _flame_left > 0.0:
		return
	_flame_left = FLAME_GAP
	var from := muzzle()
	var side := randf_range(-0.5, 0.5)
	var effects := CombatEffects.of(self)
	if attack.shape == EnemyAttack.Shape.FAN:
		var along := _aim.rotated(Vector3.UP, side * deg_to_rad(attack.angle))
		EnemyEffects.breath(effects, from, along, attack.reach, deg_to_rad(attack.angle * 0.12), data.tone())
	else:
		var beside := _aim.cross(Vector3.UP) * side * attack.width
		EnemyEffects.gust(effects, from + beside, _aim, attack.reach, data.tone())


## The rest of the clip belongs to the recovery, and a hop back has a clip of its own.
func _is_blow_over() -> bool:
	if attack.hop_back > 0.0 and state_time < HOP_TIME * 2.0:
		_play(_hop_clip(-_aim), 0.08)
		return false
	var swing := data.swing_of(attack)
	return swing == null or _clips.current_animation != swing.clip or _clips.current_animation_position >= swing.end_frame / FRAME_RATE


## A thrown weapon comes back while the recovery ends, and the hand meets it.
func _is_catching() -> bool:
	var swing := data.swing_of(attack)
	if swing == null or not swing.empties_hand:
		return false
	var time := state_time - (attack.recovery - _clips.get_animation(swing.catch_clip).length)
	if time < 0.0:
		return false
	if _clips.current_animation != swing.catch_clip:
		_change(swing.catch_clip, 0.12)
		_clips.seek(clampf(time, 0.0, 0.1))
		_returns_from = global_position + _aim * RETURN_FROM + Vector3.UP * 1.6
		_returning = data.weapon.model.instantiate() as Node3D
		_returning.top_level = true
		add_child(_returning)
		EnemyWeapon.dress(_returning)
	if _returning != null:
		var share := _clips.current_animation_position * FRAME_RATE / swing.catch_frame
		if share >= 1.0:
			_end_return()
			_show_weapon()
			_sound(data.weapon.ready_sound, muzzle())
		else:
			var held := (_hands[0].get_child(0) as Node3D).global_transform
			_returning.global_position = _returns_from.lerp(held.origin, share) + Vector3.RIGHT.rotated(Vector3.UP, _look.rotation.y) * sin(share * PI)
			_returning.global_basis = Basis(Vector3.UP, share * swing.catch_frame / FRAME_RATE * RETURN_SPIN * TAU) * Basis(Vector3.FORWARD, PI * 0.5)
	return true


func _end_return() -> void:
	if _returning != null:
		_returning.queue_free()
		_returning = null


## From the end of a blow back to the guard, unless the body is already walking.
func _is_resting() -> bool:
	var swing := data.swing_of(attack)
	if swing == null or swing.rest_clip.is_empty() or Vector2(velocity.x, velocity.z).length() > PlayerAnimator.IDLE_LIMIT:
		return false
	if not _has_rested:
		_has_rested = true
		_change(swing.rest_clip, 0.1)
	return _clips.current_animation == swing.rest_clip


func _walk() -> void:
	var ground := Vector2(velocity.x, velocity.z)
	var speed := ground.length()
	var clip := PlayerAnimator.select_animation(speed, false, false)
	var pace := PlayerAnimator.playback_speed(clip, speed)
	if clip == &"Idle":
		# In an arm that hangs a shield would lie flat through the waist, so it is never lowered.
		if data.weapon != null and (is_engaged() or StringName(State.find_key(state)) in READY_STATES or data.weapon.hands == EnemyWeapon.Hands.SHIELD):
			clip = data.weapon.idle_clip
	elif clip == &"Jog_Fwd" and data.weapon != null:
		clip = data.weapon.run_clip
	elif clip == &"Walk" and data.weapon != null and not data.weapon.walk_clip.is_empty():
		clip = data.weapon.walk_clip
	_play(clip, 0.2)
	if speed > PlayerAnimator.IDLE_LIMIT:
		_body_motion.set_way(_look.global_basis.z, Vector3(velocity.x, 0.0, velocity.z), true)
	_body_motion.is_walking = _is_gait(clip)
	if _body_motion.is_walking:
		_body_motion.stride = BodyMotion.stride_for(pace, speed >= PlayerAnimator.WALK_LIMIT)
		pace /= _body_motion.stride
	_clips.speed_scale = -pace if _body_motion.is_backing and speed > PlayerAnimator.IDLE_LIMIT else pace


func _play(clip: StringName, blend: float) -> void:
	if _clips.current_animation == clip:
		return
	var before := StringName(_clips.current_animation)
	var phase := _clips.current_animation_position / _clips.current_animation_length if _clips.is_playing() else 0.0
	_change(clip, blend)
	# A gait goes on with the step of the one before it.
	if _is_gait(before) and _is_gait(clip):
		_clips.seek(phase * _clips.current_animation_length)


func _change(clip: StringName, blend: float) -> void:
	_clips.play(clip, 0.0)
	_inertia.begin(blend * PlayerAnimator.BLEND_HALF_LIFE)


func _is_gait(clip: StringName) -> bool:
	return PlayerAnimator.LANDINGS.has(clip) or data.weapon != null and (clip == data.weapon.run_clip or clip == data.weapon.walk_clip)


## Where the body turns: to its aim, and in part to the side it walks to.
func _heading() -> float:
	if state == State.DEAD and _blow_taken != null:
		return _fall_heading
	var turn := atan2(_aim.x, _aim.z)
	var level := Vector3(velocity.x, 0.0, velocity.z)
	if state != State.CIRCLING or level.length() < 0.4:
		return turn
	var side := _aim.signed_angle_to(level, Vector3.UP)
	# Backwards the legs go the other way round, so the body turns to the other side.
	if absf(side) > deg_to_rad(BodyMotion.BACK_FROM):
		side = wrapf(side + PI, -PI, PI)
	return turn + clampf(side, -SIDE_TURN, SIDE_TURN)


func _express(face: StringName) -> void:
	if _face != null:
		_face.show_expression(face)


func _draw_trails(delta: float) -> void:
	for trail in _trails:
		var held := _hands[trail.get_meta(&"hand")]
		var model := held.get_child(0) as Node3D
		trail.add_blade(model.global_transform * data.weapon.edge_from, model.global_transform * data.weapon.edge_to)
		trail.advance(delta)


func _drop_trails() -> void:
	for trail in _trails:
		if is_instance_valid(trail):
			trail.close()
	_trails.clear()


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
	# A scope shows a far body as if it stood near.
	_is_near = distance < SMOOTH_RANGE * (director.zoom if director != null else 1.0)
	_is_close = distance < STEP_RANGE
	var moves := not _cloth.is_empty() and distance < CLOTH_RANGE and _seen.is_on_screen() and _nearer_bodies(camera, distance) < CLOTH_BODIES
	for part in _cloth:
		part.active = moves
	if _face != null:
		_face.set_process(moves)


## How many others with cloth stand nearer to the camera.
func _nearer_bodies(camera: Camera3D, distance: float) -> int:
	if camera == null or director == null:
		return 0
	var count := 0
	for other in director.enemies:
		var body := other as CharacterEnemy
		if body != null and body != self and not body._cloth.is_empty() and body.visible:
			count += 1 if camera.global_position.distance_to(body.global_position) < distance else 0
	return count
