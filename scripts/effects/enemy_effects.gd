class_name EnemyEffects
## The pictures of enemies: their fire and wind, blows on the ground, tricks, and their end.


const Motif := EffectTone.Motif
const Piece := EffectStage.Piece
## Metres from its rim within which a blow on the ground is felt on the screen.
const NEAR_BLAST := 7.0
## What flies off the shots and blows of each motif; splinters for the others.
const PIECES: Dictionary[Motif, Piece] = {
	Motif.FLAME: Piece.DROP, Motif.GLASS: Piece.TILE, Motif.PETAL: Piece.PETAL, Motif.IRON: Piece.TILE,
}


static func piece_of(tone: EffectTone) -> Piece:
	return PIECES.get(tone.motif, Piece.SPLINTER)


## The place that a blow struck from above. The shock is as wide as the danger was.
static func strike_ground(effects: CombatEffects, point: Vector3, reach: float, tone: EffectTone) -> void:
	var stage := effects.stage
	stage.ground(EffectStage.Ground.SHOCK, point, Vector3.UP, tone, reach, 1.0)
	stage.shards(piece_of(tone), point + Vector3.UP * 0.2, Vector3.UP, tone, 22, 6.0 + reach, 0.24, 0.6, 0.8)
	stage.light(point + Vector3.UP * 0.8, tone, 1.1, reach + 1.5, 0.2)
	var away := stage.seen_distance(point)
	if away < NEAR_BLAST + reach:
		effects.overlay.play(EffectScreen.Moment.BLAST, tone, effects.overlay.side_of(point), 1.0 - away / (NEAR_BLAST + reach))
	match tone.motif:
		Motif.FLAME:
			# The charge comes down, and tongues of fire stand up from it and lie down outwards.
			stage.tracer(point + Vector3(0.6, 7.0, 0.3), point, tone, 0.5, 0.1, 0.9)
			stage.shape(EffectStage.Shape.BURST, point + Vector3.UP * 0.7, tone, 1.1 + reach * 0.35, 0.18)
			stage.puffs(point + Vector3.UP * 0.2, Vector3.UP, tone, 12, 6.0 + reach, 0.6 + reach * 0.12, 0.6, 0.35, false, 4.0)
			stage.puffs(point + Vector3.UP * 0.25, Vector3.UP, tone, 12, reach * 4.0, 0.4 + reach * 0.1, 0.45, 1.0, false, 5.0)
		Motif.SHADE:
			# It rises slowly and without fire.
			stage.puffs(point + Vector3.UP * 0.1, Vector3.UP, tone, 12, reach * 2.4, 0.5 + reach * 0.12, 0.8, 0.9, true, 3.0)
			stage.ground(EffectStage.Ground.WAVE, point, Vector3.UP, tone, reach, 0.5, 0.16, 0.08)
		_:
			stage.cut(point + Vector3.UP * 1.1, Vector3.UP, tone, 3.0 + reach * 0.3, 0.26)
			stage.spires(point, tone, reach * 0.62, 0.7 + reach * 0.22, 0.5)
			stage.puffs(point + Vector3.UP * 0.2, Vector3.UP, tone, 9, reach * 3.0, 0.4 + reach * 0.1, 0.45, 1.0, false, 5.0)


## One breath of fire. It leaves the mouth narrow, and its tongues come to rest at the end of the
## danger area, larger the farther they are.
static func breath(effects: CombatEffects, from: Vector3, along: Vector3, reach: float, half_angle: float, tone: EffectTone) -> void:
	var spread := clampf(half_angle / (PI * 0.5), 0.05, 1.0) * 0.8
	effects.stage.puffs(from, along, tone, 8, reach * 3.5, 0.45, 0.3, spread * 0.7, false, 5.0)
	for share: float in [0.4, 0.75]:
		var place := from + along * reach * share + Vector3.DOWN * share * 0.7
		effects.stage.puffs(place, along, tone, 6, reach * 1.8, 0.5 + share * 0.6, 0.42, 0.6, false, 5.0)
	effects.stage.shards(piece_of(tone), from, along, tone, 5, reach * 5.0, 0.1, 0.4, spread, -1.0)


## One stroke of a blast of wind along a lane: its fronts run down the lane and grow, and it
## carries what the fighter's motif throws.
static func gust(effects: CombatEffects, from: Vector3, along: Vector3, reach: float, tone: EffectTone) -> void:
	var stage := effects.stage
	stage.shards(piece_of(tone), from, along, tone, 9, reach * 5.0, 0.24, 0.5, 0.16, 0.6)
	stage.tracer(from, from + along * reach, tone, 0.14, 0.2, 0.6)
	var turn := stage.turn_of(along)
	for front in range(2):
		var share := (front + randf_range(0.4, 1.0)) / 2.0
		stage.shape(EffectStage.Shape.RING, from + along * reach * share, tone, 0.7 + share * 1.1, 0.18, turn + randf_range(-0.4, 0.4), 0.4, share * 0.1)


## A projectile leaves its weapon: half a ring opens ahead of it, and pieces fly back.
static func shot_began(effects: CombatEffects, from: Vector3, along: Vector3, tone: EffectTone, radius: float) -> void:
	var stage := effects.stage
	stage.shape(EffectStage.Shape.BURST, from, tone, 0.7 + radius, 0.14, stage.turn_of(along), 0.7)
	stage.shape(EffectStage.Shape.RING, from + along * 0.5, tone, 0.9 + radius * 1.6, 0.22, stage.turn_of(along), 0.55)
	stage.shards(piece_of(tone), from, along, tone, 5, 5.0, 0.14, 0.3, 0.7)


## What a projectile loses on its way.
static func shot_shed(effects: CombatEffects, point: Vector3, along: Vector3, tone: EffectTone) -> void:
	effects.stage.shards(piece_of(tone), point, along, tone, 2, 2.0, 0.13, 0.4, 0.9, 3.0)


## A projectile meets cover.
static func shot_ended(effects: CombatEffects, point: Vector3, along: Vector3, tone: EffectTone) -> void:
	var stage := effects.stage
	var turn := stage.turn_of(-along)
	var before := point - along * 0.15
	stage.shape(EffectStage.Shape.BURST, before, tone, 1.1, 0.16, turn, 0.6)
	stage.shape(EffectStage.Shape.RING, before, tone, 1.3, 0.24, turn, 0.5)
	stage.shards(piece_of(tone), before, -along, tone, 9, 5.5, 0.17, 0.4, 0.8)


## A projectile comes to the end of its reach and falls apart.
static func shot_faded(effects: CombatEffects, point: Vector3, along: Vector3, tone: EffectTone) -> void:
	effects.stage.shards(piece_of(tone), point, along, tone, 7, 4.0, 0.14, 0.4, 0.8, 5.0)


## Ground that goes on hurting sends up fire, or the slow smoke of a shade.
static func patch_breathed(effects: CombatEffects, point: Vector3, tone: EffectTone) -> void:
	if tone.motif == Motif.SHADE:
		effects.stage.puffs(point, Vector3.UP, tone, 2, 1.1, 0.42, 0.9, 0.3, true)
	else:
		effects.stage.puffs(point, Vector3.UP, tone, 4, 2.4, 0.42, 0.6, 0.2)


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
	if stage.detail_at(middle) == 0:
		effects.overlay.play(EffectScreen.Moment.BREAK, tone, Vector2.ZERO, 0.7)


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
