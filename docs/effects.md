# Effects

How blows, shots, warnings, and the quiet moments of the world are drawn. Everything is code: shapes are shaders, pieces are small meshes, and one texture is drawn by tools/build_effect_textures.py.

| Part | What it does |
| --- | --- |
| resources/effects/palette.tres | Every colour. EffectPalette.tone(id) gives an EffectTone |
| EffectStage | Plays shapes, pieces, ground pictures, lights, and casings from pools |
| HitEffects, EnemyEffects, BodyEffects | Compose them: blows and shots, enemies' tricks, water and healing |
| EffectScreen | Speed strokes, the drawing in ink, the cool rim of slowed time, and the guard of flashes |
| EnemyWarning | The sign before a blow and the place where it will strike |
| GroundDust | Dust and bits of each ground; see [architecture.md](architecture.md) |

## Shapes

- A shape is flat and hard-edged: ink outside, then the body, then a small bright core. Nothing is added light, which is lost on bright grass and snow.
- Every shape is a long wedge or a slanted cut, never a round glow. It is widest behind its head and pointed at both ends.
- A shape says where the force went. A burst leans along the blow, and the ring of a hit is less than half a circle, ahead of the blow.
- It appears at full size, holds, and wears away along fibres. It never fades evenly.
- The target stays visible: no closed ring around a struck enemy, and small marks on the player.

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
| trooper, machine | grey steel, pale blue | slate, blue |
| daze, heal, water, fall, plain | lilac, mint white, foam, blue-grey, white | violet, sea green, blue, slate, grey |

### Reserved colours

- Gold (tone `parry`) means: this can be struck aside. It is only used by that warning and by the parry that answers it.
- Red (tone `dodge`) means: this must be dodged. Nothing else uses it.
- Tone `storm` is the lightning of the weather: white, blue, and violet. See [weather.md](weather.md).
- EffectPalette.is_reserved holds the two bands of hues, and the tests refuse any other tone in them.
- Colour is never the only sign. Gold is a whole ring that closes onto a second one; red is four broken blades that point inwards.

## Warnings

The ground shows the place of every SPOT blow and of each FAN or LINE that can only be dodged. The drawn border is the border of the damage: EnemyWarning.measures_of adds the way of a lunge and the depth of a body, as Enemy does. effects_tests.gd compares it with EnemyAttack.covers at 1,681 places for each attack. A second line runs outwards and meets the border as the blow falls. effect_ground.gdshader and EnemyWarning.inside hold the same rule; change both.

## Weight

| | Light | Medium | Heavy | Ultimate |
| --- | ---: | ---: | ---: | ---: |
| Burst, m | 0.95 | 1.35 | 1.7 | 2.0 |
| Cut, m | 1.7 | 2.6 | 3.6 | 4.4 |
| Time, s | 0.16 | 0.20 | 0.26 | 0.36 |
| Splinters | 7 | 12 | 20 | 32 |
| Light energy | none | 0.5 | 0.9 | 1.3 |
| Also | | half ring | second cut, tiles | third cut, the drawing |

- Before an ultimate, and while a blow is charged, strokes run into the blade. A glint and a wave say that it is full.
- A slam adds a shock that outruns its cracks, and above 0.45 of its power a ring of crystals. The cracks stay about a second.
- A shot is 0.05 to 0.12 s of fire, a stroke of 0.07 s, and a casing. A mark on hard ground stays 7 s.
- A sword draws thin crescents and a greatsword broad ones. Both follow the blade's real path.

## Limits

- At most three large flashes a second. EffectScreen.may_flash counts them. The setting FLASHES lowers this, dims the lights, and at 0% turns the drawing off.
- Lights are half white, reach 3 to 5 m, and there are six. A coloured light on grass turns the whole field into that colour.
- Pools are made once; a full pool gives up its oldest picture. A burst has at most 32 pieces, moved by the shader.
- Beyond 25 m only shapes, strokes, and ground shocks are drawn, beyond 55 m nothing. A scope brings both closer.
- On water take a ripple instead of a wave: water leaves no depth to lie on.
- StrikeEffects draws every kind once, too small to see, while the world opens. Add new shaders to EffectStage.warm_up.

## Add an effect

1. Say in one sentence what the player must understand from it.
2. Take a tone. For a new fighter add one to palette.tres under the weapon's id or the owner's name.
3. Compose it in HitEffects, EnemyEffects, or BodyEffects from what EffectStage has. Take a weight; do not invent sizes.
4. Only when no shape fits, add a kind to effect_shape or effect_ground, and its count to EffectStage.
5. Add it to `_all_effects` in tests/godot/effects_tests.gd, which checks that it begins, ends, and leaves nothing behind.
6. Look at it by day, at night, on snow, and on sand, from the game's own camera.
