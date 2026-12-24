class_name HitEffects
## The pictures of blows, shots, and answers to them, for the player and for enemies. Weight
## decides the layers, the tone the colours, and nobody writes a size of their own.

enum Weight { LIGHT, MEDIUM, HEAVY, ULTIMATE }

const BURST_SIZES: Array[float] = [0.95, 1.35, 1.7, 2.0]
const CUT_SIZES: Array[float] = [1.7, 2.6, 3.6, 4.4]
const TIMES: Array[float] = [0.16, 0.2, 0.26, 0.36]
const SHARDS: Array[int] = [7, 12, 20, 32]
const LIGHTS: Array[float] = [0.0, 0.5, 0.9, 1.3]


## A blade meets a body: a burst that leans along the blow, a cut through it, and splinters.
static func blow(effects: CombatEffects, point: Vector3, along: Vector3, tone: EffectTone, weight: Weight) -> void:
	var stage := effects.stage
	var turn := stage.turn_of(along)
	var seconds := TIMES[weight]
	stage.shape(EffectStage.Shape.BURST, point, tone, BURST_SIZES[weight], seconds, turn, 0.85)
	stage.cut(point, along, tone, CUT_SIZES[weight], seconds * 1.15, randf_range(-0.12, 0.12))
	stage.shards(EffectStage.Piece.SPLINTER, point, along, tone, SHARDS[weight], 5.0 + weight * 2.5, 0.2 + weight * 0.05, 0.3 + weight * 0.06, 0.45)
	if weight >= Weight.MEDIUM:
		# Half a ring runs ahead of the blow instead of a whole one around the target.
		stage.shape(EffectStage.Shape.RING, point, tone, BURST_SIZES[weight] * 1.5, seconds * 1.2, turn, 0.42)
		stage.light(point, tone, LIGHTS[weight], 3.0 + weight * 0.5, 0.12)
	if weight >= Weight.HEAVY:
		stage.cut(point, along, tone, CUT_SIZES[weight] * 0.6, seconds, 1.15, 0.03)
		stage.shards(EffectStage.Piece.TILE, point, Vector3.UP, tone, 8 + weight * 4, 3.5, 0.1, 0.55, 1.0)
	if weight == Weight.ULTIMATE:
		stage.cut(point, along, tone, CUT_SIZES[weight] * 0.7, seconds, -0.7, 0.06)


## A bullet meets a body. A weak point rings.
static func shot_landed(effects: CombatEffects, point: Vector3, along: Vector3, tone: EffectTone, is_weak_point: bool) -> void:
	var stage := effects.stage
	var size := 1.25 if is_weak_point else 0.9
	# The shot ends within the outline of the body, and its picture must lie before it.
	stage.shape(EffectStage.Shape.BURST, point - along.normalized() * 0.45, tone, size, 0.12, stage.turn_of(-along), 0.5)
	stage.shards(EffectStage.Piece.SPLINTER, point, -along, tone, 12 if is_weak_point else 7, 8.0, 0.2, 0.28, 0.6)
	if is_weak_point:
		stage.shape(EffectStage.Shape.RING, point, tone, 1.5, 0.22)


## An enemy reaches the player. It is kept small, for the player must see what comes next.
static func on_player(effects: CombatEffects, point: Vector3, along: Vector3, tone: EffectTone, is_heavy: bool) -> void:
	var stage := effects.stage
	var size := 1.0 if is_heavy else 0.7
	stage.shape(EffectStage.Shape.BURST, point, tone, size, 0.14, stage.turn_of(along), 0.85)
	stage.cut(point, along, tone, size * 1.4, 0.18)
	stage.shards(EffectStage.Piece.SPLINTER, point, along, tone, 9 if is_heavy else 5, 5.0, 0.16, 0.28, 0.5)


## Fire at the mouth of a gun, its smoke, and the way of the shot.
static func shot(effects: CombatEffects, from: Vector3, to: Vector3, tone: EffectTone, variant: int, does_show_fire: bool = true) -> void:
	var stage := effects.stage
	var way := from.direction_to(to)
	var length := from.distance_to(to)
	if does_show_fire:
		var size: float = [0.85, 1.0, 1.5][variant]
		stage.fire(from, way, tone, size * randf_range(0.9, 1.1), variant, [0.07, 0.05, 0.12][variant])
		stage.light(from + way * 0.3, tone, [0.6, 0.35, 1.0][variant], 2.6, 0.06)
	if variant == 2:
		return
	# A fast stroke with a gap to the muzzle; far shots do not take longer.
	stage.tracer(from + way * minf(0.5, length * 0.3), to, tone, 0.05 if variant == 0 else 0.04, 0.07, minf(5.0 / maxf(length, 1.0), 0.8))


## The way of a sniper's shot stays in the air: a thin core, a sheath that frays, and arcs.
static func lance(effects: CombatEffects, from: Vector3, to: Vector3, tone: EffectTone, is_scoped: bool) -> void:
	var stage := effects.stage
	var way := from.direction_to(to)
	var length := from.distance_to(to)
	# Seen through the scope it starts further out, or it would fill the glass.
	var start := from + way * minf(6.0 if is_scoped else 0.6, length * 0.5)
	stage.tracer(start, to, tone, 0.05 if is_scoped else 0.14, 0.3, 2.2)
	stage.shape(EffectStage.Shape.GLINT, to, tone, 1.3, 0.16)
	if not is_scoped:
		for ring in range(2):
			if 0.8 + ring * 1.4 < length:
				stage.shape(EffectStage.Shape.RING, from + way * (0.8 + ring * 1.4), tone, 0.8 - ring * 0.25, 0.2 + ring * 0.05)


## A bullet meets the world: a glint, a few sparks, and on hard ground a mark that wears off.
static func shot_struck(effects: CombatEffects, point: Vector3, normal: Vector3, tone: EffectTone, is_hard: bool) -> void:
	var stage := effects.stage
	stage.shape(EffectStage.Shape.GLINT, point + normal * 0.03, tone, 0.4, 0.1)
	if is_hard:
		stage.shards(EffectStage.Piece.SPLINTER, point, normal, tone, 5, 4.0, 0.1, 0.25, 0.8)
		stage.ground(EffectStage.Ground.MARK, point, normal, tone, 0.1, 7.0)


## A great blade or a falling body meets the ground; `power` runs from 0 to 1.
static func slam(effects: CombatEffects, point: Vector3, normal: Vector3, tone: EffectTone, power: float) -> void:
	var stage := effects.stage
	var size := lerpf(1.7, 3.2, power)
	stage.ground(EffectStage.Ground.SHOCK, point, normal, tone, size, 0.9 + power * 0.6)
	stage.shards(EffectStage.Piece.SPLINTER, point + normal * 0.2, normal, tone, roundi(12 + power * 20), 6.0 + power * 4.0, 0.22, 0.45, 0.85)
	stage.light(point + normal * 0.7, tone, 0.8 + power * 0.6, size * 1.3, 0.16)
	if power > 0.45:
		stage.spires(point, tone, size * 0.42, 0.7 + power * 1.1, 0.42 + power * 0.12)


## A blow is struck aside. Its gold is the gold of the warning that it answers.
static func parry(effects: CombatEffects, point: Vector3) -> void:
	var stage := effects.stage
	var tone := EffectPalette.tone(&"parry")
	stage.shape(EffectStage.Shape.GLINT, point, tone, 2.4, 0.24, 0.5)
	stage.shape(EffectStage.Shape.BURST, point, tone, 1.3, 0.16, randf() * TAU)
	stage.shape(EffectStage.Shape.RING, point, tone, 2.2, 0.26)
	stage.shards(EffectStage.Piece.SPLINTER, point, Vector3.UP, tone, 22, 7.0, 0.2, 0.45, 1.0)
	stage.light(point, tone, 1.1, 3.5, 0.14)


## A dodge leaves strokes of wind that lie behind the body, never around it.
static func dash(effects: CombatEffects, middle: Vector3, direction: Vector3) -> void:
	var stage := effects.stage
	var tone := EffectPalette.tone(&"dash")
	var side := direction.cross(Vector3.UP).normalized()
	for index in range(7):
		var turn := PI * (index / 6.0) - 0.1
		var place := middle + (side * cos(turn) * 0.75 + Vector3.UP * (sin(turn) * 0.8 - 0.35)) * randf_range(0.85, 1.15)
		var start := place - direction * randf_range(1.2, 1.9)
		stage.tracer(start, start + direction * randf_range(1.8, 3.0), tone, 0.055, randf_range(0.2, 0.3), 0.7, index % 3 * 0.02)
	stage.shape(EffectStage.Shape.RING, middle - direction * 0.3, tone, 1.5, 0.2, stage.turn_of(-direction), 0.55)


static func perfect_dodge(effects: CombatEffects, middle: Vector3, seconds: float) -> void:
	var stage := effects.stage
	var tone := EffectPalette.tone(&"dash")
	stage.ground(EffectStage.Ground.WAVE, middle + Vector3.DOWN * 0.95, Vector3.UP, tone, 3.6, 0.5, 0.1)
	stage.shape(EffectStage.Shape.RING, middle, tone, 2.6, 0.32)
	stage.shape(EffectStage.Shape.GLINT, middle + Vector3.UP * 0.6, tone, 1.4, 0.26)
	stage.shards(EffectStage.Piece.TILE, middle, Vector3.UP, tone, 16, 2.2, 0.09, 0.7, 2.0, -0.6)
	effects.overlay.slow(seconds)
