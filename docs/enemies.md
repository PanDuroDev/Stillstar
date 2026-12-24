# Enemies

Files describe an enemy and shared code runs it. No enemy lives in the open world yet: spawners are off by default, and scenes/enemies/enemy_test_ground.tscn is the place to see them. F3 (show_enemies, debug builds) shows state, senses, turns, and budget.

## Parts

| Part | Responsibility |
|---|---|
| EnemyData | One enemy: classification, home, body, senses, attacks, model, and weapon |
| EnemyRank, EnemyFamily, EnemyRole, EnemySize | What all enemies of a class share |
| EnemyAttack | One attack: when it is chosen, its warning, its blow, and the answers to it |
| EnemyScaling | The only formula for level and rank |
| Enemy | The states, and what happens when it is hit |
| EnemySenses, EnemyMover | Sight and hearing; steering, falling, flying |
| EnemyDirector | Turns, calls, sleep, the budget, and the pool |
| EnemyCamp, EnemyGroup, EnemySpawner | Who lives together, and where and when they appear |
| EnemyShot, EnemyPatch, EnemyWarning | A projectile, ground that goes on hurting, the sign and the place of a coming blow |
| CharacterEnemy, PlaceholderEnemy | The looks: a character with a weapon, or plain shapes |

The states are an enum and one match in Enemy: RESTING, PATROLLING, NOTICING, RETURNING, DEAD, CHASING, CIRCLING, KEEPING_AWAY, WARNING, STRIKING, RECOVERING, STAGGERED, OPEN (dazed), and FLEEING. One node per state would add files without a state ever being shared.

Every resource has problems(), which names its mistakes. The tests call it for each file in resources/enemies. It refuses, for example, a warning shorter than 0.34 s, an attack that cannot reach its own range, and a blow longer than the blade that shows it.

## Classification

| Class | Values | Decides |
|---|---|---|
| Rank | common, elite, boss | Scales of health (1, 3, 12), daze (1, 2, 5), and damage (1, 1.4, 1.8); leash, respawn time, budget cost (1, 5, 8), boss bar |
| Family | human, machine, beast, spirit, masked | Damage let through from slash, crush, and pierce; whether it flees; whose calls it answers |
| Role | melee, heavy, skirmisher, flying (near pool); ranged, support (far pool) | Which turns it takes, the distance it keeps, how it waits |
| Size | small, medium, armored, large | Body, knockback, and how strong a blow must be to shake it or break its attack |

    value = own value x scale of the rank x (1 + growth x (level - 1))

Growth is 0.12 for health and 0.05 for damage. The daze bar does not grow with the level.

## Fair fights

- Two enemies may strike from near and one from afar at the same time; a heavy one takes two turns. The others circle. A leader adds one turn to each pool.
- Gold warnings, a whole closing ring, can be parried or dodged. Red ones, four broken blades, can only be dodged, and the ground shows where they strike ([effects.md](effects.md)). The aim is fixed before the blow, so a step aside works.
- A perfect dodge slows all enemies, their warnings, and their projectiles through CombatClock.
- HudTargets shows the elite's stone, the leader's crown, the filling spike of a warning, and an arrow for a warning outside the view.

The director sends engaged, disengaged, boss_engaged, boss_left, enemy_struck, and enemy_fell for the interface, sound, and wildlife. An enemy sends state_changed, struck, attack_began, attack_struck, cut_began, landed, cued, and gone.

## The Masked

Sovra commands, seven elites are her strongest soldiers, and the trooper is the common soldier. Use only troopers for large groups, with one or two elites.

| Enemy | Rank, role, size | Weapon and attacks | Why |
|---|---|---|---|
| Sovra | boss, heavy, armored | Greatblade: decree, verdict, judgement, command; reckoning below half health | The crown and the longest coat mark who gives orders. She sends two companions, adds turns, and they falter when she falls |
| Rook | elite, heavy, armored | Mace and shield: knell, gate | Plates and a slit helmet: slow, and 35% of the damage from ahead. Get behind her, daze her, or parry |
| Vesk | elite, melee, medium | Scythe: reap, drag, gallows; frenzy below 40% | Horns, red eyes, and a torn coat: fierce, and fiercer when hurt |
| Noct | elite, melee, medium, at night | Two blades: flurry, turn, pounce, hush | A breathing mask and dark violet: hunts by night and leaves poison |
| Thorn | elite, ranged, medium | Crossbow: quill, flock | A beak and feathers: sees far and shoots from afar |
| Cinder | elite, ranged, medium | Launcher: charge, furnace, breath | Goggles and an orange filter: burns the ground, and breathes fire at those who come near |
| Mirage | elite, skirmisher, medium | Ring: phase, late phase, behind you, orbit | Half black and half white: tricks the eye with late blows, and appears behind the player |
| Wisp | elite, skirmisher, medium | Fans: petals, dart, gust | A smiling fox: the fastest and the weakest, in and out |
| Trooper | common, melee, medium | Fang: chop, lunge | The ordinary soldier |
| Trooper Lancer | common, melee, medium | Bill: thrust, sweep | Holds a line with the longest reach |
| Trooper Rifleman | common, ranged, medium | Rasp: burst | Three slow shots from behind the others |

Reach, step, cuts, and the shortest warning come from the weapon; see [enemy_weapons.md](enemy_weapons.md). A blow lands only where the blade goes, plus 0.2 m for the player's body.

## Camps

A camp in a scene is an EnemySpawner with an EnemyCamp. From a list of places:

    var spawner := EnemySpawner.make(camp, place, facing, points)
    parent.add_child(spawner)

All places are in the world. Points are taken in the order of the groups, so a leader's group comes first; a point may be on a floor inside a building. Members without a point stand anywhere within the camp's radius. The spawner is switched on. Set weather_path before adding it if the enemies care about the weather.

Enemies appear within 150 m, never in view nearer than 120 m, one at a time, only in their climate, hour, and weather, and within a budget of 28 in the whole world.

## Movement

Enemies steer locally with short rays and follow a wall with one hand on it. A baked navigation mesh was measured and rejected: for a tile of 128 m, reading the scene held the main thread for 1.26 to 1.41 s and baking took 0.45 to 0.95 s, for 256 tiles, and it is wrong once a tree falls.

In the test, 16 of 16 arrive in the meadow, wood, street, hills, and at the lake shore. At the river 12 of 16 do: four go on along the bank.

## Cost

Physics tick with enemies fighting in the meadow, headless, median: none 0.12 ms, 10 awake 0.97, 20 awake 2.00, 40 awake 4.35, 200 asleep 0.16. The aim of 1.5 ms for 20 is missed; about half of it is move_and_slide.

Frame at 1600 x 900 on a GTX 1660 SUPER, 5 m away in the world, all fighting. Another program used the graphics card, so compare only with the empty view, 21.6 to 22.3 ms:

| In view | Frame | More than the empty view |
|---|---|---|
| 1 elite | 22.6 ms | 0.5 ms |
| 4 elites | 23.8 ms | 1.7 ms |
| 8 elites | 25.3 ms | 3.3 ms |
| 20 armed troopers | 23.7 ms | 1.8 ms |
| Sovra, 2 elites, 10 troopers | 24.1 ms | 2.4 ms |

Limits that follow: cloth and hair move only on the two nearest bodies within 14 m; clips run at 20 steps per second beyond 24 m and stop out of view; enemies beyond 75 m sleep when calm.

## How to add an enemy in ten steps

placeholders/hound.tres was made this way.

1. Copy the file in resources/enemies/placeholders that is nearest to it, and give it a new id and display_name.
2. Choose rank, family, role, and size. Add a new class only if several enemies will share it.
3. Set habitats, hours, and weathers.
4. Set health and daze_limit for level 1, before the rank. Troopers have 45 to 65.
5. Set walk_speed and run_speed, then senses, lose_range, and leash.
6. Write two to four attacks: one common, one that closes the distance, and one with a cooldown. Check that each tells the player what to do.
7. Keep scene_path on placeholder_enemy.tscn for shapes. For a character use character_enemy.tscn, model_path, and weapon, and name a swing of that weapon in each attack. Give the weapon's owner a tone in resources/effects/palette.tres.
8. Run the test part data and correct what it names: godot --headless --fixed-fps 60 --path . --script res://tests/godot/enemy_tests.gd -- data
9. Add it to the rows or to a camp of the test ground, press F3, and fight it.
10. Put it into an EnemyCamp, and add its file to tools/validate_project.py.

## Known gaps

- No clip yet for a dazed body (it crouches), an order (the pose of verdict), side steps, blocking with the shield, or catching the ring.
- Enemies have no recordings of their own; they use the game's combat sounds.
