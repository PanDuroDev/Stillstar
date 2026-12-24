"""Recipes for the character's animations.

The performance comes from an animator: Quaternius' two CC0 libraries. The recipes choose, cut,
and join clips, and add what this character and each weapon need. See moves.py for the tools.
"""

import numpy as np

import hands
import moves as mv
import rig
from library import inv, mul, rotate, turn
from moves import X, Y, Z

# The gait speeds that scripts/player/player_animator.gd plays these clips at.
SPEEDS = {"Walk": 1.05, "Jog_Fwd": 5.87, "Sprint": 7.94, "Crouch_Fwd": 0.9}
LOOSE = {"Hand.L": 2.5, "Hand.R": 2.5, "Index1.L": 4, "Index1.R": 4, "Middle1.L": 4, "Middle1.R": 4,
         "Ring1.L": 4, "Ring1.R": 4, "Little1.L": 5, "Little1.R": 5}


def clip(name, motion, weapon="", loop=False, note="", hits=0, **extra):
    motion = mv.plant(motion)
    if weapon in mv.TIP and "held" not in extra:
        motion = mv.clear_ground(motion, weapon)
    if weapon:
        turned = extra.get("held", mv.held(motion, weapon)[0])
        axis = Z if weapon in rig.GUNS else Y
        motion = hands.close(motion, "R", weapon, rotate(turned, axis), trigger=name.endswith("Fire"))
    found = mv.strikes(motion, weapon, hits) if isinstance(hits, int) and hits else hits or []
    return dict(name=name, motion=motion, weapon=weapon, loop=loop, note=note, hits=found, **extra)


def movement(lib):
    """The current ten clips, kept as they are, with the face lifted and looser hands."""
    made = []
    for name, up, still, note in (
        ("Idle", 9, 0, "Same stance, eyes forward"),
        ("Walk", 9, 0.4, "Same walk, eyes forward, hands trail the arms"),
        ("Jog_Fwd", 9, 0.4, "Same jog, steady head, hands trail the arms"),
        ("Sprint", 8, 0.4, "Same sprint, steady head"),
        ("Crouch_Idle", 24, 0, "Same crouch, looks ahead instead of down"),
        ("Crouch_Fwd", 24, 0.4, "Same crouch, looks ahead instead of down"),
        ("Jump", 8, 0, "Same pose, eyes forward"),
        ("Jump_Land", 6, 0, "Same landing"),
        ("Swim_Fwd", 0, 0, "Same stroke with looser hands"),
        ("Swim_Idle", 4, 0, "Same tread with looser hands"),
    ):
        m, loop = lib[name], name != "Jump_Land"
        m = mv.gaze(m, up, still)
        m = mv.drag(m, LOOSE, loop)
        grounded = name[:4] not in ("Swim", "Jump") or name == "Jump_Land"
        speed = SPEEDS.get(name, 0)
        made.append(clip(name, m, loop=loop, note=note, speed=speed) if grounded else dict(
            name=name, motion=m, weapon="", loop=loop, note=note, hits=[]))
    return made


def armed_run(lib, arm_clip, frame, bones, up=0.0):
    """The jog, with the arm or arms that carry the weapon borrowed from its stance."""
    jog = mv.gaze(lib["Jog_Fwd"], 9, 0.4)
    pose = mv.hold(lib[arm_clip], frame, len(jog))
    # Carried weight swings less than a free arm, but it still swings.
    return mv.lean(mv.mix(jog, pose, bones, 0.8), "UpperArm.R", X, up)


def lead_in(stance, action, blend):
    """Starts an action from its stance instead of from the middle of the wind-up."""
    first = mv.hold(stance, 0, 4)
    return mv.join(first, mv.join(mv.hold(action, 0, 3), action, 1), blend)


def shoulder_carry(lib):
    """The jog with a heavy blade resting on the right shoulder."""
    jog = mv.gaze(lib["Jog_Fwd"], 9, 0.5)
    length = len(jog)
    places = jog.places()
    # The blade lies on the shoulder, so it follows the shoulder and not the hand.
    rest = places["UpperArm.R"] * 0.7 + places["Neck"] * 0.3 + np.array((0, 0.05, 0.0))
    along = np.broadcast_to(np.array((-0.16, 0.42, -0.9)) / np.linalg.norm((-0.16, 0.42, -0.9)), (length, 3))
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
    return [
        clip("Sword_Idle", mv.gaze(lib["Sword_Idle"], 12), "sword", True, "Low guard"),
        clip("Sword_Run", armed_run(lib, "Sword_Idle", 0, mv.ARM["R"], 18), "sword", True, "Blade held low", speed=SPEEDS["Jog_Fwd"]),
        clip("Sword_Combo", mv.gaze(lib["Sword_Regular_Combo"], 6), "sword", note="Two cuts and a leaping turn", hits=3),
        clip("Sword_Heavy", mv.gaze(lib["Sword_Attack_RM"], 8), "sword", note="Deep lunge, full turn of the chest", hits=1),
        clip("Sword_Dash", mv.gaze(lib["Sword_Dash"], 6), "sword", note="Rushing cut", hits=1),
        clip("Sword_Finisher", mv.gaze(finisher, 6), "sword", note="Leap and falling cut", hits=1),
    ]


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
    slam = mv.join(mv.join(opening, mv.cut(heavy, 96, 222), 14), mv.hold(guard, 0, 40), 36)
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
        (0, -0.08, -0.12, 0.27, 4, 48), (12, -0.07, -0.16, 0.27, 4, 40), (34, -0.05, 0.36, 0.06, 0, 138), (43, -0.05, 0.38, 0.03, 0, 146),
        (48, -0.05, 0.22, 0.3, 0, 72), (53, -0.04, -0.2, 0.36, 0, -22), (60, -0.04, -0.24, 0.33, 0, -29), (86, -0.04, -0.23, 0.33, 0, -27),
        (112, -0.07, -0.15, 0.28, 3, 40), (n - 1, -0.08, -0.12, 0.27, 4, 48)])
    split, split_held = mv.wield(split, "greatsword", grip, along, other, 1.0, poles)
    return [
        clip("Great_Idle", guard, "greatsword", True, "Both hands, blade raised"),
        clip("Great_Run", run, "greatsword", True, "Blade over the shoulder", held=run_held, speed=SPEEDS["Jog_Fwd"]),
        clip("Great_Combo", mv.two_hands(combo, "greatsword"), "greatsword", note="Wide turning sweeps", hits=3),
        clip("Great_Heavy", split, "greatsword", note="Slow load, splitting cut", hits=[51], held=split_held),
        clip("Great_Finisher", mv.two_hands(slam, "greatsword"), "greatsword", note="Turning leap and ground slam", hits=2),
    ]


# Spear guard: the rear hand beside the hip, the shaft crossing in front of the belly.
OPEN = -30.0
GUARD = (0, -0.2, -0.2, 0.0, 9, 4)


def spear(lib):
    made = []
    base = mv.gaze(mv.overlay(mv.hold(lib["Punch_Jab"], 0, 151), lib["Idle"], mv.UPPER, 1.3), 10)
    # Side on, so the front shoulder leads and its arm clears the belly.
    base = mv.lean(mv.twist(base, Y, OPEN), "Head", Y, -OPEN)
    grip, along, other, poles = shaft_pose(base, [GUARD])
    m, held = mv.wield(base, "spear", grip, along, other, 1.0, poles)
    made.append(clip("Spear_Idle", m, "spear", True, "Side on, point forwards", held=held))
    made.append(clip("Spear_Run", armed_run(lib, "Sword_Idle", 0, mv.ARM["R"], 14), "spear", True, "Carried at the hip", speed=SPEEDS["Jog_Fwd"]))

    cross = lib["Punch_Cross"]
    # Hips and chest start the thrust; the arms hold the draw a moment longer, then snap out.
    one = mv.retime(cross, (0, 0), (8, 5), (11, 7), (17, 16), (30, 24), (44, 50))
    two = mv.retime(cross, (0, 0), (8, 5), (13, 7), (19, 16), (34, 24), (50, 56))
    thrusts = mv.gaze(mv.join(one, two, 8), 8)
    n = len(thrusts)
    opened = mv.curve(n, (0, OPEN), (10, OPEN), (20, OPEN * 0.8), (28, OPEN * 0.8), (44, OPEN), (56, OPEN), (66, OPEN), (76, OPEN), (n - 1, OPEN))
    thrusts = mv.lean(mv.twist(thrusts, Y, opened), "Head", Y, -opened)
    ahead = mv.curve(n, (0, 0), (10, -0.05), (18, 0.2), (30, 0.2), (54, 0.15), (64, 0.5), (78, 0.5), (n - 1, 0.42))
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
        GUARD, (10, -0.23, -0.21, -0.11, 9, 4), (14, -0.23, -0.2, -0.13, 8, 4), (21, -0.08, -0.12, 0.31, 0, 1), (30, -0.08, -0.13, 0.31, 0, 1),
        (44, -0.21, -0.22, -0.06, 13, 4), (56, -0.23, -0.21, -0.13, 9, 4), (60, -0.23, -0.2, -0.15, 8, 4), (67, -0.08, -0.1, 0.29, 0, 2), (76, -0.08, -0.11, 0.28, 0, 2),
        (n - 1,) + GUARD[1:]])
    m, held = mv.wield(thrusts, "spear", grip, along, other, 1.0, poles)
    closing = mv.join(mv.gaze(mv.cut(lib["Sword_Regular_Combo"], 4, 62), 6), mv.hold(made[0]["motion"], 0, 34), 32)
    closing = mv.clear_ground(closing, "spear")
    whole = mv.join(m, closing, 16)
    # From the guard into the sweep and back, the spear takes the shortest path and the right hand
    # follows it. During the sweep the spear follows the hand.
    path = mv.held(whole, "spear")[0]
    path[:n] = held
    goal, along, other, _ = shaft_pose(whole, [GUARD])
    guard = mul(mv.frames(along, other), inv(mv.frames(Y[None], Z[None])))
    count = len(whole)
    rise, down, end = n + 15, n + 58, n + 86
    path[n:rise] = mv.slerp(np.broadcast_to(path[n - 1], (15, 4)), np.broadcast_to(path[rise], (15, 4)), mv.ease(np.arange(1, 16) / 16))
    path[down:] = mv.slerp(np.broadcast_to(path[down], (count - down, 4)), guard[down:], mv.ease(np.arange(count - down) / (end - down)))
    path = mv.steady(path)
    settle = mv.curve(count, (0, 0), (down, 0), (end, 1), (count - 1, 1))
    follow = mv.curve(count, (0, 1), (rise - 6, 1), (rise, 0), (down, 0), (down + 8, 1), (count - 1, 1))
    place = whole.places()["Hand.R"] + rotate(whole.rot["Hand.R"], mv.GRIP)
    place = place + (goal - place) * settle[:, None]
    # The thrusts already have both hands where they belong.
    follow[:n] = 0
    moved = mv.reach(whole, "R", place, rotate(path, Y), rotate(path, Z), follow, inward=mv.palms_up(whole, "R"))
    whole = mv.join(mv.cut(m, 0), mv.cut(mv.two_hands(moved, "spear", 1.0, path), n), 3, False)
    path = path[:len(whole)]
    tip = whole.places()["Hand.R"] + rotate(whole.rot["Hand.R"], mv.GRIP) + rotate(path, Y) * mv.TIP["spear"]
    sweep = np.linalg.norm(np.diff(tip[rise:down], axis=0), axis=-1)
    made.append(clip("Spear_Combo", whole, "spear", note="Two thrusts and a sweep", hits=[18, 64, rise + int(np.argmax(sweep))],
                     held=path))

    strike = lib["Sword_Attack_RM"]
    lunge = mv.retime(strike, (0, 0), (22, 12), (32, 16), (42, 29), (72, 44), (110, len(strike) - 1))
    n = len(lunge)
    reachy = mv.retime(mv.gaze(cross, 8), (0, 0), (20, 6), (32, 7), (42, 16), (72, 24), (n - 1, 59))
    lunge = mv.mix(lunge, reachy, mv.UPPER, 1.0)
    lunge = mv.plant(mv.twist(lunge, X, mv.curve(n, (0, 0), (32, -6), (42, 5), (72, 4), (n - 1, 0))))
    lunge = mv.gaze(lunge, mv.curve(n, (0, 0), (32, 0), (42, 22), (72, 20), (n - 1, 0)))
    grip, along, other, poles = shaft_pose(lunge, [
        GUARD, (22, -0.23, -0.2, -0.12, 9, 4), (32, -0.23, -0.2, -0.14, 9, 4), (42, -0.08, -0.02, 0.48, 0, 2),
        (72, -0.08, -0.03, 0.47, 0, 1), (n - 1,) + GUARD[1:]])
    m, held = mv.wield(lunge, "spear", grip, along, other, mv.curve(n, (0, 1), (36, 1), (41, 0), (74, 0), (90, 1), (n - 1, 1)), poles)
    made.append(clip("Spear_Heavy", m, "spear", note="One-handed lunge", hits=[40], held=held))
    made.append(clip("Spear_Finisher", mv.two_hands(mv.gaze(lead_in(lib["Sword_Idle"], lib["Sword_Regular_C"], 18), 6), "spear"), "spear", note="Leaping turn and sweep", hits=1))
    return made


def pistol(lib):
    idle, shot = lib["Pistol_Idle"], lib["Pistol_Shoot"]
    load = mv.gaze(lib["Pistol_Reload"], 4)
    burst = mv.join(mv.join(mv.cut(shot, 0, 20), mv.cut(shot, 0, 20), 5), shot, 5)
    run = mv.mix(mv.gaze(lib["Jog_Fwd"], 9, 0.6), mv.hold(idle, 0, len(lib["Jog_Fwd"])), mv.ARM["L"] + mv.ARM["R"], 1.0)
    # Both arms follow the calm part of the chest so the sights stay up.
    chest = run.rot["UpperChest"]
    calm = mv.slerp(chest, np.broadcast_to(turn(X, 14.0), chest.shape), 0.85)
    change = mul(calm, inv(chest))
    for bone in mv.ARM["L"] + mv.ARM["R"]:
        run.rot[bone] = mul(change, run.rot[bone])
    return [
        clip("Pistol_Idle", mv.both_on_pistol(mv.gaze(idle, 6)), "pistol", True, "Aimed, breathing"),
        clip("Pistol_Run", mv.both_on_pistol(run), "pistol", True, "Runs with the sights up", speed=SPEEDS["Jog_Fwd"]),
        clip("Pistol_Fire", mv.both_on_pistol(mv.gaze(burst, 6)), "pistol", note="Three shots", hits=[3, 23, 43]),
        clip("Pistol_Reload", mv.both_on_pistol(load, mv.curve(len(load), (0, 1), (5, 1), (14, 0), (76, 0), (88, 1), (len(load) - 1, 1))), "pistol", note="Magazine out and in"),
    ]


def rifle_hold(m, keys, left=1.0):
    """keys: (frame, x, y, z from the chest, yaw, pitch, roll)."""
    length = len(m)
    track = [mv.curve(length, *[(k[0], k[i]) for k in keys]) for i in range(1, 7)]
    aim = mul(mul(turn(Y, track[3]), turn(X, -track[4])), turn(Z, track[5]))
    poles = tuple(np.broadcast_to(np.array(p, float), (length, 3)) for p in ((0.45, -1, 0.1), (-0.75, -0.8, -0.2)))
    return mv.wield(m, "rifle", chest_frame(m) + np.stack(track[:3], -1), rotate(aim, Z), rotate(aim, Y), left, poles)


def rifle(lib):
    aim, low = (-0.09, 0.11, 0.24, 0, 0, 0), (-0.13, -0.06, 0.17, 26, -30, 0)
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
    keys = [(0,) + low, (4, -0.13, -0.075, 0.17, 27, -32, 0), (18, -0.09, 0.12, 0.205, 0, 1.5, 0), (25,) + aim, (76,) + aim, (100,) + low, (n - 1,) + low]
    length = len(base)
    track = [mv.curve(length, *[(k[0], k[i]) for k in keys]) for i in range(1, 7)]
    track[2] = track[2] - kick * 0.03
    track[4] = track[4] + kick * 1.6 + np.cumsum(np.isin(np.arange(n), shots)) * 0.35 * (np.arange(n) < 72)
    dense = [(i,) + tuple(t[i] for t in track) for i in range(length)]
    m, held = rifle_hold(base, dense)
    made.append(clip("Rifle_Fire", m, "rifle", note="Shoulder, six shots, lower", hits=shots, held=held))

    # The left hand's fetch comes from the pistol reload, slowed for a longer magazine.
    load = lib["Pistol_Reload"]
    n = 131
    base = mv.lean(mv.gaze(mv.retime(load, (0, 0), (n - 1, len(load) - 1)), 2), "Head", Z, -5.0)
    away = mv.curve(n, (0, 1), (14, 1), (24, 0), (62, 0), (74, 1), (n - 1, 1))
    m, held = rifle_hold(base, [(0,) + aim, (18, -0.11, 0.0, 0.18, 10, 20, -20), (60, -0.11, 0.0, 0.18, 10, 21, -20), (70, -0.11, 0.015, 0.18, 10, 24, -18),
                                (76, -0.11, 0.0, 0.18, 9, 19, -16), (104,) + aim, (n - 1,) + aim], away)
    made.append(clip("Rifle_Reload", m, "rifle", note="Magazine out and in", held=held))
    return made


def build(lib):
    return movement(lib) + unarmed(lib) + sword(lib) + greatsword(lib) + spear(lib) + pistol(lib) + rifle(lib)
