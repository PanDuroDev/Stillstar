class_name StrikeEffects
extends Node
## Stages the player's strong moments: the crescent, the shaken ground, and the camera for
## a heavy blow; copies, wind, and dust for a dodge. It changes nothing in the rules.

const LIME := CombatEffects.LIME
const VIOLET := CombatEffects.VIOLET
## Crescent size against the blade, by AttackData.power.
const SWORD_SIZES: Array[float] = [1.35, 1.9, 3.1]
const GREAT_SIZES: Array[float] = [1.15, 1.55, 2.35]
const IMAGE_GAP := 0.05
const GATHER_GAP := 0.09
const SPRINT_GAP := 0.16
const SPRINT_SPEED := 6.0
const SPRINT_WIDENING := 5.0
const FALL_WIDENING := 12.0
## Metres the view is pushed by a blow, by CombatHit.impact.
const HIT_KICKS: Array[float] = [0.02, 0.035, 0.09]
## Landing slower than this, as after a jump on level ground, only dips the view.
const HARD_LANDING := 9.0
## Slower than this, as down a step, stirs no dust.
const SOFT_LANDING := 3.0

var _body: PlayerController
var _strike: MeleeStrike
var _rig: ThirdPersonCameraRig
var _images: AfterImage
var _image_left: float = 0.0
var _dash_left: float = 0.0
var _dash_color: Color
var _gather_left: float = 0.0
var _sprint_left: float = 0.0


func setup(
	body: PlayerController, strike: MeleeStrike, rig: ThirdPersonCameraRig, skeleton: Skeleton3D
) -> void:
	_body = body
	_strike = strike
	_rig = rig
	_images = AfterImage.new(skeleton)
	add_child(_images)
	strike.cut_began.connect(_show_cut)
	strike.slammed.connect(_show_slam)
	body.landed.connect(_show_landing)


	_warm_up.call_deferred()


## Draws each effect once, too small to see, while the world opens. Without this the first
## strong blow would wait for its shaders.
func _warm_up() -> void:
	for _frame in range(2):
		await get_tree().process_frame
	if not is_inside_tree():
		return
	var effects := _effects()
	var view := _rig.motion.steady_transform()
	var place := view.origin - view.basis.z * 1.5
	var size := 0.01
	effects.ground_shock(place, Vector3.UP, size, 0.2)
	effects.pillar(place, size, size, LIME, 0.2)
	effects.light(place, LIME, 0.01, 0.1, 0.2)
	GroundDust.of(self).warm_up(place)
	StoneBreaker.of(self).warm_up(place)
	TreeFeller.of(self).warm_up(place)
	effects.spray_sparks(place, Vector3.UP, size, 1, LIME, size)
	effects.scatter_tiles(place, Vector3.UP, 1, LIME)
	for kind: CombatEffects.Paint in CombatEffects.Paint.values():
		effects.paint(kind, place, LIME, size, 0.2)
	effects.screen(0.001, 0.0, 0.2)
	var line := PackedVector3Array()
	for step in range(5):
		line.append(place + view.basis.x * step * size)
	var tips := PackedVector3Array()
	for point in line:
		tips.append(point + view.basis.y * size)
	_add_arc(SwingArc.new(line, tips, 1.0, LIME, VIOLET, 0.05, 0.2))
	_images.leave(Color.WHITE, 0.05)


func _effects() -> CombatEffects:
	return CombatEffects.of(self)


static func size_of(attack: AttackData, weapon: WeaponData, charge: float) -> float:
	var sizes := GREAT_SIZES if weapon.blade_end > 1.0 else SWORD_SIZES
	return sizes[attack.power] * lerpf(1.0, 1.35, charge)


func _show_cut(cut: int) -> void:
	var attack := _strike.attack
	var path := _strike.cut_path(cut)
	var grips: PackedVector3Array = path[0]
	var tips: PackedVector3Array = path[1]
	var size := size_of(attack, _strike.weapon, _strike.charge)
	var seconds := (attack.cuts[cut].y - attack.cuts[cut].x) / MeleeStrike.FRAME_RATE / attack.speed
	var fade := 0.24 + attack.power * 0.1 + _strike.charge * 0.1
	var is_great := _strike.weapon.blade_end > 1.0
	# The sword draws thin crossed crescents, the greatsword one heavy one with an echo.
	_add_arc(SwingArc.new(grips, tips, size, LIME, VIOLET, seconds, fade, 0.0, 3))
	if attack.power <= 0:
		return
	_add_arc(SwingArc.new(grips, tips, size * 1.18, VIOLET, VIOLET.darkened(0.3), seconds, fade * 0.8, 0.035, 1))
	if attack.power > 1 or _strike.charge > 0.9:
		var echo := size * (0.72 if is_great else 0.6)
		_add_arc(SwingArc.new(grips, tips, echo, LIME.lightened(0.55), VIOLET, seconds, fade * 1.25, 0.07, 2))
	# A swing only draws the view in. Shaking is kept for the moment something is struck.
	_rig.motion.punch(2.0 + attack.power * 2.0 + _strike.charge * 2.0)
	if attack.power > 1 or _strike.charge > 0.9:
		_effects().screen(0.9, 0.0, 0.3)
	else:
		_effects().screen(0.45, 0.0, 0.18)


func _add_arc(arc: SwingArc) -> void:
	arc.is_held = _strike.is_stopped
	_effects().add_child(arc)
	arc.global_transform = Transform3D.IDENTITY


## The blade meets the ground: cracks, dust, stones, light, and for the greatest a pillar.
func _show_slam(point: Vector3, power: float) -> void:
	var effects := _effects()
	var ground := GroundKind.below(_body, point + Vector3.UP * 1.5, 5.0)
	if ground.is_empty():
		return
	var middle: Vector3 = ground["position"]
	var normal: Vector3 = ground["normal"]
	var size := lerpf(2.6, 5.2, clampf(power, 0.0, 1.0))
	effects.ground_shock(middle, normal, size, 0.55 + power * 0.35)
	GroundDust.of(self).stir(ground["collider"], middle, normal, normal, size * 0.55, roundi(9 + power * 10))
	effects.spray_sparks(middle + normal * 0.3, normal, size * 1.4, roundi(12 + power * 20), LIME)
	effects.light(middle + normal * 0.8, LIME, 3.0 + power * 5.0, size * 2.2, 0.28)
	if power > 0.45:
		effects.pillar(middle, size * 0.34, 1.6 + power * 3.2, LIME, 0.45)
		effects.pillar(middle, size * 0.5, 0.9 + power * 1.8, VIOLET, 0.55)
	_rig.motion.shake_from(middle, _body.global_position, 0.5 + power * 0.5)
	_rig.motion.kick(Vector3.DOWN, 0.06 + power * 0.14)
	_rig.motion.punch(3.0 + power * 6.0)
	if power > 0.8:
		effects.screen(1.0, 0.85, 0.32)
	effects.play_sound(&"slam", middle, lerpf(-6.0, 0.0, power), SoundBank.Rank.PLAYER)


## What a landed blow does to the view, and what a strong one adds to the common star and ring.
func show_hit(hit: CombatHit, attack: AttackData, charge: float) -> void:
	_rig.motion.shake(attack.shake + charge * 0.25)
	_rig.motion.kick(hit.sweep, HIT_KICKS[clampi(hit.impact, 0, 2)] * (1.0 + charge * 0.5))
	if attack.power <= 0:
		return
	var effects := _effects()
	var reach := 1.4 + attack.power * 1.1 + charge
	# Two long cuts through the target, along the blow and across it.
	var side := hit.sweep.cross(Vector3.UP).normalized() if absf(hit.sweep.y) < 0.95 else Vector3.RIGHT
	for tilt: float in ([0.0, 1.1] if attack.power > 1 else [0.0]):
		var way := hit.sweep.rotated(side.cross(hit.sweep).normalized(), tilt).normalized()
		effects.cut_mark(hit.point, way, LIME, reach * 3.0, 0.3)
	effects.paint(CombatEffects.Paint.RING, hit.point, LIME, 3.4 + attack.power * 1.8, 0.38)
	effects.spray_sparks(hit.point, hit.sweep, 3.0 + attack.power * 2.5, 10 + attack.power * 12, LIME)
	effects.light(hit.point, LIME, 2.0 + attack.power * 1.5, 6.0, 0.18)
	if attack.power > 1 or charge > 0.9:
		effects.screen(1.0, 0.85, 0.28)


## A stone gives way under the blow: a push for every hit, and a tremor when it breaks.
func show_stone(point: Vector3, sweep: Vector3, damage: float, has_shattered: bool) -> void:
	_rig.motion.kick(sweep, 0.02 + clampf(damage / 100.0, 0.0, 1.0) * 0.05)
	if has_shattered:
		_rig.motion.shake_from(point, _body.global_position, 0.45)


## A gun pushes straight back. It never shakes the view, or nobody could hold an aim;
## the climb of the muzzle is add_recoil's part.
## The path of a sniper's shot: a bright core in a violet sheath, with rings left along it.
## Seen through the scope it starts further out, or it would fill the glass.
func show_lance(from: Vector3, to: Vector3, color: Color, is_scoped: bool) -> void:
	var effects := _effects()
	var way := from.direction_to(to)
	var length := from.distance_to(to)
	var start := from + way * minf(6.0 if is_scoped else 0.0, length * 0.5)
	effects.streak(start, to, VIOLET, 0.22 if not is_scoped else 0.1, 0.32)
	effects.streak(start, to, color, 0.09 if not is_scoped else 0.05, 0.2)
	effects.flash(CombatEffects.Shape.STAR, to, color, 0.4, 1.8, 0.14)
	if is_scoped:
		return
	for ring in range(3):
		var place := 0.5 + ring * 1.3
		if place < length:
			effects.flash(CombatEffects.Shape.RING, from + way * place, VIOLET, 0.2, 1.1 - ring * 0.25, 0.22 + ring * 0.05)


func show_shot(direction: Vector3, weapon: WeaponData) -> void:
	if weapon.has_scope():
		_rig.motion.kick(-direction, 0.12)
		_rig.motion.shake(0.45)
		_rig.motion.punch(-3.0)
		return
	_rig.motion.kick(-direction, 0.018 if weapon.is_automatic else 0.05)
	_rig.motion.punch(-0.5 if weapon.is_automatic else -1.4)


## The player is thrown the way the blow went, and harder the more it took.
func show_hurt(hit: CombatHit, share: float) -> void:
	var weight := clampf(share * 3.0, 0.0, 1.0)
	_rig.motion.shake(lerpf(0.45, 0.85, weight))
	_rig.motion.kick(hit.sweep, lerpf(0.07, 0.18, weight))
	_effects().screen(0.35 + weight * 0.4, 0.0, 0.2)


func show_parry(point: Vector3) -> void:
	_rig.motion.shake(0.55)
	_rig.motion.kick(point.direction_to(_body.global_position + Vector3.UP), 0.1)
	_rig.motion.punch(7.0)


## Time slows, so the view closes in calmly instead of shaking.
func show_perfect_dodge() -> void:
	_rig.motion.punch(9.0)


## The view dips with the knees; only a real fall shakes it. A falling attack has its own.
func _show_landing(speed: float) -> void:
	if _strike.is_active() and _strike.attack.fall_frame >= 0.0:
		return
	_rig.motion.kick(Vector3.DOWN, clampf((speed - 3.0) * 0.012, 0.0, 0.2))
	var hardness := clampf((speed - HARD_LANDING) / 14.0, 0.0, 1.0)
	if speed > SOFT_LANDING:
		var cloud := 0.45 + clampf((speed - SOFT_LANDING) / 14.0, 0.0, 1.0)
		GroundDust.of(self).stir_below(
			_body.global_position + Vector3.UP * 0.4, Vector3.UP, cloud, roundi(3.0 + cloud * 9.0)
		)
	if hardness > 0.0:
		_rig.motion.shake(0.35 + hardness * 0.5)


func start_dash(direction: Vector3, color: Color, seconds: float) -> void:
	_dash_left = seconds
	_dash_color = color
	_image_left = 0.0
	var effects := _effects()
	var middle := _body.global_position + Vector3.UP * 0.95
	effects.flash(CombatEffects.Shape.RING, middle, color, 0.4, 2.6, 0.24)
	effects.flash(CombatEffects.Shape.STAR, middle, Color.WHITE, 0.4, 1.5, 0.1)
	for _index in range(12):
		var side := Vector3(randf_range(-0.9, 0.9), randf_range(-0.8, 0.9), randf_range(-0.9, 0.9))
		var start := middle + side - direction * randf_range(0.6, 1.8)
		var tone := Color.WHITE if randf() < 0.4 else (LIME if randf() < 0.5 else VIOLET)
		effects.streak(start, start + direction * randf_range(2.2, 4.5), tone, 0.07, randf_range(0.18, 0.34))
	GroundDust.of(self).stir_below(middle, (Vector3.UP - direction).normalized(), 1.0, 10)
	_rig.motion.punch(-7.0)
	_rig.motion.kick(-direction, 0.07)
	effects.screen(0.55, 0.0, 0.25)


func stop_dash() -> void:
	_dash_left = 0.0


func _physics_process(delta: float) -> void:
	if _body == null:
		return
	if _dash_left > 0.0:
		_dash_left -= delta
		_image_left -= delta
		if _image_left <= 0.0:
			_image_left = IMAGE_GAP
			_images.leave(_dash_color if _images._next % 2 == 0 else LIME, 0.4)
	if _strike.is_active() and _strike.attack.fall_frame >= 0.0 and not _body.is_on_floor():
		_rig.motion.widen(FALL_WIDENING)
	_show_charge(delta)
	_show_sprint(delta)


## Light runs into the blade while a heavy blow is held back.
func _show_charge(delta: float) -> void:
	if not _strike.is_charging():
		return
	_rig.motion.rumble(0.12 + _strike.charge * 0.2)
	_gather_left -= delta
	if _gather_left > 0.0:
		return
	_gather_left = GATHER_GAP
	var middle := _strike.blade_middle()
	var effects := _effects()
	for _index in range(4):
		var way := Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)).normalized()
		var tone := LIME if randf() < 0.6 else VIOLET
		effects.streak(middle + way * randf_range(0.9, 1.7), middle + way * 0.2, tone, 0.06, 0.16)
	effects.flash(CombatEffects.Shape.RING, middle, LIME, 1.6 + _strike.charge, 0.2, 0.18)


func _show_sprint(delta: float) -> void:
	var speed := Vector2(_body.velocity.x, _body.velocity.z).length()
	if speed < SPRINT_SPEED or not _body.is_on_floor() or _dash_left > 0.0 or _strike.is_active():
		return
	_rig.motion.widen(SPRINT_WIDENING)
	_sprint_left -= delta
	if _sprint_left > 0.0:
		return
	_sprint_left = SPRINT_GAP
	var effects := _effects()
	var way := Vector3(_body.velocity.x, 0.0, _body.velocity.z).normalized()
	var side := way.cross(Vector3.UP) * randf_range(-0.8, 0.8)
	var start := _body.global_position + side + Vector3.UP * randf_range(0.3, 1.6) - way * 0.4
	effects.streak(start - way * 1.6, start, Color(1.0, 1.0, 1.0, 0.7), 0.035, 0.2)
