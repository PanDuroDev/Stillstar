# Sound

How the sounds are made is in [combat.md](combat.md). This page says what belongs together, how loud it is, and who is heard when many want to be.

## Four sides

| Side | Made of | Pitch and brightness |
| --- | --- | --- |
| The player | Light metal, a crisp front, clean energy | Full range, bright, no roughness. The greatsword's saw may buzz |
| The Masked | Porcelain and old iron, one material for each leader | Duller, little below 120 Hz, beats of 35 to 105 a second |
| Warnings | Two or three steady tones with overtones | 1 to 5 kHz, where nothing else in a fight holds a tone |
| The interface | A cut of paper, a small glass | Notes of D major pentatonic. Up is yes, down is back, the same low note twice is no |

Nature is noise and breath without tones, except for the animals.

Sovra is a bronze bell, Rook a mace that rings and thick plate, Vesk a hollow hook that whistles and tears, Noct thin blades and hissing poison, Thorn wood and string, Cinder gas and fire, Mirage glass out of tune with itself, Wisp paper and a small bell. Voices have no words and come through a mask; troopers speak through a radio.

## Warnings

- Two rising notes: strike it aside. A small high glint says when.
- Three falling, rough, quick notes: get away.
- Every enemy has the same ones, because the player learns their meaning. The weapon adds its own `ready_sound` under them.

## Who is heard

SoundBank has 28 voices. Every sound has a rank:

| Rank | Voices at most | Bus | When they are all taken |
| --- | ---: | --- | --- |
| STEP: feet of enemies | 4 | World | The farthest gives way |
| WORLD: land, animals, the player's feet | 9 | World | The farthest gives way |
| ENEMY | 9 | Enemies | The farthest gives way |
| PLAYER | 10 | Player | The oldest gives way |
| WARNING | 5 | Warning | The oldest gives way |

A higher rank may also take a voice of a lower one. Player, Enemies, Warning, and the lands of SoundSpace lead into World, so the volume setting and the dullness under water apply to all. A compressor turns Enemies and, less, Player down while a warning sounds.

InterfaceSound plays on the bus Interface and goes on while the world stands still.

## Space

- A sound plays where it is made. A swing follows the tip of the blade and a dodge the body (`SoundBank.follow`); shots start at the muzzle, steps at the foot, blows at the point of the hit, and drawing and reloading in the hand.
- The project pans at half strength, so SoundBank.PANNING of 1.6 gives 80%.
- Most sounds are stereo files. Their two sides keep their difference in a 3D voice. What needs one clear place, such as the blow of an enemy, is mono.
- SoundSpace sends out one ray in each physics tick, 14 level and 10 upwards. Roofs make `indoors`, upright walls `street` (or `canyon` outside a city), trunks `wood`, and the rest is `open` or `snow`, as AreaSound says. The shares of these six lands follow within a second.
- Each land has a bus with two early echoes and a reverb. A sound plays there a second time, by each land's share, and falls off three times more slowly than the direct sound: far sounds have more echo and fewer highs.

## Layered sounds

tools/sound_layers.py holds the recipes of the swings and hits of sword and greatsword, the three shots, steps on grass and rock, the dodge, `fang_hit`, and the tails of the lands. A recipe returns stems (front, body, ring, side, and so on), and SoundCraft mixes them: every stem on a track with its own equalizer, saturator, and compressor, then a bus over the sum. tools/sound_physics.py (at 96 kHz inside) and tools/sound_parts.py hold the parts. All other recipes stand in build_sounds.py and run as one track.

No sound may seem to come from an old game machine. What makes it so is a clean tone that holds or slides:

- `modes` gives each overtone neighbours, uneven modes between them, and the noise of the contact.
- `discharge` is noise an octave wide where a falling sine would whistle.
- `bubbles` makes hundreds of small ones; a few loud ones say "bloop".
- A voice shakes in pitch and loudness, and its breath comes in puffs.
- Two takes of a recipe make its stereo sides (`WIDTH` in build_sounds.py).

| Measure | Target |
| --- | --- |
| Peak of a blow or shot | Within 3 ms |
| Spectral centroid of a blow or shot | 2.5 to 4 kHz in the first 20 ms, below 1 kHz after 80 ms |
| Fall by 40 dB | Light hit 200 to 350 ms, heavy 350 to 600, pistol 300 to 500, rifle 200 to 300, sniper 600 to 900 |
| Shots, above 4 kHz against below 250 Hz | Fall at least twice as fast |
| Sides against middle | Swings -3 to -8 dB, hits and shots -6 to -14, steps -6 to -11, all others about -10 |
| Swept or steady sine waves above 200 Hz | None: they made the old sounds seem like an arcade machine |
| Decay of a land at 1 kHz | Open 1.0 s, snow 1.3, wood 1.6, street 1.4, canyon 2.3, indoors 0.9 |

Papers give the street (https://discovery.ucl.ac.uk/id/eprint/10058525/) and the wood (https://eprints.whiterose.ac.uk/id/eprint/78001/). Widths and the other lands are choices of this project.

## Levels

The loudest 400 ms in LUFS, as in LOUDNESS of tools/build_sounds.py.

| Sounds | LUFS |
| --- | ---: |
| Ultimates, slam, a machine breaking | -14 to -16 |
| Blows of leaders on the ground, blasts | -15 to -16 |
| Sniper, heavy hit | -14 to -16.5 |
| Daze, light hit, pistol, parry, perfect dodge, breaking stone, falling tree | -16 to -18.5 |
| Hurt, heavy hits of the Masked | -18 to -21 |
| Warnings | -20 to -21 |
| Rifle, swings, dodge, bullet hits, bolts | -21 to -27 |
| Voices of the Masked, weapons as they are raised | -26 to -30 |
| Drawing, reloading, menus | -22 to -34 |
| Splashes, swimming, wading | -21 to -31 |
| Burning ground, poison | -31, -33 |
| Answer of the land after a loud sound (`tail_<land>`) | -30 to -39 |
| Footsteps | -33 to -35 |
| Air of an area, and the calls in it | -37 to -40 |

## Sounds as data

- WeaponData: `draw_sound`, `swing_sound`, `heavy_swing_sound`, `hit_sound`, `heavy_hit_sound`, `shot_sound`, `ultimate_sound`.
- EnemyWeapon: `ready_sound`, `swing_sound`. EnemyWeaponAttack: `strike_sound` as it lands (or leaves, for fire and shots), `blast_sound` where it meets the ground or a shot ends, `linger_sound` for a loop on ground that goes on hurting.
- EnemyFamily and EnemyData: `cues`, the sounds of moments such as notice, hurt, fall, step, order. The data goes before the family, and the family before USUAL_CUES. An empty name is silence. `voice_pitch` lets several enemies share a voice.

To add a sound, write its recipe in tools/build_sounds.py, give it a level and three takes or more, run the tool with its name, and name it in the data. tests/godot/sound_tests.gd fails when an attack, a weapon, or a script asks for a sound that is missing or has too few takes.

## Sources

- Layers of a weapon, and fewer of them for enemies: https://splice.com/blog/design-weapon-sound-video-games/
- A known base sound and one layer that marks the side: https://www.platinumgames.com/official-blog/article/6727
- Few voices for many enemies: https://splice.com/blog/dynamic-game-audio-mix/ and https://www.pcgamer.com/how-overwatch-uses-sound-to-pinpoint-threats-you-cant-see/
- One warning for each answer: https://critpoints.net/2017/02/02/audio-cues-in-action-games/
- Roughness of 30 to 150 Hz in alarms: https://pmc.ncbi.nlm.nih.gov/articles/PMC4562283
- An interface of paper and wood: https://www.asoundeffect.com/ghost-of-tsushima-sound/
