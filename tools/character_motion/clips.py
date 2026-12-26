"""Recipes for the character's animations.

The performance comes from an animator: Quaternius' two CC0 libraries. The recipes choose, cut,
and join clips, and add what this character and each weapon need. See moves.py for the tools.
"""

import numpy as np

import body
import gait
import hands
import holds
import joints
import moves as mv
import places
import rig
import stage
import states
import strong
import travel
from library import PARENT, inv, mul, resample, rotate, slerp, turn, unit
from moves import X, Y, Z

# The gait speeds that scripts/player/player_animator.gd plays these clips at.
SPEEDS = {**{name: g["speed"] for name, g in gait.GAITS.items()}, "Crouch_Fwd": 0.63}
LOOSE = {"Hand.L": 2.5, "Hand.R": 2.5, "Index1.L": 4, "Index1.R": 4, "Middle1.L": 4, "Middle1.R": 4,
         "Ring1.L": 4, "Ring1.R": 4, "Little1.L": 5, "Little1.R": 5}


def clip(name, motion, weapon="", loop=False, note="", hits=0, **extra):
    if weapon and hits:
        turned, grip = mv.held(motion, weapon)
        motion = mv.keep_out(motion, "L", (extra.get("held", turned), grip))
    motion = mv.plant(motion)
    if weapon in mv.TIP and "held" not in extra:
        motion = mv.clear_ground(motion, weapon)
    if weapon:
        turned = extra.get("held", mv.held(motion, weapon)[0])
        axis = Z if weapon in rig.GUNS else Y
        motion = hands.close(motion, "R", weapon, rotate(turned, axis), trigger=name.endswith("Fire"))
    if weapon in mv.TIP:
        mv.firm(name, motion, weapon, turned)
    found = mv.strikes(motion, weapon, hits) if isinstance(hits, int) and hits else hits or []
    if weapon in ("sword", "greatsword"):
        mv.edge_first(name, motion, weapon, turned, found)
    return dict(name=name, motion=motion, weapon=weapon, loop=loop, note=note, hits=found, **extra)


def movement(lib):
    """Standing, gaits, landings, and strokes, with the face lifted and looser hands."""
    lib = {**lib, "Swim_Fwd": mv.smooth_loop(lib["Swim_Fwd"], 2)}
    made = []
    for name, up, still, note in (
        ("Idle", 9, 0, "Same stance, eyes forward"),
        ("Walk", 9, 0.4, "Built by gait.py"),
        ("Jog_Fwd", 9, 0.4, "Built by gait.py"),
        ("Sprint", 8, 0.4, "Built by gait.py"),
        ("Crouch_Idle", 24, 0, "Same crouch, looks ahead instead of down"),
        ("Crouch_Fwd", 24, 0.4, "Same crouch, looks ahead instead of down"),
        ("Jump_Land", 6, 0, "Same landing"),
        ("Swim_Fwd", 0, 0, "Same stroke with looser hands"),
        ("Swim_Idle", 4, 0, "Same tread with looser hands"),
    ):
        m, loop = lib[name], name != "Jump_Land"
        m = mv.gaze(m, up, still)
        m = mv.drag(m, LOOSE, loop)
        if name == "Crouch_Fwd":
            m, _pace = mv.even_pace(m)
        grounded = not name.startswith("Swim")
        speed = SPEEDS.get(name, 0)
        made.append(clip(name, m, loop=loop, note=note, speed=speed) if grounded else dict(
            name=name, motion=m, weapon="", loop=loop, note=note, hits=[]))
    air = mv.drag(jump(lib), LOOSE, False)
    made.append(dict(name="Jump", motion=air, weapon="", loop=True, note="Rises, hangs, falls; see jump()", hits=[]))
    # From a small height the knees give half as much, and she is up again in half the time.
    deep = made[[c["name"] for c in made].index("Jump_Land")]["motion"]
    soft = mv.retime(deep, (0, 0), (6, 9), (14, 28), (40, len(deep) - 1))
    end = mv.hold(deep, len(deep) - 1, len(soft))
    away = mv.curve(len(soft), (0, 0.35), (5, 0.55), (len(soft) - 1, 0.55))
    made.append(clip("Jump_Land_Soft", mv.between(soft, end, away), note="The same landing, half as deep"))
    return made


# Frames of "Jump": it leaves the ground, is highest, and has straightened its legs for the ground.
# From there to the end it only sways, for as long as the fall lasts.
JUMP_TOP, JUMP_FALL, JUMP_SWAY = 31, 66, 60


def jump(lib):
    """The whole flight in its own time: gravity alone decides how fast a jump goes by."""
    source = lib["Jump_Start"]
    n = JUMP_FALL + JUMP_SWAY + 1
    m = mv.retime(source, (0, 6), (12, 12), (JUMP_TOP, 24), (JUMP_FALL - 14, 50), (JUMP_FALL, 60), (n - 1, 60))
    calm = mv.hold(lib["Idle"], 0, n)
    # The library spreads the arms like wings. Here they swing up, and open only for balance in the fall.
    m = mv.mix(m, calm, mv.ARM["L"] + mv.ARM["R"], mv.curve(n, (0, 0.2), (JUMP_TOP, 0.5), (JUMP_FALL, 0.4), (n - 1, 0.4)))
    m = mv.twist(m, X, mv.curve(n, (0, -4), (JUMP_TOP, 9), (JUMP_FALL, 5), (n - 1, 5)))
    m = mv.gaze(m, mv.curve(n, (0, 12), (JUMP_TOP, 6), (JUMP_FALL, -6), (n - 1, -6)))
    sway = 2 * np.pi * np.maximum(np.arange(n) - JUMP_FALL, 0) / JUMP_SWAY
    for side, sign, late in (("L", 1, 0.0), ("R", -1, 1.1)):
        beat = np.sin(sway + late) - np.sin(late)
        m = mv.lean(m, "UpperArm." + side, Z, sign * (mv.curve(n, (0, 0), (JUMP_TOP, 0), (JUMP_FALL, 13), (n - 1, 13)) + 6 * beat))
        m = mv.lean(m, "UpperLeg." + side, X, 4 * sign * beat)
        m = mv.lean(m, "LowerLeg." + side, X, 5 * (np.sin(sway + late - 0.8) - np.sin(late - 0.8)))
    return m


def fall_down(lib):
    """Falls on the back. Once the feet leave the ground, the legs keep the animator's own angles."""
    m = lib["Death01"].copy()
    places, free = m.places(), mv.curve(len(m), (0, 0), (40, 0), (60, 1), (len(m) - 1, 1))[:, None]
    for side in "LR":
        m.feet[side] = m.feet[side] + (places["Foot." + side] - m.feet[side]) * free
    return m


def armed_run(lib, arm_clip, frame, bones, up=0.0, pace="Jog_Fwd"):
    """The jog, or a walk, with the arm or arms that carry the weapon borrowed from its stance."""
    jog = mv.gaze(lib[pace], 9, 0.4)
    pose = mv.hold(lib[arm_clip], frame, len(jog))
    # Carried weight swings less than a free arm, but it still swings.
    return mv.lean(mv.mix(jog, pose, bones, 0.8), "UpperArm.R", X, up)


def lead_in(stance, action, blend):
    """Starts an action from its stance instead of from the middle of the wind-up."""
    first = mv.hold(stance, 0, 4)
    return mv.join(first, mv.join(mv.hold(action, 0, 3), action, 1), blend)


def shoulder_carry(lib, pace="Jog_Fwd"):
    """The jog, or a walk, with a heavy blade resting on the right shoulder."""
    jog = mv.gaze(lib[pace], 9, 0.5)
    length = len(jog)
    places = jog.places()
    # The blade lies on the shoulder, so it follows the shoulder and not the hand.
    # Shoulder, blade, and hand turn as one with the chest, so the blade keeps its distance from the neck.
    sway = turn(Y, 0.3 * mv.heading(rotate(jog.rot["UpperChest"], Z)))
    rest = places["UpperArm.R"] + rotate(sway, np.array((-0.075, 0.13, 0.0)))
    along = np.broadcast_to(np.array((-0.3, 0.5, -0.82)) / np.linalg.norm((-0.3, 0.5, -0.82)), (length, 3))
    along = rotate(sway, along)
    grip = rest - along * 0.27
    other = np.broadcast_to(np.array((0.0, 0.9, 0.42)), (length, 3))
    pole = np.broadcast_to(np.array((-0.5, -1.0, 0.1)), (length, 3))
    return mv.reach(jog, "R", grip, along, other, 1.0, False, pole), mv.mul(
        mv.frames(along, other), inv(mv.frames(Y[None], Z[None])))


def unarmed(lib):
    guard = mv.hold(lib["Punch_Jab"], 0, 151)
    guard = mv.gaze(mv.overlay(guard, lib["Idle"], mv.UPPER, 1.3), 10)
    jab, cross, hook = lib["Punch_Jab"], lib["Punch_Cross"], mv.join(lib["Melee_Hook"], lib["Melee_Hook_Rec"], 6)
    # The library hook crosses in three frames; this body is small, so it reads better a little slower.
    hook = mv.retime(hook, (0, 0), (15, 12), (31, 22), (len(hook) + 8, len(hook) - 1))
    combo = mv.join(mv.join(mv.cut(jab, 4, 28), mv.cut(cross, 4, 34), 8), hook, 10)
    heavy = mv.retime(hook, (0, 0), (16, 10), (26, 12), (36, 22), (46, 28), (60, len(hook) * 0.45), (92, len(hook) - 1))
    return [
        clip("Fist_Idle", guard, loop=True, note="Guard with breathing"),
        clip("Fist_Combo", mv.gaze(combo, 8), note="Jab, cross, hook", hits=3),
        clip("Fist_Combo_Rest1", stage.settle(mv.cut(mv.gaze(combo, 8), 24, 24), guard, 24), note="The fist comes home"),
        clip("Fist_Combo_Rest2", stage.settle(mv.cut(mv.gaze(combo, 8), 54, 54), guard, 28), note="The fist comes home"),
        clip("Fist_Heavy", mv.gaze(heavy, 8), note="Loaded hook with the whole body", hits=1),
    ]


def sword(lib):
    # Leap: the ninja jump carries the body, the sword attack drives the arm and back.
    up, down = lib["NinjaJump_Start"], lib["NinjaJump_Land"]
    body = mv.join(mv.retime(up, (0, 0), (14, 8), (46, 40)), mv.retime(down, (0, 0), (10, 9), (40, 24), (74, len(down) - 1)), 8)
    length = len(body)
    rise = mv.curve(length, (0, 0), (12, 0), (30, 0.62), (42, 0.66), (54, 0), (length - 1, 0))
    ahead = mv.curve(length, (0, 0), (12, 0), (54, 1.5), (length - 1, 1.5))
    body = mv.move(body, np.stack((np.zeros(length), rise, ahead), -1))
    strike = lib["Sword_Attack"]
    arm = mv.retime(strike, (0, 0), (30, 16), (46, 18.5), (56, 29), (80, 42), (length - 1, len(strike) - 1))
    weight = mv.curve(length, (0, 0), (14, 1), (84, 1), (length - 1, 0.6))
    finisher = lead_in(lib["Sword_Idle"], mv.mix(body, arm, mv.UPPER, weight), 14)
    guard, combo = mv.gaze(lib["Sword_Idle"], 12), mv.gaze(lib["Sword_Regular_Combo"], 6)
    return [
        clip("Sword_Combo_Rest1", stage.settle(mv.cut(combo, 33, 33), guard, 34), "sword", note="Back to the guard"),
        clip("Sword_Combo_Rest2", stage.settle(mv.cut(combo, 63, 63), guard, 36), "sword", note="Back to the guard"),
        clip("Sword_Burst", strong.burst(lib, guard), "sword", note="Gathers low, then one cut with the whole body", hits=1),
        clip("Sword_Ultimate", strong.ultimate(lib, guard), "sword", note="A rush, a low turn, and the smash"),
        clip("Sword_Idle", guard, "sword", True, "Low guard"),
        clip("Sword_Run", armed_run(lib, "Sword_Idle", 0, mv.ARM["R"], 18), "sword", True, "Blade held low", speed=SPEEDS["Jog_Fwd"]),
        clip("Sword_Combo", combo, "sword", note="Two cuts and a leaping turn", hits=3),
        clip("Sword_Heavy", mv.gaze(lib["Sword_Attack_RM"], 8), "sword", note="Deep lunge, full turn of the chest", hits=1),
        clip("Sword_Dash", mv.gaze(lib["Sword_Dash"], 6), "sword", note="Rushing cut", hits=1),
        clip("Sword_Finisher", mv.gaze(finisher, 6), "sword", note="Leap and falling cut", hits=1),
    ]


def recover(m, weapon, guard, start, end, into=0, behind=None, both=1.0):
    """After a strike the weapon returns to its guard on an arc in front, and the hands follow it.

    guard: (grip from the chest, rotation). into: frames that lead from the guard into the strike.
    """
    n = len(m)
    m = mv.clear_ground(m, weapon)
    q, grip = mv.held(m, weapon)
    rest = (chest_frame(m) + guard[0], np.broadcast_to(guard[1], (n, 4)))
    home = mv.curve(n, (0, 0), (start, 0), (end, 1), (n - 1, 1))
    # The strike's last pose is the arc's start; what the source arm does later no longer matters.
    def frozen(frame, later):
        at = np.minimum(np.arange(n), frame) if later else np.maximum(np.arange(n), frame)
        return chest_frame(m) + (grip - chest_frame(m))[at], q[at]
    grip, q = mv.carry(m, frozen(start, True), rest, home, behind)
    follow = mv.curve(n, (0, 0), (start, 0), (start + 5, 1), (n - 1, 1))
    if into:
        opening = mv.curve(n, (0, 1), (into, 0), (n - 1, 0))
        grip, q = mv.carry(m, frozen(into, False), rest, opening)
        follow = np.maximum(follow, mv.curve(n, (0, 1), (into - 4, 1), (into, 0), (n - 1, 0)))
    q = mv.steady(q)
    grip, q, moved = mv.clear_body(m, weapon, grip, q, {"spear": (-0.3, 0.6), "greatsword": (-0.28, 0.9)}[weapon])
    follow = np.maximum(follow, np.clip(mv.soften(np.clip(moved / 0.004, 0, 1), 3) * 1.2, 0, 1))
    along, other = rotate(q, Y), rotate(q, Z)
    # A closed fist does not turn round the handle: where the weapon goes, the hand goes.
    fist = mul(q, np.broadcast_to(inv(mv.fist()), q.shape))
    free = mv.reach(m, "R", grip, along, other, follow, shape=fist)
    # On the way home the elbow settles down and out, whatever way it bent in the strike.
    pole = np.broadcast_to(np.array((-0.8, -1.0, -0.2)), (n, 3))
    posed = mv.reach(m, "R", grip, along, other, follow, pole=pole, shape=fist)
    calm = mv.curve(n, (0, 0), (start + 2, 0), (start + 16, 1), (n - 1, 1))
    if into:
        calm = np.maximum(calm, mv.curve(n, (0, 1), (into - 10, 1), (into, 0), (n - 1, 0)))
    for bone in ("UpperArm.R", "LowerArm.R"):
        free.rot[bone] = mv.morph(free.rot[bone], posed.rot[bone], calm)
    m = mv.reach(free, "R", grip, along, other, follow, shape=fist)
    # Between the strikes and the guard the free hand waits outside the body, then takes the handle.
    return mv.two_hands(mv.keep_out(m, "L"), weapon, both, q), q


def chest_frame(m):
    """A reference point for aiming."""
    return m.places()["UpperChest"]


def shaft_pose(m, keys):
    """keys: (frame, x, y, z of the rear hand from the chest, yaw, pitch of the shaft)."""
    length = len(m)
    track = [mv.curve(length, *[(k[0], k[i]) for k in keys]) for i in range(1, 6)]
    grip = chest_frame(m) + np.stack(track[:3], -1)
    along = rotate(mul(turn(Y, track[3]), turn(X, -track[4])), Z)
    other = rotate(mul(turn(Y, track[3]), turn(X, -track[4])), Y)
    poles = tuple(np.broadcast_to(np.array(p, float), (length, 3)) for p in ((0.5, -1, -0.1), (-1.0, -0.25, 0.0)))
    return grip, along, other, poles


def greatsword(lib):
    chop, heavy = lib["TreeChopping"], lib["Sword_Heavy_Combo"]
    guard = mv.gaze(mv.overlay(mv.hold(chop, 16, 151), lib["Idle"], mv.UPPER, 1.6), 8)
    guard = mv.two_hands(guard, "greatsword")
    opening = mv.cut(guard, 0, 8)
    combo = mv.join(mv.join(opening, mv.cut(heavy, 8, 112), 12), mv.hold(guard, 0, 34), 32)
    q, grip = mv.held(guard, "greatsword")
    ready = (grip[0] - chest_frame(guard)[0], q[:1])
    combo, combo_held = recover(combo, "greatsword", ready, 112, 142, behind="R")
    slam = mv.join(mv.join(opening, mv.cut(heavy, 96, 222), 14), mv.hold(guard, 0, 40), 36)
    slam, slam_held = recover(slam, "greatsword", ready, 134, 164)
    # In the turn before the leap the free arm swings from her back to her front.
    slam = joints.round_body(slam, "L", 23, 47)
    # An ordinary blow that nothing follows: her feet come home, and the blade goes round the front.
    def rest(m, frame, behind=None, first=None):
        still = stage.settle(mv.cut(m, frame, frame), guard, 44, first)
        # A hand that let go in the blow stays free until the handle is back in front of her.
        q, grip = mv.held(still, "greatsword")
        palm = still.places()["Hand.L"] + rotate(still.rot["Hand.L"], np.array((rig.PALM, -rig.PALM_DEPTH, 0.0)))
        loose = np.linalg.norm(np.cross(palm - grip, rotate(q, Y)), axis=-1)[0] > 0.06
        both = mv.curve(44, (0, 0), (16, 0), (32, 1), (43, 1)) if loose else 1.0
        m, turned = recover(still, "greatsword", ready, 3, 34, behind=behind, both=both)
        # The free hand comes from behind her back round her side, and not through her.
        handle = m.places()["Hand.R"] + rotate(m.rot["Hand.R"], mv.GRIP) + rotate(turned, Y) * mv.SECOND["greatsword"]
        palm = m.places()["Hand.L"] + rotate(m.rot["Hand.L"], np.array((rig.PALM, -rig.PALM_DEPTH, 0.0)))
        off = np.flatnonzero(np.linalg.norm(palm - handle, axis=-1) > 0.015)
        return (joints.round_body(m, "L", 0, min(off[-1] + 1, len(m) - 1)) if len(off) else m), turned

    first, first_held = rest(combo, 46)
    second, second_held = rest(combo, 83, "R", "L")
    lead, lead_held = rest(slam, 40, "R")
    risen, risen_held = rest(slam, 130)
    great, great_held = recover(mv.plant(strong.great_ultimate(lib, guard)), "greatsword", ready, 214, 246)
    # Between the second and the third cut the free arm goes round her front, and not through it.
    great = joints.round_body(great, "L", 97, 130)
    run, run_held = shoulder_carry(lib)
    strike = lib["Sword_Attack_RM"]
    # Splitting cut: the lunge's legs, the wood chop's back, and both hands on an overhead arc.
    n = 139
    legs = mv.retime(strike, (0, 0), (30, 15), (42, 18), (53, 28), (88, 44), (n - 1, len(strike) - 1))
    swing = mv.join(mv.cut(chop, 16, 58), mv.join(mv.cut(chop, 0, 16), mv.hold(chop, 16, 4), 2), 2)
    back = mv.retime(swing, (0, 0), (32, 38), (42, 42), (52, 55), (84, 58), (112, 60), (n - 1, len(swing) - 1))
    split = mv.mix(legs, back, mv.UPPER, 1.0)
    # The hips turn the lunge; the back turns against them so the cut falls straight ahead.
    front = rotate(split.rot["UpperChest"], Z)
    split = mv.twist(split, Y, -0.6 * np.degrees(np.unwrap(np.arctan2(front[:, 0], front[:, 2]))))
    split = mv.twist(split, X, mv.curve(n, (0, 0), (34, -14), (42, -16), (53, 24), (60, 20), (88, 20), (112, 0), (n - 1, 0)))
    split = mv.plant(mv.gaze(split, mv.curve(n, (0, 8), (42, -4), (53, 26), (88, 24), (n - 1, 8))))
    grip, along, other, poles = shaft_pose(split, [
        (0, 0.05, -0.08, 0.43, -34, 46), (12, 0.03, -0.12, 0.42, -28, 40), (34, -0.05, 0.36, 0.06, 0, 138), (41, -0.05, 0.38, 0.04, 0, 142),
        (45, -0.05, 0.36, 0.2, 0, 112), (49, -0.07, 0.14, 0.4, 0, 52), (53, -0.115, -0.2, 0.38, -7, -22), (60, -0.135, -0.24, 0.36, -9, -29), (88, -0.135, -0.23, 0.36, -10, -27),
        (112, 0.03, -0.12, 0.42, -28, 40), (n - 1, 0.05, -0.08, 0.43, -34, 46)])
    # The edge faces the way the blade falls, so it is under the raised blade and not on top.
    split, split_held = mv.wield(split, "greatsword", grip, along, -other, 1.0, poles)
    split = joints.swung(split, "L")
    combo, combo_held = body.eased_wrist(combo, combo_held, mv.SECOND["greatsword"])
    slam, slam_held = joints.relaxed(slam, "R", slam_held)
    great, great_held = joints.relaxed(great, "R", great_held)
    lead, lead_held = joints.relaxed(lead, "R", lead_held)
    second, second_held = joints.relaxed(second, "R", second_held)
    return [
        clip("Great_Idle", guard, "greatsword", True, "Both hands, blade raised"),
        clip("Great_Run", run, "greatsword", True, "Blade over the shoulder", held=run_held, speed=SPEEDS["Jog_Fwd"]),
        clip("Great_Combo", combo, "greatsword", note="Wide turning sweeps", hits=[28, 68, 107], held=combo_held),
        clip("Great_Heavy", split, "greatsword", note="Slow load, splitting cut", hits=[51], held=split_held),
        clip("Great_Finisher", slam, "greatsword", note="Turning leap and ground slam", hits=[22, 68], held=slam_held),
        clip("Great_Ultimate", great, "greatsword", note="Three turning cuts and the smash", held=great_held),
        clip("Great_Combo_Rest1", first, "greatsword", note="Back to the guard", held=first_held),
        clip("Great_Combo_Rest2", second, "greatsword", note="Back to the guard", held=second_held),
        clip("Great_Finisher_Rest2", risen, "greatsword", note="Up from the slam, back to the guard", held=risen_held),
        clip("Great_Finisher_Rest1", lead, "greatsword", note="Back to the guard", held=lead_held),
    ]


# Spear guard: side on, the rear hand outside the hip, so the butt always passes the body.
SIDE_ON = -40.0
GUARD = (0, -0.24, -0.19, -0.02, 7, 4)


def shaft(*args, **more):
    """A pole with its edge down. The fist holds it like a sword, so guard, thrust, and sweep need
    no other hold."""
    m, held = mv.wield(*args, **more)
    return m, mul(held, turn(Y, np.full(len(m), 180.0)))


def chained(named, parts):
    """Blows with the spear in one go: (clip, from, to, speed). The hands are put on the shaft anew,
    since a blend of two holds holds nothing."""
    whole = path = None
    for name, start, end, speed in parts:
        n = int(round((end - start) / speed)) + 1
        at = np.linspace(start, end, n)
        m = named[name]["motion"].at(at)
        loose = mul(inv(m.rot["Hand.R"]), resample(mv.steady(named[name]["held"]), at))
        if whole is None:
            whole, path = m, loose
            continue
        blend = 11
        whole = mv.join(whole, m, blend)
        fade = 1 - mv.ease(np.arange(n) / blend)
        gap = slerp(loose, np.broadcast_to(path[-1:], loose.shape), fade)
        path = np.concatenate((path, gap[1:]))
    held = unit(mul(whole.rot["Hand.R"], path))
    grip = whole.places()["Hand.R"] + rotate(whole.rot["Hand.R"], mv.GRIP)
    poles = tuple(np.broadcast_to(np.array(p, float), (len(whole), 3)) for p in ((0.5, -1, -0.1), (-1.0, -0.25, 0.0)))
    return shaft(whole, "spear", grip, rotate(held, Y), -rotate(held, Z), 1.0, poles)


def spear(lib):
    made = []
    base = mv.gaze(mv.overlay(mv.hold(lib["Punch_Jab"], 0, 151), lib["Idle"], mv.UPPER, 1.3), 10)
    base = mv.face(base, (0, SIDE_ON), (150, SIDE_ON))
    grip, along, other, poles = shaft_pose(base, [GUARD])
    # The breath moves the spear and both hands as one.
    grip = grip + along * (0.014 * np.sin(np.arange(151) / 150 * 2 * np.pi))[:, None]
    m, held = shaft(base, "spear", grip, along, other, 1.0, poles, slide=False)
    made.append(clip("Spear_Idle", m, "spear", True, "Side on, point forwards", held=held))
    ready = (grip[0] - chest_frame(base)[0], held[:1])
    made.append(clip("Spear_Run", armed_run(lib, "Sword_Idle", 0, mv.ARM["R"], 14), "spear", True, "Carried at the hip", speed=SPEEDS["Jog_Fwd"]))

    cross = lib["Punch_Cross"]
    # Hips and chest start the thrust; the arms hold the draw a moment longer, then snap out.
    one = mv.retime(cross, (0, 0), (8, 5), (11, 7), (17, 16), (30, 24), (44, 50))
    two = mv.retime(cross, (0, 0), (8, 5), (13, 7), (19, 16), (34, 24), (50, 56))
    thrusts = mv.gaze(mv.join(one, two, 8), 8)
    n = len(thrusts)
    thrusts = mv.face(thrusts, (0, SIDE_ON), (10, SIDE_ON - 8), (18, -26), (30, -26), (44, SIDE_ON), (56, SIDE_ON - 8), (64, -24), (76, -24), (n - 1, SIDE_ON))
    ahead = mv.curve(n, (0, 0), (10, -0.05), (18, 0.24), (30, 0.24), (54, 0.17), (64, 0.55), (78, 0.55), (n - 1, 0.45))
    sink = mv.curve(n, (0, 0), (12, -0.03), (20, -0.13), (30, -0.12), (48, -0.03), (58, -0.05), (66, -0.18), (78, -0.17), (n - 1, -0.04))
    step = mv.curve(n, (0, 0), (10, 0), (19, 0.28), (54, 0.28), (65, 0.62), (n - 1, 0.62))
    back = mv.curve(n, (0, 0), (34, 0), (46, 0.2), (72, 0.2), (88, 0.42), (n - 1, 0.42))
    thrusts = thrusts.copy()
    thrusts.hips += np.stack((np.zeros(n), sink, ahead), -1)
    lift = lambda moved: np.abs(np.gradient(moved)) / max(np.abs(np.gradient(moved)).max(), 1e-6) * 0.07
    thrusts.feet["L"] = thrusts.feet["L"] + np.stack((np.zeros(n), lift(step), step), -1)
    thrusts.feet["R"] = thrusts.feet["R"] + np.stack((np.zeros(n), lift(back), back), -1)
    thrusts = mv.plant(thrusts)
    grip, along, other, poles = shaft_pose(thrusts, [
        GUARD, (10, -0.25, -0.19, -0.12, 7, 4), (14, -0.25, -0.18, -0.14, 7, 4), (21, -0.17, -0.13, 0.19, 5, 1), (30, -0.17, -0.14, 0.19, 5, 1),
        (44, -0.24, -0.19, -0.06, 7, 5), (56, -0.25, -0.19, -0.13, 7, 4), (60, -0.25, -0.18, -0.15, 7, 4), (67, -0.17, -0.12, 0.2, 5, 2), (76, -0.17, -0.13, 0.19, 5, 2),
        (n - 1,) + GUARD[1:]])
    m, held = shaft(thrusts, "spear", grip, along, other, 1.0, poles)
    closing = mv.join(mv.gaze(mv.cut(lib["Sword_Regular_Combo"], 4, 62), 6), mv.hold(made[0]["motion"], 0, 34), 32)
    whole = mv.join(m, closing, 16)
    moved, path = recover(mv.cut(whole, n - 1), "spear", ready, 58, 88, into=18)
    whole = mv.join(mv.cut(m, 0), moved, 3)
    path = np.concatenate((held, path[1:]))
    tip = whole.places()["Hand.R"] + rotate(whole.rot["Hand.R"], mv.GRIP) + rotate(path, Y) * mv.TIP["spear"]
    sweep = np.linalg.norm(np.diff(tip[n + 18:n + 58], axis=0), axis=-1)
    made.append(clip("Spear_Combo", whole, "spear", note="Two thrusts and a sweep", hits=[18, 64, n + 18 + int(np.argmax(sweep))], held=path))

    strike = lib["Sword_Attack_RM"]
    lunge = mv.retime(strike, (0, 0), (22, 12), (32, 16), (42, 29), (72, 44), (110, len(strike) - 1))
    n = len(lunge)
    reachy = mv.retime(mv.gaze(cross, 8), (0, 0), (20, 6), (32, 7), (42, 16), (72, 24), (n - 1, 59))
    lunge = mv.mix(lunge, reachy, mv.UPPER, 1.0)
    lunge = mv.plant(mv.twist(lunge, X, mv.curve(n, (0, 0), (32, -6), (42, 5), (72, 4), (n - 1, 0))))
    lunge = mv.gaze(lunge, mv.curve(n, (0, 0), (32, 0), (42, 22), (72, 20), (n - 1, 0)))
    # Three tenths of a second, as measured with trained spear fighters: the rear hand drives the shaft
    # through the front one, which slides back out as she recovers.
    lunge = mv.face(lunge, (0, SIDE_ON), (30, SIDE_ON - 12), (45, 14), (72, 12), (100, SIDE_ON), (n - 1, SIDE_ON))
    grip, along, other, poles = shaft_pose(lunge, [
        GUARD, (22, -0.25, -0.18, -0.13, 7, 4), (32, -0.25, -0.18, -0.15, 7, 4), (46, -0.17, -0.03, 0.36, 4, 1),
        (72, -0.17, -0.04, 0.35, 4, 0), (96, -0.24, -0.19, -0.02, 7, 4), (n - 1,) + GUARD[1:]])
    m, held = shaft(lunge, "spear", grip, along, other, 1.0, poles)
    made.append(clip("Spear_Heavy", m, "spear", note="A deep lunge behind the point", hits=[42], held=held))

    leap = mv.join(mv.gaze(lead_in(made[0]["motion"], lib["Sword_Regular_C"], 18), 6), mv.hold(lib["Idle"], 0, 2), 1)
    leap = mv.join(mv.cut(leap, 0, 76), mv.hold(made[0]["motion"], 0, 50), 36)
    leap, held = recover(leap, "spear", ready, 66, 106, into=16)
    made.append(clip("Spear_Finisher", leap, "spear", note="Leaping turn and sweep", hits=[43], held=held))
    for one in made:
        if one["name"] != "Spear_Run":
            one["motion"] = joints.swung(joints.swung(one["motion"], "L"), "R")
    named = {one["name"]: one for one in made}
    m, held = chained(named, [("Spear_Combo", 2, 28, 1.25), ("Spear_Combo", 52, 72, 1.25), ("Spear_Finisher", 12, 66, 1.15), ("Spear_Heavy", 18, 110, 1.0)])
    m, _ = joints.relaxed(joints.swung(joints.swung(m, "L"), "R"), "L")
    # Where the second thrust runs into the leap, the rear foot passes wide of the knee that rises.
    m.feet["R"][:, 0] -= travel.bump(len(m), (0, 0), (35, 0), (42, 0.1), (49, 0), (len(m) - 1, 0))
    made.append(clip("Spear_Ultimate", m, "spear", note="Two thrusts, a leaping sweep, and a deep lunge", hits=[], held=held))
    return made


def aim_at(m, keys):
    """keys: (frame, x, y, z of the right hand's grip from the chest, yaw, pitch, roll)."""
    length = len(m)
    track = [mv.curve(length, *[(k[0], k[i]) for k in keys]) for i in range(1, 7)]
    aim = mul(mul(turn(Y, track[3]), turn(X, -track[4])), turn(Z, track[5]))
    return chest_frame(m) + np.stack(track[:3], -1), rotate(aim, Z), rotate(aim, Y)


def watch(m, *keys):
    """Drops the eyes to the hands and back."""
    return mv.lean(m, "Head", X, mv.curve(len(m), *keys))


def settled(m):
    """While the hands are busy the weight sinks on one leg."""
    n = len(m)
    m, down = m.copy(), mv.curve(n, (0, 0), (18, 1), (n - 34, 1), (n - 1, 0))
    m.hips = m.hips + np.stack((-0.026 * down, -0.022 * down, -0.01 * down), -1)
    m = mv.lean(mv.lean(m, "Hips", Z, 3.0 * down), "Hips", Y, -4.0 * down)
    return mv.lean(m, "Spine", Z, -3.5 * down)


def pistol_reload(ready):
    """Pull the gun in, drop the empty magazine, fetch from the hip, seat, push out again."""
    n = 121
    m = watch(settled(mv.cut(mv.join(ready, ready, 1), 0, n - 1)), (0, 0), (18, 13), (70, 13), (90, 0), (n - 1, 0))
    q, grip = mv.held(m, "pistol")
    start = grip[0] - chest_frame(m)[0]
    close = (-0.07, 0.03, 0.27)
    spot, along, other = aim_at(m, [(0, *start, 0, 0, 0), (16, *close, 14, 24, -28), (60, *close, 14, 24, -28), (66, close[0], close[1] - 0.012, close[2], 14, 22, -28),
                                    (71, close[0], close[1] + 0.014, close[2], 14, 26, -26), (78, *close, 12, 22, -22), (98, *start, 0, 0, 0), (n - 1, *start, 0, 0, 0)])
    away = mv.curve(n, (0, 0), (10, 1), (90, 1), (100, 0), (n - 1, 0))
    aimed = mul(mv.frames(along, other), inv(mv.frames(Y[None], Z[None])))
    aimed = mv.slerp(q, aimed, away)
    m = mv.reach(m, "R", grip + (spot - grip) * away[:, None], rotate(aimed, Y), rotate(aimed, Z), 1.0, True)
    m = mv.both_on_pistol(m)
    m = mv.fetch(m, "pistol", [(7, "gun", 0), (30, "belt", 0), (36, "belt", 0), (56, "well", 0.13), (60, "well", 0.12), (70, "well", 0), (75, "well", 0), (92, "gun", 0)])
    return m, {"out": 14, "taken": 33, "seated": 70}


def alive(m, breaths=2, sway=0.014):
    """A standing loop whose weight wanders from one leg to the other; the feet stay."""
    m, at = m.copy(), 2 * np.pi * np.arange(len(m)) / (len(m) - 1)
    side, air = np.sin(at), np.sin(breaths * at - 0.6)
    m.hips = m.hips + np.stack((sway * side, -0.006 - 0.006 * np.cos(2 * at) + 0.002 * air, 0.007 * np.cos(at)), -1)
    m = mv.lean(m, "Hips", Z, -1.6 * side)
    m = mv.lean(m, "Hips", Y, 2.2 * np.sin(at + 0.5))
    m = mv.lean(m, "Spine", Z, 1.9 * np.sin(at - 0.3))
    m = mv.twist(m, X, -0.9 * air)
    return mv.lean(m, "Spine", Y, -2.2 * np.sin(at + 0.5))


def recoil(m, shots, back, fall):
    """The kick runs from the hands into the shoulders, the back, and the hips, each a little later."""
    time = np.arange(len(m), dtype=float)
    def kick(late):
        after = [np.maximum(time - s - late, 0) for s in shots]
        return sum(np.minimum(a / 2.5, 1) * np.exp(-np.maximum(a - 2.5, 0) / fall) for a in after)
    m = mv.twist(m, X, -back * kick(1))
    m = mv.lean(mv.lean(m, "Shoulder.R", Y, 0.9 * back * kick(0)), "Shoulder.L", Y, -0.5 * back * kick(0))
    m = mv.lean(m, "Head", X, 0.75 * back * kick(2.5))
    m.hips = m.hips - Z * (0.0035 * back * kick(2))[:, None] - Y * (0.0015 * back * kick(3))[:, None]
    return m


def pistol(lib):
    idle, shot = lib["Pistol_Idle"], lib["Pistol_Shoot"]
    burst = mv.join(mv.join(mv.cut(shot, 0, 20), mv.cut(shot, 0, 20), 5), shot, 5)
    # A real run: both arms swing. The gun hand swings less, with the muzzle ahead and low.
    jog = mv.gaze(lib["Jog_Fwd"], 9, 0.5)
    middle = mv.hold(jog, 0, len(jog))
    for bone in mv.ARM["R"]:
        level = jog.rot[bone][:-1]
        level = level * np.where((level * level[:1]).sum(-1) < 0, -1, 1)[:, None]
        middle.rot[bone] = np.broadcast_to(level.mean(0) / np.linalg.norm(level.mean(0)), jog.rot[bone].shape).copy()
    run = jog.copy()
    for bone in mv.ARM["R"]:
        run.rot[bone] = mv.slerp(middle.rot[bone], jog.rot[bone], 0.65)
    idle, burst = alive(idle, 1), recoil(burst, (3, 23, 43), 4.5, 7.0)
    ready = mv.both_on_pistol(mv.gaze(idle, 6))
    reload, magazine = pistol_reload(ready)
    return [
        clip("Pistol_Idle", ready, "pistol", True, "Aimed, breathing"),
        clip("Pistol_Run", run, "pistol", True, "Runs with both arms swinging", speed=SPEEDS["Jog_Fwd"]),
        clip("Pistol_Fire", mv.both_on_pistol(mv.gaze(burst, 6)), "pistol", note="Three shots", hits=[3, 23, 43]),
        clip("Pistol_Reload", reload, "pistol", note="Drops the magazine, seats a fresh one", magazine=magazine),
    ]


def rifle_hold(m, keys, left=1.0):
    """keys: (frame, x, y, z from the chest, yaw, pitch, roll)."""
    length = len(m)
    track = [mv.curve(length, *[(k[0], k[i]) for k in keys]) for i in range(1, 7)]
    aim = mul(mul(turn(Y, track[3]), turn(X, -track[4])), turn(Z, track[5]))
    poles = tuple(np.broadcast_to(np.array(p, float), (length, 3)) for p in ((0.45, -1, 0.1), (-0.75, -0.8, -0.2)))
    return mv.wield(m, "rifle", chest_frame(m) + np.stack(track[:3], -1), rotate(aim, Z), rotate(aim, Y), left, poles)


def rifle(lib):
    aim, low = (-0.09, 0.11, 0.265, 0, 0, 0), (-0.13, -0.06, 0.17, 26, -30, 0)
    stance = mv.lean(mv.gaze(lib["Pistol_Idle"], 4), "Head", Z, -7.0)
    relaxed = mv.overlay(mv.hold(lib["Punch_Jab"], 0, 151), lib["Idle"], mv.UPPER, 1.3)
    made = []
    m, held = rifle_hold(mv.gaze(relaxed, 14), [(0,) + low])
    made.append(clip("Rifle_Idle", m, "rifle", True, "Low ready", held=held))

    jog = mv.gaze(lib["Jog_Fwd"], 9, 0.5)
    m, held = rifle_hold(jog, [(0, -0.13, -0.05, 0.19, 42, 14, 0)])
    made.append(clip("Rifle_Run", m, "rifle", True, "Held across the chest", held=held, speed=SPEEDS["Jog_Fwd"]))

    shots = [30 + 6 * i for i in range(6)]
    n = 121
    base = mv.join(mv.hold(relaxed, 0, 4), mv.overlay(mv.hold(stance, 0, n - 3), stance, mv.UPPER, 1.0), 20)
    base = mv.join(mv.cut(base, 0, 92), mv.overlay(mv.hold(relaxed, 0, n - 92), lib["Idle"], mv.UPPER), 24)
    base = mv.gaze(base, 6)
    kick = np.zeros(n)
    for s in shots:
        after = np.arange(n) - s
        kick += np.where(after >= 0, np.exp(-np.maximum(after, 0) / 3.2) * np.minimum(after / 1.5, 1), 0)
    base = mv.twist(base, X, -kick * 2.4)
    keys = [(0,) + low, (4, -0.13, -0.075, 0.17, 27, -32, 0), (18, -0.09, 0.12, 0.25, 0, 1.5, 0), (25,) + aim, (76,) + aim, (100,) + low, (n - 1,) + low]
    length = len(base)
    track = [mv.curve(length, *[(k[0], k[i]) for k in keys]) for i in range(1, 7)]
    track[2] = track[2] - kick * 0.03
    track[4] = track[4] + kick * 1.6 + np.cumsum(np.isin(np.arange(n), shots)) * 0.35 * (np.arange(n) < 72)
    dense = [(i,) + tuple(t[i] for t in track) for i in range(length)]
    m, held = rifle_hold(base, dense)
    made.append(clip("Rifle_Fire", m, "rifle", note="Shoulder, six shots, lower", hits=shots, held=held))

    # One great kick: the muzzle climbs, the shoulders give way, and both come back late.
    n, shot = 70, 2
    base = mv.gaze(mv.overlay(mv.hold(stance, 0, n), stance, mv.UPPER, 1.0), 6)
    after = np.maximum(np.arange(n) - shot, 0)
    kick = np.minimum(after / 2.0, 1) * np.exp(-after / 9.0) * 1.25
    late = np.minimum(after / 5.0, 1) * np.exp(-after / 13.0) * 1.4
    base = recoil(mv.twist(base, X, -late * 4.0), (shot,), 6.0, 11.0)
    dense = [(i, aim[0], aim[1] + kick[i] * 0.012, aim[2] - kick[i] * 0.05, -kick[i] * 1.5, kick[i] * 6.5, kick[i] * 2.0) for i in range(n)]
    m, held = rifle_hold(base, dense)
    made.append(clip("Sniper_Fire", m, "rifle", note="One heavy shot from the shoulder", hits=[shot], held=held))

    # The stock stays by the shoulder and the magazine well turns up into view; only the left hand travels.
    n = 141
    base = watch(mv.overlay(mv.hold(stance, 0, n), stance, mv.UPPER, 1.0), (0, 0), (18, 14), (84, 14), (112, 0), (n - 1, 0))
    base = settled(base)
    near = (-0.1, 0.05, 0.25, 12, 14, -26)
    m, held = rifle_hold(base, [(0,) + aim, (16,) + near, (28,) + near, (32, -0.1, 0.055, 0.25, 12, 15, -28), (74,) + near, (80, -0.1, 0.036, 0.25, 12, 11, -26),
                                (86, -0.1, 0.066, 0.25, 12, 17, -25), (94,) + near, (118,) + aim, (n - 1,) + aim])
    m = mv.fetch(m, "rifle", [(6, "gun", 0), (22, "well", 0), (26, "well", 0), (36, "well", 0.14), (52, "belt", 0), (58, "belt", 0), (72, "well", 0.14), (75, "well", 0.13),
                              (84, "well", 0), (92, "well", 0), (110, "gun", 0)])
    made.append(clip("Rifle_Reload", m, "rifle", note="Pulls the magazine, seats a fresh one", held=held, magazine={"out": 26, "dropped": 38, "taken": 55, "seated": 84}))
    return made


# Where the body is pushed to: (to her left, ahead).
STRUCK = (("", (0.0, -1.0), "front"), ("_Back", (0.0, 1.0), "back"), ("_Left", (-1.0, 0.0), "left"), ("_Right", (1.0, 0.0), "right"))


def flinch(lib, way, is_heavy):
    """A blow: the chest goes with it at once, and what hangs from the chest follows late, so the head
    and the arms first stay behind and then whip after it. A heavy one costs a step."""
    n = 49 if is_heavy else 21
    size = 1.0 if is_heavy else 0.5
    time = np.arange(n, dtype=float)
    end = 1 - mv.ease((time - n * 0.62) / (n * 0.38 - 1))

    def swing(late, rise, fall, back=0.0):
        t = np.maximum(time - late, 0)
        push = mv.ease(t / rise) * np.exp(-np.maximum(t - rise, 0) / fall)
        return (push - back * mv.ease((t - rise) / fall) * np.exp(-np.maximum(t - rise - fall, 0) / fall)) * end

    slow = 1.7 if is_heavy else 1.0
    m = clips_idle(lib, n)
    push = np.array((way[0], 0.0, way[1]))
    axis = np.cross(Y, push)
    chest, head, arms = swing(0, 3, 5 * slow, 0.12), swing(2.5, 4, 5 * slow, 0.25), swing(2, 5, 6 * slow, 0.2)
    m = mv.twist(m, axis, 32 * size * chest)
    m = mv.twist(m, Y, 14 * size * chest * (way[0] if way[0] else 0.6))
    # First the head stays where it was, then it goes past the chest.
    m = mv.lean(m, "Neck", axis, size * (-20 * chest + 34 * head) * 0.5)
    m = mv.lean(m, "Head", axis, size * (-20 * chest + 34 * head) * 0.5)
    for side, sign in (("L", 1.0), ("R", -1.0)):
        m = mv.lean(m, "Shoulder." + side, Z, sign * 11 * size * chest)
        m = mv.lean(m, "UpperArm." + side, axis, size * (-30 * chest + 14 * arms))
        m = mv.lean(m, "UpperArm." + side, Z, sign * 30 * size * arms)
        m = mv.lean(m, "LowerArm." + side, X, -26 * size * swing(4, 5, 6 * slow))
    if is_heavy:
        gone = swing(1, 6, 60)
        m.hips = m.hips + push * (0.17 * gone)[:, None] - Y * (0.075 * swing(3, 6, 10))[:, None]
        # The foot on the side of the push catches the body, and later goes home.
        side = ("L" if way[0] > 0 else "R") if way[0] else ("R" if way[1] < 0 else "L")
        foot = m.feet[side][0]
        turned = 0.0
        out = foot + push * (0.3 if way[1] else 0.22)
        m = stage.steps(m, side, [(2, 9, out[0], out[2], turned), (30, 43, foot[0], foot[2], 0.0)], 0.06)
        m = stage.heels(m)
    else:
        m.hips = m.hips + push * (0.035 * swing(1, 4, 5))[:, None] - Y * (0.02 * swing(2, 4, 5))[:, None]
    return m


def clips_idle(lib, length):
    """The standing pose that every reaction leaves and comes back to."""
    idle = mv.drag(mv.gaze(lib["Idle"], 9), LOOSE, True)
    return idle.at(np.arange(length) % (len(idle) - 1))


def between_steps(lib):
    """Starts, stops, turns, leaps, landings, dodges, ledges, seats, water, and waits."""
    idle = clips_idle(lib, 151)
    jog, sprint = (mv.drag(mv.gaze(lib[name], up, 0.4), LOOSE, True) for name, up in (("Jog_Fwd", 9), ("Sprint", 8)))
    made = [dict(name=name, motion=motion, weapon="", loop=False, note=note, hits=[])
            for name, motion, note in travel.build(lib, idle, sprint, jog, (JUMP_TOP, JUMP_FALL, JUMP_SWAY))]
    for one, loop in (("Leap_L", True), ("Leap_R", True)):
        next(c for c in made if c["name"] == one)["loop"] = loop
    for name, (motion, road), note in (("Climb_Low", places.vault(lib, idle), "Over a ledge of a metre"),
                                       ("Climb_High", places.haul(idle), "Hangs from an edge and pulls herself up")):
        made.append(dict(name=name, motion=motion, weapon="", loop=False, note=note, hits=[], road=road))
    for name, motion, loop, note in places.seats(lib, idle):
        made.append(dict(name=name, motion=motion, weapon="", loop=loop, note=note, hits=[]))
    others = places.water(lib, idle, lib["Swim_Idle"], jump(lib)) + places.waits(lib, idle) + [("Arrive", places.arrive(lib, idle), "Lands and is ready")]
    return made + [dict(name=name, motion=motion, weapon="", loop=False, note=note, hits=[]) for name, motion, note in others]


def reactions(lib):
    """A low rush on both feet, a flinch, and a fall."""
    rush = lib["Shield_Dash"]
    length = len(rush) - 1
    idle = clips_idle(lib, 151)
    dodge = mv.retime(rush, (0, length * 0.11), (16, length * 0.42), (30, length * 0.62))
    return [
        clip("Dodge", mv.gaze(dodge, 6), note="Low rush; the game sets its distance"),
        *[clip("Hit" + name, flinch(lib, way, False), note="Struck from the " + note) for name, way, note in STRUCK],
        *[clip("Hit_Heavy" + name, flinch(lib, way, True), note="Thrown back a step from the " + note) for name, way, note in STRUCK],
        clip("Hit_Air", states.struck_in_air(lib, jump(lib)), note="Struck off the ground"),
        clip("Death", fall_down(lib), note="Falls on the back"),
        clip("Death_Front", states.fall_ahead(lib, idle), note="Struck from behind, falls on the front"),
        clip("Idle_Hurt", states.hurt(lib, idle), loop=True, note="Out of strength"),
        clip("Wait_Cold", states.cold(lib, idle), note="Rubs the hands and breathes on them"),
    ]


def build(lib):
    """The clips the game uses."""
    lib = {**lib, **{name: gait.build(name, lib[name]) for name in gait.GAITS}}
    made = movement(lib) + reactions(lib) + between_steps(lib) + unarmed(lib) + sword(lib) + greatsword(lib) + spear(lib) + pistol(lib) + rifle(lib)
    return body.free_all(made + holds.build(lib, made))
