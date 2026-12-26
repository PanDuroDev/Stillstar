# Combat

Six weapons share one set of rules: a sword (Pulse Cutter), a greatsword (Jet Saw), a pistol (Pulse Box), a rifle (Pulse Rail), a sniper (Pulse Lance), and a spear. Bare hands fight too. Controls are in docs/input_map.md.

## How it plays

- **Light combo.** Three hits, each made from the next part of one clip. A press up to 0.3 s early is remembered, and the next hit stays available for 0.7 s after the last one.
- **Heavy.** A lunge into a wide cut with the sword, a smash from above with the greatsword. Hold to charge for up to 0.9 s, for 1.8 times the damage. Heavy blows interrupt an enemy's attack.
- **Running or dodge attack.** A rushing cut.
- **In the air.** Up to three light hits in one jump, which hold the player level with the target. A heavy press, or a fourth light one, is a falling attack: the pose is held until the feet touch the ground, and the blow strikes everyone near it, up to 1.8 times harder from 10 m.
- **Dodge.** 0.42 s, safe for the first 0.32 s, and it cancels anything except an ultimate. Two in a row, then a 0.9 s rest, and one in each jump. It works with empty hands too. A dodge that is not ready leaves the attack alone.
- **Dodge near an enemy.** With a target, or with a raised gun, she keeps facing it: a step to either side, or a hop back, which is also what a dodge without a direction does. The hop covers 80% of the way.
- **Guard.** Held, with a sword, the greatsword, or the spear, and only on the ground. A blow from the front 75 degrees loses three quarters of its damage and does not stagger her. One that comes in the first 0.2 s after the guard went up is a parry and throws the weapon of the other aside. A heavy blow drives her back a step behind the guard. It does nothing against a blow from behind.
- **Knocked down.** A blow of the strongest kind that pushes at least 12 m/s throws her on her back. Nothing hurts her until she stands again, and a dodge brings her up early.
- **Bare hands.** An attack without a weapon raises the fists for 5 s: three light blows, and a heavy one.
- **Perfect dodge.** Avoiding a blow within 0.24 s of the press slows enemies to 15% for 1.1 s. An attack in that time is a safe counter with 1.8 times the damage.
- **Parry.** A golden ring closes on an enemy before its blow. A melee hit while the ring is bright turns the blow aside and adds much daze.
- **Daze.** Every hit fills the bar under the target's health. A full bar leaves it open for 5 s, and it then takes 1.5 times the damage.
- **Ultimate.** Hits charge energy. At 100 it buys a finisher, or a burst of automatic fire that costs no rounds.
- **Guns.** From the hip, shots lean towards a target near the middle of the view. Aiming moves the camera to the shoulder and turns it onto the target the gun was leaning towards; moving the mouse firmly ends that. From then on shots follow the crosshair, and one within 1.3 degrees of a target still finds it. The crosshair is red on a target. Locking on keeps the crosshair there. The view sinks back after the kick of a shot. Spread grows with each shot. The head is a weak point. An empty gun reloads by itself, and there is no limit on magazines.
- **Sniper.** Five heavy rounds, slow to fire, and poor from the hip. Aiming puts the eye to the scope: the place under the crosshair stays, the wheel changes between 4x and 8x, and the look slows down with the magnification. Standing still for 0.9 s focuses the shot: 1.8 times the damage, enough force to interrupt an attack, and it passes through two targets. Walking loses the focus. The head takes 2.5 times the damage, and aim assistance is almost off.
- **Player.** 100 health, healing after 5 s without damage. A fallen player returns at the spawn point.

A jump or a change of weapon can cut an attack short once its next hit is open. Weapons are put away in water, on a climb, and on a seat. They form where they hang, the blade at the hip and the long ones on the back, wait there until the hand has them (`draw_frame` in the weapon data), and go back there before they break up. Whoever strikes, aims, or guards has the weapon at once.

Enemies and their attacks are described in [enemies.md](enemies.md).

## How it is built

| Part | Responsibility |
|---|---|
| resources/combat/*.tres | Every number of a weapon: WeaponData, with an AttackData for each melee attack |
| scripts/combat/player_combat.gd | Which action runs, the waiting command, targets, dodge, energy |
| scripts/combat/melee_strike.gd | One melee attack: path, reach, cutting, hit stop, trail |
| scripts/combat/gunplay.gd | Raising, aiming, firing, reloading, the magazine |
| scripts/combat/scope_view.gd | The picture in the scope; it also hides the player from the eye at the glass |
| scripts/combat/damageable.gd | Health and daze of anything that can be hit; a child node named Damageable |
| scripts/combat/pose_overlay.gd | Lays a weapon clip over the arms or upper body and points the gun |
| scripts/player/look_pose.gd | Turns the head, chest, and a lowered gun towards the view, within a body's limits |
| scripts/player/pose_inertia.gd | Carries the speed of the last pose into the next clip, so a change of clip is never a cut |
| scripts/player/body_motion.gd | Fits the clip to the ground, walls, acceleration, and blows (docs/body_motion.md) |
| scripts/player/turn_steps.gd | Keeps the feet on the ground and lets them step when a standing character turns round to the view |
| scripts/combat/clip_sampler.gd | Where a bone is at any moment of a clip |
| scripts/combat/combat_effects.gd, slash_trail.gd, combat_hud.gd | Flashes, sounds, trails, and the interface; see [interface.md](interface.md) |
| scripts/combat/strike_effects.gd, swing_arc.gd, after_image.gd | The picture and camera of strong blows, falls, dodges, and sprinting |
| scripts/player/camera_motion.gd | Shakes, pushes, and zooms laid over the finished camera |
| scripts/combat/training_sentinel.gd | A machine that the tests of combat strike; none stands in the world |

Decisions worth knowing:

- **Attack movement belongs to the clip.** tools/fit_character_motion.gd takes the hips' ground path out of each attack and stores it as `travel` metadata. MeleeStrike drives the body along it, so the feet do not slide, and stretches it within `reach_assist` so the blade meets the target.
- **The blade is tested between ticks.** Four positions per physics tick come from the clip itself, not from the drawn skeleton, so a fast cut cannot skip a target at a low frame rate.
- **Only the last cut of a blow stops the picture in full;** the ones before it stop it for 30% of the time (MeleeStrike.EARLY_STOP).
- **A strong blow that `lunges`** has its own path made longer or shorter, so that the blade meets the target. The view closes in while the body gathers and opens as the blow is let go.
- **Hit stop holds only the two fighters.** Engine.time_scale stays at 1. CombatClock slows only enemies.
- **Bullets use two rays.** The camera's ray finds the point under the crosshair. A second ray leaves the muzzle towards it, so cover between the two counts.
- **Final poses exist only in `skeleton_updated`.** Outside that signal the skeleton reports the pose without the overlay, so the magazine follows the hand from there.
- **A scope is data.** Any WeaponData with `scope_zooms` gets one. ThirdPersonCameraRig moves the eye while the picture blinks dark, and CameraMotion.calm shrinks shakes by the magnification.
- **A gun may have a breech.** A mesh whose name begins with "breech" slides back after each shot, as "magazine" leaves in a reload.
- Physics layer 1 is the world and the player; layer 3 is combat targets.

## Stones and dust

`StoneBreaker` finds stones at run time: the `Rock*` bodies under a region's PropsRoot, and every
body in the group `breakable_stone`. Pebbles break at once, boulders after a few hits, and great
outcrops only chip. A body may carry `stone_toughness` (float) and `stone_color` (Color) as
metadata. A blow knocks off the corner it lands on, and the last one splits the stone around the
point of impact: `MeshSolid` cuts the mesh by planes, and `BackgroundCuts` does it on other threads.
The pieces are 54 pooled bodies in `StoneChunks`; a broken stone stays broken until the
scene is loaded again.

`TreeFeller` fells trees and cacti. It takes the struck instance out of the terrain in memory only,
cuts the trunk at the height and slope of the last blow, and leaves the lower part as a stump.
Trees of twice the ordinary scale only chip. Everything stands again when the scene is loaded anew.

`GroundKind` names the ground: grass, soil, rock, snow, sand, or red rock from the terrain's
texture, and concrete for any body in the group `concrete`. `DustRecipe` holds one look for each,
and `GroundDust` shows it from a fixed pool for steps, landings, dodges, slams, and bullets. No
dust rises under water. Each emitter keeps one mesh, because a change of mesh stalls the frame.

## Camera motion

Three tools, and each means one thing. A shake says that something was struck, a push says which way, and a zoom says force (narrower) or speed (wider).

| Moment | Shake | Push | Zoom |
|---|---|---|---|
| Light hit | barely | 3.5 cm along the blow | |
| Heavy or charged hit | clear | 9 cm along the blow, more with charge | narrows |
| Swing that meets nothing | none | none | strong blows narrow a little |
| Holding a charge | a growing tremor | | a tap when full |
| Blade or falling attack on the ground | large | down | narrows; a fall widens first |
| Shot | none | straight back | widens a little |
| Being hurt | grows with the damage | the way the blow went | |
| Parry | clear | away from the clash | narrows |
| Perfect dodge | none | | closes in while time slows |
| Dodge, sprint | none | the camera lags behind | widens |
| Landing | only from a real fall | down | |
| A machine's slam nearby | weakens from 4 m to 22 m | | |

- The size of a shake is the square of its strength, so light hits stay quiet and heavy ones stand out.
- Shakes follow smooth noise, not random jumps. They mostly turn and roll the view and hardly move it.
- They are applied after Phantom Camera, and `aim_ray()` reads the camera without them, so a shake never moves a shot.
- `motion_amount` on CameraRig scales all of it; 0 keeps the view still for players it makes sick. The setting FLASHES covers the flashes and speed strokes.

To add a target, give a physics body on layer 3 a Damageable child and the group `combat_target`. To add a weapon, create a WeaponData resource and append it to the Combat node in player.tscn.

## Drawn effects

- [effects.md](effects.md) describes the shapes, the one palette, the reserved colours, and the limits.
- A struck machine turns violet for an instant, so the bright shapes stand out on its white body.
- Weapons form tile by tile from the grip and catch the light once. The one that is put away lets go of the hand and breaks up. weapon_forming.gdshaderinc holds the edge that both share.

## Sounds

tools/build_sounds.py synthesizes every sound; nothing is sampled. Its recipes stack struck bodies, moving air, and noise, and run through SoundCraft for tone and compression. The layered ones (sound_layers.py) give each stem a track and a chain of its own there:

    python tools/build_sounds.py --soundcraft path/to/soundcraft-cli [name ...]

- A blow is a stack: a crack that says when, a body that says how heavy, and a low thump. A gun adds its mechanism and an energy discharge.
- The files have no room in them. SoundSpace feels for the place around the camera and sends every sound of the world to the reverb of that land; after loud sounds SoundBank also plays tail_<land>. See [sound.md](sound.md).
- The air of an area is a loop of what never stops, and calls placed by chance 14 to 45 m around the player every 2 to 7 seconds: gusts, cracking ice, breaking waves, groaning metal. Animals are never part of the air: each is heard from its own place (see [wildlife.md](wildlife.md)). Two areas cross over in 4 seconds at equal power.
- Water is made of bubbles, whose pitch is 3.26 / radius in metres. Falling in, climbing out, wading, and swimming have their sounds, and WaterSound follows the nearest river, with one voice to each side of the ear, and the nearest waterfall.
- The pitch of a swing is that of real air vortices, 0.2 x speed / thickness, so the thick greatsword sounds lower than the sword.
- Sounds that repeat have 3 to 6 takes. SoundBank never plays the same take twice in a row, and shifts pitch by up to 4.5% and level by up to 1.2 dB.
- Files are levelled by loudness (the loudest 400 ms, ITU-R BS.1770), not by peak. LOUDNESS in the tool is the game's mix; the volumes in the scripts only follow force and gait.

The four sides of the game, their levels, the buses, and how to add a sound are in [sound.md](sound.md).

## Sources

The rules follow published descriptions of anime action games, not their code or assets. The numbers are this project's own.

- Hit stop and input buffering: https://library.keqingmains.com/combat-mechanics/frames
- Cancel windows: https://www.gamedeveloper.com/game-platforms/combat-canceled-i-god-of-war-i-action-game-design
- Daze, perfect dodge, and counter: https://www.pocketgamer.com/zenless-zone-zero/combat-guide
- Closing ring and parry: https://www.pcinvasion.com/how-to-lock-on-counterattack-parry-and-dodge-in-wuthering-waves/
- Tracing a blade between frames: https://forums.unrealengine.com/t/using-line-trace-as-hit-detection-problem-between-frames/43925
- Bending an attack's path to its target: https://dev.epicgames.com/documentation/en-us/unreal-engine/motion-warping-in-unreal-engine
- Aiming through a third-person camera: https://forum.godotengine.org/t/aiming-at-the-3d-coordinate-of-where-the-aiming-reticle-is-pointing-at-in-3rd-person/54328

- Falling attacks: https://genshin-impact.fandom.com/wiki/Normal_Attack
- Crescents and shockwaves: https://forums.unrealengine.com/t/mythforge-games-anime-sword-slashes-vfx/2880205 and https://80.lv/articles/004adk-crocowarrior-vfx-breakdown
- Copies left by a dodge: https://forums.unrealengine.com/t/mythforge-games-dash-blink-vfx/2874107
- Shake from the square of trauma: https://gdcvault.com/play/1023146/Math-for-Game-Programmers-Juicing and https://kidscancode.org/godot_recipes/3.x/2d/screen_shake/
- Light hits barely shaking: https://dev.to/saltmire/godot-4-screen-shake-and-hit-stop-in-one-script-11eh
- Shapes and distance of an impulse: https://docs.unity3d.com/Packages/com.unity.cinemachine@2.9/manual/CinemachineImpulseSource.html
- Turning camera motion down: https://learn.microsoft.com/en-us/gaming/accessibility/xbox-accessibility-guidelines/117

## Tests

    godot --headless --fixed-fps 60 --path . --script res://tests/godot/combat_tests.gd
- Layers of a weapon's sound: https://violetrecording.com/how-to-design-weapon-sounds/ and https://splice.com/blog/design-weapon-sound-video-games/
- Tones of a blade in the air: https://qmro.qmul.ac.uk/xmlui/bitstream/123456789/25915/1/Selfridge%20REAL-TIME%20PHYSICAL%202017%20Published.pdf
- Reverberation measured in a forest: https://eprints.whiterose.ac.uk/id/eprint/78001/
- Reflections indoors and outdoors: https://www.production-expert.com/production-expert-1/creating-believable-outdoor-reverbs-in-post
- Bubbles: https://research.cs.cornell.edu/Sound/bubbles/bubbles.pdf
- Loudness and true peak: https://www.itu.int/dms_pubrec/itu-r/rec/bs/R-REC-BS.1770-5-202311-I!!PDF-E.pdf
