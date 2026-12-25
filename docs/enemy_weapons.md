# Enemy weapons

Eleven weapons for enemies: one for each of the eight masked fighters and three for the common trooper. Each is a file in resources/enemies/weapons/ of the type EnemyWeapon. The enemies of [enemies.md](enemies.md) carry them; nothing here depends on the enemy system.

## The weapons

Reach is measured from the middle of the body at the blow, without the step that the clip takes.

| File | Name | Owner | Suits | Idea | Reach |
|---|---|---|---|---|---|
| sovra_greatblade | Verdict | Sovra | heavy, boss | A sceptre grown into a forked greatsword with a crown for a guard. Slow, wide, and heavy: she rules the ground around her. | 1.8 m, slam 2.8 m around |
| vesk_scythe | Marrow Hook | Vesk | melee | A horned scythe. Wide reaping cuts, and an overhead hook that cannot be parried. | 1.5 to 1.85 m |
| noct_blades | Hush | Noct | melee | Two talons with open slots. Quick short cuts from both sides and a long pounce. | 1.0 to 1.2 m, pounce 3.6 m |
| rook_mace, rook_shield | Knell and Bulwark | Rook | heavy | A flanged bell of a mace behind a horned wall with a glowing slit. Go around him. | 1.2 m, shield 0.75 m |
| thorn_crossbow | Quillwing | Thorn | ranged | A crossbow with raised wings. One long shot, or three quills at a time. | 40 m |
| cinder_launcher | Kiln | Cinder | ranged | A furnace with a drum of six. Fire on a spot far away, a breath of flame near by. | spot 2.4 m around, breath 5 m |
| mirage_ring | Half Moon | Mirage | skirmisher | A ring, half black and half white. It cuts in the hand and flies when you step back. | 1.15 m, thrown 14 m |
| wisp_fan | Ninetail | Wisp | skirmisher | Two fans of nine tails. Light cuts, a dart past you, and a gust from out of reach. | 1.05 m, dart 3.6 m, gust 7 m |
| trooper_rifle | Rasp | Trooper | ranged | The standard rifle: a humped white shell with two mandibles. Bursts of three. | 26 m |
| trooper_blade | Fang | Trooper | melee | The close weapon: a broad blade with a bite out of its back. | 1.1 to 1.3 m |
| trooper_glaive | Bill | Trooper | heavy | A hooked blade on a long shaft, to hold a line. | thrust 1.95 m, sweep 2.4 m |

[enemies.md](enemies.md) describes the fighters and how they use these weapons.

## How they look

The player's weapons are straight white machines with boxes, rails, and lime lights. The enemies' weapons grow: horns, wings, hooks, and shells. Four rules hold them together:

- The weight sits far from the hand, with a gap that shows the sky.
- A dark body with a pale rim keeps the outline clear on light and dark ground.
- Every weapon has an eye, a slit in its owner's light.
- One light color per owner, which is also the color of the trail.

The trooper's three weapons repeat its white shells, red stripes, and visor. Each stays under 1,500 triangles, because twenty troopers may be in view. The others stay under 6,000.

## Moving parts

These are objects of their own in the .glb files. Nothing moves them yet.

| Weapon | Part | Movement |
|---|---|---|
| thorn_crossbow | bolt_thorn_crossbow | Hide it at the shot, show it at the end of the reload. |
| thorn_crossbow, cinder_launcher, trooper_rifle | magazine_... | Rifle_Reload pulls it out at frame 26 and seats the next at 84. |
| cinder_launcher | drum_cinder_launcher | Turns 60 degrees about its own Y axis for each shot. |
| mirage_ring | the whole weapon | Hide it when it leaves the hand, at the first cut of orbit, and show it at the end. |

## Clips

Guns, the greatsword, the scythe, the ring, and the trooper's blade use the player's clips. tools/character_motion/enemy_clips.py makes 30 more, stored apart in assets/animations/enemy_arms.res: Twin_ (Idle, Run, Combo, Dash), Shield_ (Idle, Run, Swing, Bash), Pole_ (Idle, Run, Combo, Heavy), Ring_Throw, Launcher_Idle, and Launcher_Fire. The rest are walks with a pair, a shield, and a pole, Shield_Block, Shield_Dazed, Ring_Catch, Order, and Dazed. A character learns them with EnemyWeapon.teach(animation_player), under the name arms, so a clip is called arms/Twin_Idle.

There are no clips of their own yet for dodging or being hit with a pair, a shield, or a pole.

## Using one

    var weapon := load("res://resources/enemies/weapons/noct_blades.tres") as EnemyWeapon
    EnemyWeapon.teach(animation_player)
    var holders := weapon.hold(skeleton)
    animation_player.play(weapon.idle_clip)

hold() puts the models in one or both hands with the game's drawn look. Free the holders to put the weapon away.

Each entry of attacks is a suggestion: the part of the clip, the frames that cut, the warning, the damage as a share of the enemy's own, and the place it covers. frame_at(time) gives the frame to show, so that the first cut comes exactly when the warning ends. To make an attack of the enemy system from one, take shape, reach, angle, width, from_range, to_range, and parry_time as they are, warning as both warning times, and the time from the first cut to the last as the active time. travel divided by the active time is an upper limit for the lunge.

## Adding one

1. Write a function in tools/character_motion/enemy_weapons.py and add it to ALL. The handle must have the thickness and place of the hold that it uses: tests check it.
2. Build it: blender --background --factory-startup --python tools/character_motion/enemy_weapons.py -- its_name. Without a name it builds all.
3. Let Godot import the project, then write resources/enemies/weapons/its_name.tres. Give it sounds of its own (see [sound.md](sound.md)). problems() lists what is missing.
4. Raise EXPECTED in tests/godot/enemy_weapon_tests.gd and run it. It measures reach, edge, muzzle, and grip on the model, and the reach of every blow in its clip.

To change the clips, run enemy_clips.py in the same way, then godot --headless --path . --script res://tools/fit_enemy_motion.gd.

## Sources of the ideas

Read as search summaries, not in full; no assets come from them.

- Clear silhouettes and a value range of their own: https://www.leagueoflegends.com/en-au/news/dev/clarity-in-league/ and https://medium.com/@xavierck/character-readability-in-team-fortress-2-and-overwatch-68c41d454465
- One shape language for a group: https://rocketbrush.com/blog/shape-language-in-game-character-design-how-to-make-characters-readable-and-consistent
- Warnings, holds, and recoveries: https://gamedeveloper.com/design/enemy-attacks-and-telegraphing and https://www.gamedeveloper.com/game-platforms/anatomy-of-an-enemy-attack-in-dark-souls-3
