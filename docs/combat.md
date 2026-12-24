# Combat

Four weapons share one set of rules: a sword (Pulse Cutter), a greatsword (Jet Saw), a pistol (Pulse Box), and a rifle (Pulse Rail). The spear is left out on purpose. Controls are in docs/input_map.md.

## How it plays

- **Light combo.** Three hits, each made from the next part of one clip. A press up to 0.3 s early is remembered, and the next hit stays available for 0.7 s after the last one.
- **Heavy.** Hold to charge for up to 0.9 s, for 1.8 times the damage. Heavy blows interrupt an enemy's attack.
- **Running or dodge attack.** A rushing cut.
- **Dodge.** 0.42 s, safe for the first 0.32 s, and it cancels anything except an ultimate. Two in a row, then a 0.9 s rest.
- **Perfect dodge.** Avoiding a blow within 0.24 s of the press slows enemies to 15% for 1.1 s. An attack in that time is a safe counter with 1.8 times the damage.
- **Parry.** A golden ring closes on an enemy before its blow. A melee hit while the ring is bright turns the blow aside and adds much daze.
- **Daze.** Every hit fills the bar under the target's health. A full bar leaves it open for 5 s, and it then takes 1.5 times the damage.
- **Ultimate.** Hits charge energy. At 100 it buys a finisher, or a burst of automatic fire that costs no rounds.
- **Guns.** From the hip, shots lean towards a target near the middle of the view. Aiming moves the camera to the shoulder and follows the crosshair exactly. Spread grows with each shot. The head is a weak point. An empty gun reloads by itself, and there is no limit on magazines.
- **Player.** 100 health, healing after 5 s without damage. A fallen player returns at the spawn point.

There are no attacks in the air. Weapons are put away in water and in developer flight.

## How it is built

| Part | Responsibility |
|---|---|
| resources/combat/*.tres | Every number of a weapon: WeaponData, with an AttackData for each melee attack |
| scripts/combat/player_combat.gd | Which action runs, the waiting command, targets, dodge, energy |
| scripts/combat/melee_strike.gd | One melee attack: path, reach, cutting, hit stop, trail |
| scripts/combat/gunplay.gd | Raising, aiming, firing, reloading, the magazine |
| scripts/combat/damageable.gd | Health and daze of anything that can be hit; a child node named Damageable |
| scripts/combat/pose_overlay.gd | Lays a weapon clip over the arms or upper body and points the gun |
| scripts/combat/clip_sampler.gd | Where a bone is at any moment of a clip |
| scripts/combat/combat_effects.gd, slash_trail.gd, combat_hud.gd | Flashes, sounds, trails, and the interface |
| scripts/combat/training_sentinel.gd | A machine to practise on; three stand north of the spawn point |

Decisions worth knowing:

- **Attack movement belongs to the clip.** tools/fit_character_motion.gd takes the hips' ground path out of each attack and stores it as `travel` metadata. MeleeStrike drives the body along it, so the feet do not slide, and stretches it within `reach_assist` so the blade meets the target.
- **The blade is tested between ticks.** Four positions per physics tick come from the clip itself, not from the drawn skeleton, so a fast cut cannot skip a target at a low frame rate.
- **Hit stop holds only the two fighters.** Engine.time_scale stays at 1. CombatClock slows only enemies.
- **Bullets use two rays.** The camera's ray finds the point under the crosshair. A second ray leaves the muzzle towards it, so cover between the two counts.
- **Final poses exist only in `skeleton_updated`.** Outside that signal the skeleton reports the pose without the overlay, so the magazine follows the hand from there.
- Physics layer 1 is the world and the player; layer 3 is combat targets.

To add a target, give a physics body on layer 3 a Damageable child and the group `combat_target`. To add a weapon, create a WeaponData resource and append it to the Combat node in player.tscn.

## Sounds

tools/build_combat_sounds.py synthesizes every sound from noise and sine waves. Replace a file in assets/audio/combat/ to change one.

## Sources

The rules follow published descriptions of anime action games, not their code or assets. The numbers are this project's own.

- Hit stop and input buffering: https://library.keqingmains.com/combat-mechanics/frames
- Cancel windows: https://www.gamedeveloper.com/game-platforms/combat-canceled-i-god-of-war-i-action-game-design
- Daze, perfect dodge, and counter: https://www.pocketgamer.com/zenless-zone-zero/combat-guide
- Closing ring and parry: https://www.pcinvasion.com/how-to-lock-on-counterattack-parry-and-dodge-in-wuthering-waves/
- Tracing a blade between frames: https://forums.unrealengine.com/t/using-line-trace-as-hit-detection-problem-between-frames/43925
- Bending an attack's path to its target: https://dev.epicgames.com/documentation/en-us/unreal-engine/motion-warping-in-unreal-engine
- Aiming through a third-person camera: https://forum.godotengine.org/t/aiming-at-the-3d-coordinate-of-where-the-aiming-reticle-is-pointing-at-in-3rd-person/54328

## Tests

    godot --headless --fixed-fps 60 --path . --script res://tests/godot/combat_tests.gd
