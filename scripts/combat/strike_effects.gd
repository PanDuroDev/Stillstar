class_name StrikeEffects
extends Node
## Stages the player's strong moments: the crescent, the shaken ground, and the camera for
## a heavy blow; copies, wind, and dust for a dodge. It changes nothing in the rules.

## Crescent size against the blade, by AttackData.power.
const SWORD_SIZES: Array[float] = [1.3, 1.7, 2.6]
const GREAT_SIZES: Array[float] = [1.12, 1.4, 2.0]
## How much of the crescent is filled, thin for the sword and broad for the greatsword.
const SWORD_FILLS: Array[float] = [0.56, 0.64, 0.7]
const GREAT_FILLS: Array[float] = [0.72, 0.82, 0.8]
const IMAGE_GAP := 0.065
const GATHER_GAP := 0.09
const SPRINT_GAP := 0.16
## Between two signs that she heals.
const HEALING_GAP := 1.6
## Below this share of a full charge nothing gathers yet.
const FULL_CHARGE := 0.95
const SPRINT_SPEED := 6.0
const SPRINT_WIDENING := 5.0
const FALL_WIDENING := 12.0
## A strong blow draws the view in while the body gathers, and throws it wide as it is let go.
const GATHER_NARROWING := 4.0
const RELEASE_WIDENING := 5.0
## A body faster than this inside a strong blow leaves copies of itself.
const RUSH_SPEED := 13.0
const RUSH_GAP := 0.034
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
var _gather_left: float = 0.0
var _sprint_left: float = 0.0
var _healing_left: float = 0.0
var _has_gleamed: bool = false
var _has_gathered: bool = false
## The attack whose first cut was drawn already; before it, an ultimate gathers.
var _released: AttackData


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
	var atlas := WorldAtlas.of(self)
	if atlas != null:
		atlas.found.connect(_on_found)
	var director := EnemyDirector.of(self)
	director.boss_engaged.connect(_on_boss_engaged)
	director.enemy_fell.connect(_on_enemy_fell)
	var view := _rig.motion.steady_transform()
	var place := view.origin - view.basis.z * 1.5
	GroundDust.of(self).warm_up(place)
	StoneBreaker.of(self).warm_up(place)
	TreeFeller.of(self).warm_up(place)
	var effects := _effects()
	effects.stage.warm_up(place)
	effects.overlay.warm_up()
	_images.leave(EffectPalette.tone(&"dash"), 0.05)
	var trail := SlashTrail.new(EffectPalette.tone(&"plain"))
	effects.add_child(trail)
	for step in range(3):
		trail.add_blade(place + view.basis.x * step * 0.002, place + (view.basis.x * step + view.basis.y) * 0.002)
	trail.close()
	var warning := EnemyWarning.new(0.002)
	effects.add_child(warning)
	warning.global_position = place
	var danger := EnemyAttack.new()
	danger.shape = EnemyAttack.Shape.SPOT
	danger.reach = 0.002
	warning.show_at(danger, 0.4, place, Vector3.FORWARD, place)
	await get_tree().create_timer(0.1).timeout
	warning.queue_free()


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
	var is_strong := attack.power > 1 or _strike.charge > 0.9
	var fade := 0.16 + attack.power * 0.08 + _strike.charge * 0.06
	var is_great := _strike.weapon.blade_end > 1.0
	var fill := (GREAT_FILLS if is_great else SWORD_FILLS)[attack.power]
	var tone := _strike.weapon.tone()
	var stage := _effects().stage
	_released = attack
	stage.arc(grips, tips, size, tone, seconds, fade, fill, 3, _strike.is_stopped)
	if attack.power <= 0:
		return
	# One thin line runs outside a strong crescent; more of them would hide the target.
	if is_strong:
		stage.arc(grips, tips, size * 1.2, tone, seconds * 1.1, fade * 1.3, 0.2, 2, _strike.is_stopped)
	# A swing only draws the view in. Shaking is kept for the moment something is struck.
	if cut == 0 and (is_strong or attack.lunges):
		_rig.motion.punch(-RELEASE_WIDENING - attack.power * 2.0)
	else:
		_rig.motion.punch(2.0 + attack.power * 2.0 + _strike.charge * 2.0)
	if is_strong:
		_effects().overlay.play(EffectScreen.Moment.STRIKE, tone)


## The blade meets the ground: cracks, dust, stones, light, and for the greatest a pillar.
func _show_slam(point: Vector3, power: float) -> void:
	var effects := _effects()
	var ground := GroundKind.below(_body, point + Vector3.UP * 1.5, 5.0)
	if ground.is_empty():
		return
	var middle: Vector3 = ground["position"]
	var normal: Vector3 = ground["normal"]
	var size := lerpf(2.6, 5.2, clampf(power, 0.0, 1.0))
	GroundDust.of(self).stir(ground["collider"], middle, normal, normal, size * 0.42, roundi(7 + power * 7))
	HitEffects.slam(effects, middle, normal, _strike.weapon.tone(), clampf(power, 0.0, 1.0))
	_rig.motion.shake_from(middle, _body.global_position, 0.5 + power * 0.5)
	_rig.motion.kick(Vector3.DOWN, 0.06 + power * 0.14)
	_rig.motion.punch(3.0 + power * 6.0)
	if power > 0.8:
		effects.overlay.finish(_strike.weapon.tone(), PI * 0.5)
	effects.play_sound(&"slam", middle, lerpf(-6.0, 0.0, power), SoundBank.Rank.PLAYER)


## What a landed blow does to the view, and what a strong one adds to the common star and ring.
func show_hit(hit: CombatHit, attack: AttackData, charge: float) -> void:
	_rig.motion.shake(attack.shake + charge * 0.25)
	_rig.motion.kick(hit.sweep, HIT_KICKS[clampi(hit.impact, 0, 2)] * (1.0 + charge * 0.5))
	var effects := _effects()
	var weight := _weight_of(attack, hit)
	HitEffects.blow(effects, hit.point, hit.sweep, _strike.weapon.tone(), weight)
	if weight == HitEffects.Weight.ULTIMATE or charge > 0.9:
		effects.overlay.finish(_strike.weapon.tone(), effects.stage.turn_of(hit.sweep))


static func _weight_of(attack: AttackData, hit: CombatHit) -> HitEffects.Weight:
	if attack.power > 1:
		return HitEffects.Weight.ULTIMATE
	if attack.power > 0:
		return HitEffects.Weight.HEAVY if hit.impact > 1 else HitEffects.Weight.MEDIUM
	return HitEffects.Weight.MEDIUM if hit.impact > 1 else HitEffects.Weight.LIGHT


## A blade meets stone or wood. The splinters of the thing itself are thrown by its breaker.
func show_struck(point: Vector3, sweep: Vector3, weapon: WeaponData) -> void:
	var stage := _effects().stage
	stage.shape(EffectStage.Shape.BURST, point, weapon.tone(), 0.75, 0.12, stage.turn_of(-sweep), 0.6)
	stage.shards(EffectStage.Piece.SPLINTER, point, -sweep, weapon.tone(), 7, 5.0, 0.13, 0.26, 0.6)


## A bullet meets the world. Soft ground answers with its own dust alone.
func show_world_shot(struck: Node3D, point: Vector3, normal: Vector3, weapon: WeaponData) -> void:
	var is_hard := not struck.is_class("Terrain3D") and not TreeFeller.is_tree(struck) and not StoneBreaker.is_stone(struck)
	HitEffects.shot_struck(_effects(), point, normal, weapon.tone(), is_hard)


func show_fire(from: Vector3, to: Vector3, weapon: WeaponData, is_scoped: bool) -> void:
	var effects := _effects()
	var way := from.direction_to(to)
	var variant := 2 if weapon.has_scope() else 1 if weapon.is_automatic else 0
	HitEffects.shot(effects, from, to, weapon.tone(), variant, not is_scoped)
	if weapon.has_scope():
		HitEffects.lance(effects, from, to, weapon.tone(), is_scoped)
	if not is_scoped:
		var right := way.cross(Vector3.UP).normalized()
		var port := from - way * minf(weapon.muzzle.length() * 0.7, 0.55)
		var speed := right * randf_range(1.6, 2.4) + Vector3.UP * randf_range(1.8, 2.6) - way * 0.4
		effects.stage.casing(port, speed, 1.3 if weapon.has_scope() else 0.85)


## Called while her wounds close. The screen shows only how it begins.
func show_healing(life: Damageable, delta: float) -> void:
	_healing_left -= delta
	if life.health < life.maximum_health and _healing_left <= 0.0:
		if _healing_left < -HEALING_GAP:
			_effects().overlay.play(EffectScreen.Moment.HEAL, EffectPalette.tone(&"heal"))
		_healing_left = HEALING_GAP
		BodyEffects.mend(_effects(), _body.global_position + Vector3.UP)


func _on_found(_mark: MapMark) -> void:
	if _body.is_on_floor():
		BodyEffects.discover(_effects(), _body.global_position)


func _on_boss_engaged(enemy: Enemy) -> void:
	_effects().overlay.play(EffectScreen.Moment.BOSS, enemy.data.tone())


func _on_enemy_fell(enemy: Enemy) -> void:
	if enemy.data.rank.has_boss_bar:
		_effects().overlay.finish(enemy.data.tone(), 0.6)


## A stone gives way under the blow: a push for every hit, and a tremor when it breaks.
func show_stone(point: Vector3, sweep: Vector3, damage: float, has_shattered: bool) -> void:
	_rig.motion.kick(sweep, 0.02 + clampf(damage / 100.0, 0.0, 1.0) * 0.05)
	if has_shattered:
		_rig.motion.shake_from(point, _body.global_position, 0.45)


## A gun pushes straight back. It never shakes the view, or nobody could hold an aim;
## the climb of the muzzle is add_recoil's part.
func show_shot(direction: Vector3, weapon: WeaponData) -> void:
	if weapon.has_scope():
		_rig.motion.kick(-direction, 0.12)
		_rig.motion.shake(0.45)
		_rig.motion.punch(-3.0)
		# In the scope the dark tube lies where the spikes would be.
		if not _rig.is_in_scope():
			_effects().overlay.play(EffectScreen.Moment.SHOT, weapon.tone())
		return
	_rig.motion.kick(-direction, 0.018 if weapon.is_automatic else 0.05)
	_rig.motion.punch(-0.5 if weapon.is_automatic else -1.4)


## The player is thrown the way the blow went, and harder the more it took.
func show_hurt(hit: CombatHit, share: float) -> void:
	var weight := clampf(share * 3.0, 0.0, 1.0)
	_rig.motion.shake(lerpf(0.45, 0.85, weight))
	_rig.motion.kick(hit.sweep, lerpf(0.07, 0.18, weight))
	var overlay := _effects().overlay
	var from := hit.source.global_position if is_instance_valid(hit.source) else hit.point
	overlay.play(EffectScreen.Moment.HURT, EffectPalette.tone(EffectPalette.WOUND), overlay.side_of(from), 0.35 + weight * 0.65)


func show_parry(point: Vector3) -> void:
	HitEffects.parry(_effects(), point)
	_rig.motion.shake(0.55)
	_rig.motion.kick(point.direction_to(_body.global_position + Vector3.UP), 0.1)
	_rig.motion.punch(7.0)
	_effects().overlay.play(EffectScreen.Moment.PARRY, EffectPalette.tone(&"parry"))


## Time slows, so the view closes in calmly instead of shaking.
func show_perfect_dodge(middle: Vector3, seconds: float) -> void:
	HitEffects.perfect_dodge(_effects(), middle, seconds)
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
		_effects().overlay.play(EffectScreen.Moment.LANDING, EffectPalette.tone(&"plain"), Vector2.ZERO, hardness)


func start_dash(direction: Vector3, seconds: float) -> void:
	_dash_left = seconds
	_image_left = 0.0
	var middle := _body.global_position + Vector3.UP * 0.95
	HitEffects.dash(_effects(), middle, direction)
	GroundDust.of(self).stir_below(middle, (Vector3.UP - direction).normalized(), 0.7, 6)
	_rig.motion.punch(-7.0)
	_rig.motion.kick(-direction, 0.07)
	_effects().overlay.play(EffectScreen.Moment.DASH, EffectPalette.tone(&"dash"), Vector2.ZERO, 0.4)


func stop_dash() -> void:
	_dash_left = 0.0


func _physics_process(delta: float) -> void:
	if _body == null:
		return
	var life := Damageable.of(_body)
	if life != null:
		_effects().overlay.life = life.health / life.maximum_health
	if _dash_left > 0.0:
		_dash_left -= delta
		_image_left -= delta
		if _image_left <= 0.0:
			_image_left = IMAGE_GAP
			_images.leave(EffectPalette.tone(&"dash"), 0.32)
	if _strike.is_active() and _strike.attack.fall_frame >= 0.0 and not _body.is_on_floor():
		_rig.motion.widen(FALL_WIDENING)
	_show_rush(delta)
	_show_charge(delta)
	_show_sprint(delta)


func _show_rush(delta: float) -> void:
	if not _strike.is_active() or not _strike.attack.lunges:
		return
	if _strike.frame < _strike.attack.cuts[0].x and _released != _strike.attack:
		_rig.motion.punch(GATHER_NARROWING * clampf(_strike.frame / _strike.attack.cuts[0].x, 0.0, 1.0))
	if _dash_left > 0.0 or Vector2(_body.velocity.x, _body.velocity.z).length() < RUSH_SPEED:
		return
	_image_left -= delta
	if _image_left <= 0.0:
		_image_left = RUSH_GAP
		_images.leave(EffectPalette.tone(&"dash"), 0.26)


## Light runs into the blade while a heavy blow is held back, or an ultimate draws breath. The
## strokes grow longer as the blow grows stronger, and a glint says that it is full.
func _show_charge(delta: float) -> void:
	var is_gathering := _strike.is_active() and _strike.attack.power > 1 and _released != _strike.attack
	if not _strike.is_active():
		_released = null
	if not _strike.is_charging() and not is_gathering:
		_has_gleamed = false
		_has_gathered = false
		return
	var share := 1.0 if is_gathering else _strike.charge
	if is_gathering and not _has_gathered:
		_has_gathered = true
		_effects().overlay.play(EffectScreen.Moment.GATHER, _strike.weapon.tone())
	if _strike.is_charging():
		_rig.motion.rumble(0.12 + share * 0.2)
	_gather_left -= delta
	if _gather_left > 0.0:
		return
	_gather_left = GATHER_GAP
	var middle := _strike.blade_middle()
	var stage := _effects().stage
	var tone := _strike.weapon.tone()
	for _index in range(3):
		var way := Vector3(randf_range(-1, 1), randf_range(-0.6, 1), randf_range(-1, 1)).normalized()
		stage.tracer(middle + way * randf_range(0.8, 1.1 + share), middle + way * 0.15, tone, 0.05, 0.2, 0.6)
	if share >= FULL_CHARGE and not _has_gleamed:
		_has_gleamed = true
		stage.shape(EffectStage.Shape.GLINT, middle, tone, 1.7, 0.24)
		stage.ground(EffectStage.Ground.WAVE, _body.global_position, Vector3.UP, tone, 1.8, 0.35, 0.1)


func _show_sprint(delta: float) -> void:
	var speed := Vector2(_body.velocity.x, _body.velocity.z).length()
	if speed < SPRINT_SPEED or not _body.is_on_floor() or _dash_left > 0.0 or _strike.is_active():
		return
	_rig.motion.widen(SPRINT_WIDENING)
	_sprint_left -= delta
	if _sprint_left > 0.0:
		return
	_sprint_left = SPRINT_GAP
	var way := Vector3(_body.velocity.x, 0.0, _body.velocity.z).normalized()
	var side := way.cross(Vector3.UP) * randf_range(-0.8, 0.8)
	var start := _body.global_position + side + Vector3.UP * randf_range(0.3, 1.6) - way * 0.4
	_effects().stage.tracer(start, start - way * 1.5, EffectPalette.tone(&"plain"), 0.03, 0.22, 0.7)
