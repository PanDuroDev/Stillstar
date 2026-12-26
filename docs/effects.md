# Effects

How blows, shots, warnings, and the quiet moments of the world are drawn. Everything is code: shapes are shaders, pieces are small meshes, and one texture is drawn by tools/build_effect_textures.py.

| Part | What it does |
| --- | --- |
| resources/effects/palette.tres | Every colour. EffectPalette.tone(id) gives an EffectTone |
| EffectStage | Plays shapes, pieces, ground pictures, lights, and casings from pools |
| HitEffects, EnemyEffects, BodyEffects | Compose them: blows and shots, enemies' tricks, water and healing |
| EffectScreen | What great moments, low health, and held time do to the whole picture, and the guard of flashes |
| EnemyShot | One projectile of an enemy; effect_bolt.gdshader draws its head and tail in one draw |
| EnemyWarning | The sign before a blow and the place where it will strike |
| GroundDust | Dust and bits of each ground; see [architecture.md](architecture.md) |

## Shapes

- A shape is flat and hard-edged: ink outside, then the body, then a small bright core. Nothing is added light, which is lost on bright grass and snow.
- Every shape is a long wedge or a slanted cut, never a round glow. It is widest behind its head and pointed at both ends.
- A shape says where the force went. A burst leans along the blow, and the ring of a hit is less than half a circle, ahead of the blow.
- It appears at full size and nearly white, turns into its colour after a fifth of its time, cools, and tears open. It never fades evenly.
- No outline is regular. A burst has a few very long needles among short ones, and a ring is a stroke of a brush with swells and gaps, not a circle.
- A hit reaches past the outline of the player, who stands between it and the camera.
- Layers do not end together: the burst goes first, then the thin needle across the cut, then the pieces and the smoke.
- The target stays visible: no closed ring around a struck enemy, and small marks on the player.
- Fire is a lick with three tongues that point the way it flies; smoke is round.
- Solid pieces carry ink along their edges. Their triangles need the UVs that EffectStage._faces gives.

## Colours

A tone has four colours: the body, the core (nearly white, small), the edge (what the body turns into as it cools), and the ink. No channel goes above 1, or the screen would turn it into another colour: red became pink and white that way.

| Tone | Body | Cools to |
| --- | --- | --- |
| sword | lime | violet |
| greatsword | leaf green | teal |
| pistol | mint | indigo |
| rifle | yellow-lime | sky blue |
| sniper | violet | lime |
| dash, for dodges and slowed time | violet | deep violet |
| sovra | ultramarine | purple |
| rook | steel | blue-grey |
| vesk | magenta | plum |
| noct | violet | midnight blue |
| thorn | bone | moss |
| cinder | copper-salt green | deep sea blue |
| mirage | cyan | blue |
| wisp | pastel pink | orchid |
| trooper, machine | pale indigo, pale blue | deep indigo, blue |
| daze, heal, water, fall, plain | lilac, mint white, foam, blue-grey, white | violet, sea green, blue, slate, grey |

### Reserved colours

- Gold (tone `parry`) means: this can be struck aside. It is only used by that warning and by the parry that answers it.
- Red (tone `dodge`) means: this must be dodged. Nothing else uses it.
- Tone `wound` is the red of the player's own health. It lies only at the edges of the screen, never in the world, where red is a danger sign.
- Tone `storm` is the lightning of the weather: white, blue, and violet. See [weather.md](weather.md).
- EffectPalette.is_reserved holds the two bands of hues, and the tests refuse any other tone in them.
- Colour is never the only sign. Gold is a whole ring that closes onto a second one; red is four broken blades that point inwards.

## Warnings

The ground shows the place of every SPOT blow and of each FAN or LINE that can only be dodged. The drawn border is the border of the damage: EnemyWarning.measures_of adds the way of a lunge and the depth of a body, as Enemy does. effects_tests.gd compares it with EnemyAttack.covers at 1,681 places for each attack. A second line runs outwards and meets the border as the blow falls. effect_ground.gdshader and EnemyWarning.inside hold the same rule; change both.

## Enemy shots

The player's shots are thin strokes with a white heart that arrive at once. An enemy's shot is a body with a heart of ink in a bright rim, so the two differ in any colour and at any hour.

EffectTone.motif gives the outline of the head, the tail, and the pieces that fly off (EnemyEffects.PIECES).

| Motif | Tone | Head | Tail |
| --- | --- | --- | --- |
| PLAIN | trooper | slug with a point | torn wedge |
| THORN | thorn | three broad barbed thorns that roll | feathered shaft |
| FLAME | cinder | lump of fire | broad flame |
| GLASS | mirage | four bent blades that whirl | pane that breaks into pieces |
| PETAL | wisp | flower of five petals | two winding ribbons |
| SICKLE | vesk | spinning crescent | the blade seen again and again |
| SHADE | noct | torn blot | smoke |
| CROWN | sovra | star of four points | torn wedge |
| IRON | rook | block | steps |
| SPARK | machine | ball of sparks | lightning |

- The outline changes 15 times a second, as if drawn by hand. The head's radius is at least 0.4 m and 1.9% of the picture's height. Thorns and glass are all points and gaps, so `room_of` in the shader draws them 2.1 and 1.6 times as large.
- No head is a closed ring: a shot comes at the player's head, where a ring is a halo.
- EnemyShot calls shot_began, shot_shed every 2.2 m, and shot_ended on cover or shot_faded at the end of its reach.
- The motif also changes what EnemyEffects.strike_ground, gust, and EnemyPatch draw: fire stands up in tongues, a shade turns in arms and smokes, the others raise crystals.

## Enemy thrusts

EnemyEffects.thrust(effects, from, along, reach, tone, is_great) draws a weapon that is driven forward, at the moment of its cut. From behind the player such a blow comes straight at the eye, where the trail of the blade is only a dot, so its shape opens to the sides.

| Motif | Shape |
| --- | --- |
| SICKLE, Vesk's gallows | a stroke falls from above, a leaning crescent follows it over the shoulder, and a wave runs out |
| CROWN, Sovra's verdict | a blade as tall as a gate with a cross guard, and crystals at its foot |
| all others | a needle, a burst at its tip, and two half rings of opened air; larger for a blow that throws |

EnemyEffects.gust is called again and again while a wind blows: pairs of half rings whirl down the lane among petals.

## Damage numbers

CombatEffects.number gives each number the first place where it covers no other on its whole way up: right and left of the target in turn, then downwards in three rows, then farther out. It compares what the numbers cover on the screen, so two enemies side by side share the room.

## Weight

| | Light | Medium | Heavy | Ultimate |
| --- | ---: | ---: | ---: | ---: |
| Burst, m | 2.5 | 2.8 | 3.2 | 3.6 |
| Cut, m | 3.2 | 3.8 | 4.6 | 5.4 |
| Time, s | 0.18 | 0.22 | 0.28 | 0.38 |
| Splinters | 7 | 12 | 20 | 32 |
| Light energy | none | 0.5 | 0.9 | 1.3 |
| Also | | half ring, needle across the cut | tiles, smoke | third cut, the drawing |

- Before an ultimate, and while a blow is charged, strokes run into the blade. A glint and a wave say that it is full.
- A slam adds a shock that outruns its cracks, and above 0.45 of its power a ring of crystals. The cracks stay about a second.
- A shot is 0.07 to 0.15 s of fire, a stroke of 0.09 s, and a casing. A mark on hard ground stays 7 s.
- A sword draws thin crescents and a greatsword broad ones. Both follow the blade's real path. The trail of an enemy's blade is at least 0.42 m wide.

## The screen

`CombatEffects.of(node).overlay.play(EffectScreen.Moment.X, tone, side, power)` shows a moment at the edges. One shows at a time; a greater one replaces a smaller, in this order:

| Moment | Form | Seconds |
| --- | --- | ---: |
| DASH, BLAST, STRIKE | wedges on the rim that point at the middle | 0.22 to 0.26 |
| LANDING | needles that fall from the upper edge, between the corners | 0.28 |
| HEAL | slivers that rise at the sides, once as the healing begins | 0.9 |
| SHOT, the sniper's outside the scope, whose dark tube would hide it | one spike from either side | 0.18 |
| GATHER, before an ultimate | wedges that grow inwards | 0.4 |
| BREAK, PARRY | two pairs of blades from either side | 0.3 |
| BOSS | a great blade of ink from either side with a line in the boss's colour | 1.1 |
| FINISH | ink for 0.06 s, and the picture is cut along the blow for 0.2 s | 0.34 |
| HURT | torn splinters, larger on the side of the blow | 0.42 |

- Low health (below HudVitals.LOW) beats at both sides 0.8 times a second. Held time breaks the rim like glass.
- The middle stays free, and so do the corners, where the signs of the interface are. Only the ink, the cut, and the glass reach them. `side_room` in screen_edges.gdshader holds the free stretch of each side.
- EffectScreen.great_moment(seconds) tells the interface that a FINISH fills the picture.
- All moments and the flashes of a storm share three changes a second. Moments below BOSS take at most two of them.
- The setting FLASHES makes the edges fainter, down to a half. At 0% there is no ink and no cut.
- screen_edges.gdshader only paints and is cheap. screen_impact.gdshader reads the picture, and is on only for ink, cut, and glass.
- A new moment is a value in Moment and a line in MOMENTS. Only a new form needs a branch in the shader.

## Limits

- At most three large flashes a second. EffectScreen.may_flash counts them. The setting FLASHES lowers this and dims the lights.
- Lights are half white, reach 3 to 5 m, and there are six. A coloured light on grass turns the whole field into that colour.
- Pools are made once; a full pool gives up its oldest picture. A burst has at most 32 pieces, moved by the shader.
- Beyond 25 m only shapes, strokes, and ground shocks are drawn, beyond 55 m nothing. A scope brings both closer.
- One exception: a shape wider than 3% of its distance is always drawn. EffectStage.grown gives the hit of a shot 8.5%, so a sniper sees it at 420 m.
- On water take a ripple instead of a wave: water leaves no depth to lie on.
- StrikeEffects draws every kind once, too small to see, while the world opens. Add new shaders to EffectStage.warm_up.

## Add an effect

1. Say in one sentence what the player must understand from it.
2. Take a tone. For a new fighter add one to palette.tres under the weapon's id or the owner's name.
3. Compose it in HitEffects, EnemyEffects, or BodyEffects from what EffectStage has. Take a weight; do not invent sizes.
4. Only when no shape fits, add a kind to effect_shape or effect_ground, and its count to EffectStage.
5. Add it to `_all_effects` in tests/godot/effects_tests.gd, which checks that it begins, ends, and leaves nothing behind.
6. Look at it by day, at night, on snow, and on sand, from the game's own camera.

### Example: a new fighter with a bow of ice

She needs no new shader and no new system.

1. In palette.tres add a tone `frost` with four colours outside the reserved bands, and `motif = 3` (GLASS). The `owner` of her EnemyWeapon names it, and her arrows, their launch, tail, and impact, the pieces of her blows, and her trails follow.
2. Her own move, a wall of ice that bursts, is a composition in EnemyEffects. First what is felt, then the body, then what stays:

```gdscript
## A wall of ice bursts towards the player.
static func shatter(effects: CombatEffects, point: Vector3, along: Vector3, tone: EffectTone) -> void:
	var stage := effects.stage
	stage.shape(EffectStage.Shape.BURST, point, tone, 2.4, 0.22, stage.turn_of(along), 0.8)
	stage.shards(piece_of(tone), point, along, tone, 20, 9.0, 0.26, 0.5, 0.5)
	stage.ground(EffectStage.Ground.WAVE, point, Vector3.UP, tone, 3.0, 0.5, 0.14, 0.06)
	stage.puffs(point, along, tone, 6, 4.0, 0.5, 0.7, 0.6, true)
```

3. Add `"a wall that bursts"` to `_all_effects`, and call it from her state or from an animation's cue.

A new outline for shots is a value in EffectTone.Motif, a branch in `head_of` and `tail_of` of effect_bolt.gdshader, and a row in the table above.
