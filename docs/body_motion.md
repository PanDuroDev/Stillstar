# Body motion

A clip is made on a flat floor, at one speed, with nobody pushing. Two skeleton modifiers make up the difference while the game runs. Both work on the player, the enemies, and the characters in conversations.

| Script | Does |
| --- | --- |
| scripts/player/pose_inertia.gd | Changes from clip to clip |
| scripts/player/body_motion.gd | Fits the played clip to the place and to the forces on the body |

They run in this order: PoseInertia, PoseOverlay, LookPose, TurnSteps, BodyMotion, and the cloth last.

## What it does

| Part | When | How |
| --- | --- | --- |
| Change of clip | always | The new clip starts at once. The gap to the old pose, and its speed, die out as a critically damped spring. |
| Feet | on the ground | Each foot looks for its own ground with a ray and tilts with it, up to 32 degrees. |
| Hips | on the ground | They come down until the lower foot reaches its ground, and follow a stair smoothly although the body climbs it in one frame. |
| Planted foot | walking and running | It stays where it landed until the body has left it 28 cm behind. |
| Stride | walking and running | Part of a change of speed goes into longer steps, the rest into faster ones. |
| Lean | on the ground | tan(lean) = acceleration / gravity, up to 9 degrees ahead and 11 to the side. |
| Steps aside | walking and running with a raised gun | The hips take 30% of the angle and the soles 60%, and the chest turns back against them. Beyond 100 degrees the gait runs backwards. |
| Slope | walking and running | The trunk leans into it and the head stays level. |
| Blow | when struck | The spine bends the way the blow goes and swings back. |
| Breath | after effort | Faster and deeper while tired, calmer with time. |
| Hand | beside a wall, calm, with a free hand | The palm lies on the wall and the fingers open. |
| Hand | a door is opened or shut | It goes round the handle for half a second, 50 cm from the shoulder at most; for one farther than 42 cm the chest leans along. With a weapon it is the left one. |

`freedom` turns the parts off that would spoil a blow or an aimed gun. Feet and hips stay on.

## Where it comes from

- Unreal Engine, [Pose Warping](https://dev.epicgames.com/documentation/en-us/unreal-engine/pose-warping-in-unreal-engine): stride warping with the hips pulled down, and slope warping.
- Unreal Engine, FootPlacementPelvisSettings in the API reference: a largest offset for the hips, and feet that lock. The page that explains the method was empty when we read it, so the method here is our own.
- Daniel Holden, [Spring-It-On](https://theorangeduck.com/page/spring-roll-call): the springs, and clip changes that keep the speed.
- Daniel Holden, [Motion-Matching](https://github.com/orangeduck/Motion-Matching): a contact that locks and lets go, and the bend of a leg by two bones.
- P. E. di Prampero and others, Journal of Experimental Biology 208 (2005), 2809: a runner who gains speed leans as if on a slope, by the ratio of acceleration to gravity.

## What is tuned by eye

Timing of a start, a stop, a turn, and a landing follows measurements: weight shift and first step ([PMC7862204](https://pmc.ncbi.nlm.nih.gov/articles/PMC7862204/)), a sprint turned by 180 degrees ([PMC9474351](https://pmc.ncbi.nlm.nih.gov/articles/PMC9474351/)), and the knees of a landing ([PMC7126243](https://pmc.ncbi.nlm.nih.gov/articles/PMC7126243/)). The heights of a climb and the zones of a step aside start from the open source project ALS-Refactored.

No source gave usable numbers for draws, guards, sideways dodges, entrances, dizziness, a hand on a ledge, or the way into water. Those are tuned by eye.

No source we could read gives these numbers, so they were picked by looking and by the tests: the share of a slope the trunk takes (0.4) and its limit, the limits of the lean and the point it turns about, all half-lives, the bend of a blow, the depth and rate of a breath, the reach to a wall, and how a change of speed is split between longer and faster steps. Studies do say that the trunk leans further ahead on a steeper slope, but we found only their summaries, without degrees.

## Cost and tests

BodyMotion takes about 0.08 ms for a character and PoseInertia almost nothing, measured on the development computer.

    godot --headless --fixed-fps 60 --path . --script res://tests/godot/body_motion_tests.gd

The suite stands and runs the real player on a floor, a slope, and stairs, beside a wall, and under a blow.
