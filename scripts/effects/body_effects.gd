class_name BodyEffects
## Quiet pictures around the player outside of blows: healing, water, arriving, and finding.


## Small tiles and four glints rise around a body that gets health back.
static func mend(effects: CombatEffects, middle: Vector3) -> void:
	var tone := EffectPalette.tone(&"heal")
	effects.stage.shards(EffectStage.Piece.TILE, middle + Vector3.DOWN * 0.4, Vector3.UP, tone, 20, 5.0, 0.11, 1.1, 1.0, -1.2)
	effects.stage.ground(EffectStage.Ground.WAVE, middle + Vector3.DOWN * 0.95, Vector3.UP, tone, 1.3, 0.7, 0.13)
	for step in range(4):
		var beside := Vector3.RIGHT.rotated(Vector3.UP, step * 2.4) * 0.55
		effects.stage.shape(
			EffectStage.Shape.GLINT, middle + beside + Vector3.UP * (step * 0.3 - 0.4), tone, 0.42, 0.35, 0.0, 0.0, step * 0.09
		)


## The body breaks the surface; `force` from 0 to 1.
static func splash(effects: CombatEffects, surface: Vector3, force: float) -> void:
	var stage := effects.stage
	var tone := EffectPalette.tone(&"water")
	stage.shards(EffectStage.Piece.DROP, surface, Vector3.UP, tone, roundi(10 + force * 22), 6.0 + force * 8.0, 0.17, 0.8, 0.6, 12.0, 0.02)
	stage.ground(EffectStage.Ground.RIPPLE, surface, Vector3.UP, tone, 1.2 + force * 1.8, 0.8, 0.09)
	if force > 0.35:
		stage.ground(EffectStage.Ground.RIPPLE, surface, Vector3.UP, tone, 0.8 + force * 1.2, 0.8, 0.09, 0.14)
		stage.puffs(surface, Vector3.UP, tone, 9, 4.0 + force * 3.0, 0.42, 0.45, 0.5, true)


## She takes shape at the end of a journey over the map, or in place of another.
static func arrive(effects: CombatEffects, feet: Vector3, tone: EffectTone, delay: float = 0.0) -> void:
	var stage := effects.stage
	stage.ground(EffectStage.Ground.WAVE, feet, Vector3.UP, tone, 1.7, 0.45, 0.13, delay)
	stage.shape(EffectStage.Shape.CUT, feet + Vector3.UP, tone, 2.6, 0.24, PI * 0.5, 0.0, delay)
	stage.shards(EffectStage.Piece.TILE, feet + Vector3.UP * 0.8, Vector3.UP, tone, 16, 5.0, 0.1, 0.6, 1.0, -1.0)
	stage.light(feet + Vector3.UP, tone, 0.6, 3.0, 0.2)


## A place enters the map: one calm wave over the ground and a glint above her.
static func discover(effects: CombatEffects, feet: Vector3) -> void:
	var stage := effects.stage
	var tone := EffectPalette.tone(&"sword")
	stage.ground(EffectStage.Ground.WAVE, feet, Vector3.UP, tone, 6.0, 1.3, 0.05)
	stage.shape(EffectStage.Shape.GLINT, feet + Vector3.UP * 2.3, tone, 1.1, 0.5)
	stage.shards(EffectStage.Piece.TILE, feet + Vector3.UP * 0.3, Vector3.UP, tone, 16, 5.0, 0.1, 1.3, 1.0, -1.0)
