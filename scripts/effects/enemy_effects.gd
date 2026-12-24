class_name EnemyEffects
## The pictures of enemies: their fire and wind, blows on the ground, tricks, and their end.


## The place that a blow struck from above. The shock is as wide as the danger was.
static func strike_ground(effects: CombatEffects, point: Vector3, reach: float, tone: EffectTone) -> void:
	var stage := effects.stage
	stage.ground(EffectStage.Ground.SHOCK, point, Vector3.UP, tone, reach, 1.0)
	stage.puffs(point + Vector3.UP * 0.2, Vector3.UP, tone, 10, reach * 2.6, 0.45 + reach * 0.12, 0.5, 0.9, false, 5.0)
	stage.shards(EffectStage.Piece.SPLINTER, point + Vector3.UP * 0.2, Vector3.UP, tone, 18, 5.0 + reach, 0.22, 0.5, 0.8)
	stage.light(point + Vector3.UP * 0.8, tone, 1.1, reach + 1.5, 0.2)


## One breath of fire. Its puffs come to rest at the end of the danger area.
static func breath(effects: CombatEffects, from: Vector3, along: Vector3, reach: float, half_angle: float, tone: EffectTone) -> void:
	var spread := clampf(half_angle / (PI * 0.5), 0.05, 1.0) * 0.8
	effects.stage.puffs(from, along, tone, 9, reach * 5.0, 0.22 + reach * 0.07, 0.34, spread, false, 5.0)


## One stroke of a blast of wind along a lane.
static func gust(effects: CombatEffects, from: Vector3, along: Vector3, reach: float, tone: EffectTone) -> void:
	effects.stage.tracer(from, from + along * reach, tone, 0.2, 0.2, 0.7)
	effects.stage.shards(EffectStage.Piece.TILE, from, along, tone, 7, reach * 5.0, 0.13, 0.4, 0.12, 1.0)
	effects.stage.shape(EffectStage.Shape.RING, from + along * reach * randf_range(0.2, 0.8), tone, 0.9, 0.2, effects.stage.turn_of(along), 0.4)


static func shot_ended(effects: CombatEffects, point: Vector3, along: Vector3, tone: EffectTone) -> void:
	effects.stage.shape(EffectStage.Shape.BURST, point, tone, 0.6, 0.12, effects.stage.turn_of(-along), 0.6)
	effects.stage.shards(EffectStage.Piece.SPLINTER, point, -along, tone, 5, 4.0, 0.12, 0.25, 0.8)


## It breaks into tiles where it was, or comes together where it will be.
static func vanish(effects: CombatEffects, middle: Vector3, tone: EffectTone, is_leaving: bool) -> void:
	var stage := effects.stage
	stage.shards(EffectStage.Piece.TILE, middle, Vector3.UP, tone, 24 if is_leaving else 12, 2.6, 0.13, 0.55, 2.0, -1.0)
	stage.shape(EffectStage.Shape.CUT, middle, tone, 2.4, 0.22, PI * 0.5)
	if not is_leaving:
		stage.ground(EffectStage.Ground.WAVE, middle + Vector3.DOWN * 0.95, Vector3.UP, tone, 1.4, 0.35)


## The daze bar is full: the shell cracks open, and rings around the head say so.
static func daze(effects: CombatEffects, middle: Vector3) -> void:
	var stage := effects.stage
	var tone := EffectPalette.tone(&"daze")
	stage.shape(EffectStage.Shape.GLINT, middle + Vector3.UP * 0.5, tone, 1.9, 0.26, 0.4)
	stage.shape(EffectStage.Shape.RING, middle, tone, 2.8, 0.36)
	stage.shards(EffectStage.Piece.TILE, middle, Vector3.UP, tone, 20, 4.0, 0.14, 0.7, 2.0)
	stage.light(middle, tone, 0.9, 3.5, 0.18)


## An enemy goes: it falls apart into ink and light, never into anything of a body.
static func fall(effects: CombatEffects, middle: Vector3, height: float, tone: EffectTone) -> void:
	var stage := effects.stage
	stage.shape(EffectStage.Shape.BURST, middle, tone, 2.1 * height, 0.28, PI * 0.5, 0.3)
	stage.shape(EffectStage.Shape.CUT, middle, tone, 3.2 * height, 0.3, 0.6)
	stage.shards(EffectStage.Piece.TILE, middle, Vector3.UP, tone, 32, 9.0, 0.26, 1.0, 2.0, -0.4)
	stage.ground(EffectStage.Ground.WAVE, middle + Vector3.DOWN * 0.95 * height, Vector3.UP, tone, 2.2 * height, 0.5, 0.12)
	stage.puffs(middle + Vector3.DOWN * 0.4, Vector3.UP, EffectPalette.tone(&"fall"), 11, 5.0, 0.6 * height, 0.8, 1.0, true)


static func mend(effects: CombatEffects, middle: Vector3) -> void:
	BodyEffects.mend(effects, middle)


## An order runs to a companion.
static func order(effects: CombatEffects, from: Vector3, to: Vector3, tone: EffectTone) -> void:
	effects.stage.tracer(from, to, tone, 0.09, 0.28, 0.5)
	effects.stage.shape(EffectStage.Shape.GLINT, to + Vector3.UP * 0.9, tone, 0.9, 0.3, 0.0, 0.0, 0.2)
