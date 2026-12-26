# Enemies

Files describe an enemy and shared code runs it. They live in the camps of the open world, and scenes/enemies/enemy_test_ground.tscn shows every kind side by side. F3 (show_enemies, debug builds) shows state, senses, turns, and budget.

## Parts

| Part | Responsibility |
|---|---|
| EnemyData | One enemy: classification, home, body, senses, attacks, model, and weapon |
| EnemyRank, EnemyFamily, EnemyRole, EnemySize | What all enemies of a class share |
| EnemyAttack | One attack: when it is chosen, its warning, its blow, and the answers to it |
| EnemyScaling | The only formula for level and rank |
| Enemy | The body: its blows, what happens when it is hit, and what its mind may ask and order |
| EnemyMind, ai/trees, ai/tasks | What it does next: a LimboAI state machine with two behaviour trees |
| EnemyManner | How it fights beyond its attacks: stalks, mocks, stands its ground |
| EnemySenses, EnemyMover | Sight, hearing, and the last trace; steering, cover, falling, flying |
| CampGround | A camp as those who live there know it: gates, posts, rounds, cover |
| EnemyDirector | Turns, calls, sleep, the budget, and the pool |
| EnemyCamp, EnemyGroup, EnemySpawner | Who lives together, and where and when they appear |
| WorldCamps | Fills the camps of the open world from one table |
| EnemyShot, EnemyPatch, EnemyWarning | A projectile, ground that goes on hurting, the sign and the place of a coming blow |
| CharacterEnemy, PlaceholderEnemy | The looks: a character with a weapon, or plain shapes |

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

## The mind

[LimboAI](addons.md) runs it. EnemyMind is a LimboHSM that thinks ten times a second, and at once when something happens. Two of its states run a behaviour tree; the parts of a blow and its answers are plain states, because their times are the data's and nothing may choose in between.

| Tree | Branches, the first that applies wins |
|---|---|
| ai/trees/calm.tres | Shelter from a shot from nowhere; look at somebody; search a trace; go home; stand, stroll, or chat |
| ai/trees/fight.tres | Give up; flee; hop from a heavy blow; take cover; seek the lost player; strike; guard the leader; come near; wait for a turn |

All enemies share both trees. What differs is data: attacks, role, and rank as before, and the manner in resources/enemies/manners. A task in ai/tasks holds a few lines and calls Enemy; a rule that needs several enemies at once is in EnemyDirector.

Enemy.state names what others may see. state_changed tells of it, and gestured(gesture, seconds) of a small thing to show meanwhile.

| State | Meaning |
|---|---|
| RESTING, PATROLLING | At its post; on a stroll or its rounds |
| NOTICING | Looks towards a sound or somebody, and grows sure of it |
| SEARCHING | Goes to the last trace and looks about in three places |
| ALARMED | Shot at from beyond its reach: runs behind cover and stays down |
| RETURNING | Walks home, and is healed there |
| DEAD | |
| CHASING, CIRCLING, KEEPING_AWAY | Comes near, waits for its turn, keeps its distance |
| TAKING_COVER, FLANKING, DODGING, TAUNTING | Breaks the line of sight, runs to the blind side, hops from a blow, mocks |
| WARNING, STRIKING, RECOVERING | The three parts of a blow |
| STAGGERED, OPEN | Shaken; dazed |
| FLEEING | Its family is afraid |

| Gesture | Told when |
|---|---|
| guard | It waits for its turn, standing |
| look_about | At its post, and at each place of a search |
| stretch, chat | At its post, alone or with a companion |
| call | It wakes its companions; it may be running meanwhile |
| duck | It has reached its cover |
| shrink | A companion fell and it is timid |
| reload | A shooter stands after a volley: the player's opening |
| taunt | In TAUNTING; each named enemy has its own |

DODGING is a hop away from the blow. On DEAD the body falls the way it was pushed, at any distance.

- Those without a turn stand in a ring round the player: twelve places, blades 3.8 to 6 m away, shooters at the range of their shots, and a second row 1.8 m behind. Each takes the free place nearest to it, with a gap beside it while there is room, and at most half of them in the view. EnemyDirector.ring_place gives the places, and Enemy.keep_ring walks there, round the player and never through the middle.
- Whoever sets out for a blow holds its turn from then on, nobody sets out while three blades stand within 2.2 m, and one that struck lets those go first who had no turn.
- Each blow of an enemy draws in the nearest of its camp who is idle within 28 m, until eight fight. Those at the other end of a large camp stay at their posts.
- At most two search, two flank, and two guard a leader at a time; one mocks every five seconds.
- An enemy that needs two turns is let in after four seconds of asking, or a crowd of light ones would keep it out for ever.
- They come closer while the player reloads or heals, unless their manner says no.
- A companion's fall makes calm ones look, and the timid shrink back.
- To watch a mind, run the game from the editor and open the LimboAI tab of the debugger.

## Seen from afar

- Camps fill within 440 m of their edge, which is as far as the longest scope shows a person, and empty beyond 480 m.
- Calm enemies beyond 75 m sleep: they stand, and neither think nor play a clip. A scope counts as nearness, so those it shows are awake.
- A hit or a death wakes at once, at any distance. A shot that ends within 9 m of an enemy or fells a companion within 35 m alarms it when the shooter is beyond its reach.
- After fast travel all camps in reach fill before the screen opens again, even in plain view.
- The terrain has collision only some 256 m round the camera. Beyond 200 m EnemyDirector.far_ground feels for hills along a shot, which takes about 0.08 ms, and enemies stand on the terrain's height data instead of a physics body.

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

Enemies appear within 440 m of the edge of the camp, never in view nearer than 120 m, or as much farther as a scope magnifies, one at a time, only in their climate, hour, and weather, and within a budget of 40 in the whole world.

A camp's entry may carry gates, posts, patrol, rounds, and cover ([world_places.md](world_places.md)). CampGround reads them: ways in and out lead through a gate, sentries look where their post looks, and strollers walk the patrol. Without them an enemy walks round its post and finds cover with rays.

### In the open world

Actors/WorldCamps in the world scene fills every camp. resources/world/camp_enemies.json says who lives where: for each place of [world_places.md](world_places.md) a level and its members in the order of the place's points, the leader first. An empty name leaves a point free. To change a camp, change its row and run tests/godot/world_camps_tests.gd. leave_out keeps somebody whom the story has beaten away from her camp, and call_back brings her again; [quests.md](quests.md) uses both.

- Each elite and Sovra leads exactly one camp; all others hold only troopers:

| Fighter | Camp | Level |
|---|---|---|
| Noct, at night | Millfield Camp | 2 |
| Mirage | Sunscar Yard | 3 |
| Vesk | Mossgate | 4 |
| Thorn | Owl Post | 5 |
| Wisp | Driftwood Camp | 5 |
| Rook | Rime Yard | 5 |
| Cinder | Kiln Post | 7 |
| Sovra | Her stronghold | 9 |

- The number is the camp's strength. Only Longgrass Yard, the first fight, has fewer: four of level 1.
- Levels rise with the distance from the house, and the stronghold has the highest.
- Riflemen stand on the towers and lancers at the gate.
- The spawner of a camp is named after its place, such as Actors/WorldCamps/leader_1536_-1000.

## Movement

Enemies steer locally with short rays and follow a wall with one hand on it. A baked navigation mesh was measured and rejected: for a tile of 128 m, reading the scene held the main thread for 1.26 to 1.41 s and baking took 0.45 to 0.95 s, for 256 tiles, and it is wrong once a tree falls.

In the test, 16 of 16 arrive in the meadow, wood, street, hills, and at the lake shore. At the river 12 of 16 do: four go on along the bank.

## Cost

Physics tick with enemies fighting in the meadow of the open world, headless, median, on a busy computer. The old states and the LimboAI mind cost the same within the noise:

| Awake | Before | With LimboAI, two runs |
|---|---|---|
| 0 | 0.71 ms | 0.72, 0.80 ms |
| 10 | 4.34 ms | 3.70, 3.96 ms |
| 28 | 7.13 ms | 6.17, 7.88 ms |

Camps fill from 440 m instead of 150 m, and their people sleep there, with every loop of their nodes switched off. The 17 of the stronghold, all in view from 250 m, add 0.2 ms to a frame at 1600 x 900 on a GTX 1660 SUPER; before their skeletons and minds slept too it was 2.6 to 2.9 ms. Two smaller camps, six people, add 0.05 ms of drawing.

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
6. Choose a manner, or write one if it should carry itself like nobody else. Then write two to four attacks: one common, one that closes the distance, and one with a cooldown. Check that each tells the player what to do.
7. Keep scene_path on placeholder_enemy.tscn for shapes. For a character use character_enemy.tscn, model_path, and weapon, and name a swing of that weapon in each attack. Give the weapon's owner a tone in resources/effects/palette.tres.
8. Run the test part data and correct what it names: godot --headless --fixed-fps 60 --path . --script res://tests/godot/enemy_tests.gd -- data
9. Add it to the rows or to a camp of the test ground, press F3, and fight it.
10. Put it into an EnemyCamp or a row of resources/world/camp_enemies.json, and add its file to tools/validate_project.py.

## Known gaps

- No clip yet for side steps.
- The fallen come back after their rank's time, Sovra and the elites too: the game does not remember who was beaten.
