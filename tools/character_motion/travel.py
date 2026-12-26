"""Clips between the gaits: a start, stops, a turn on the run, leaps, landings, dodges, and falls.

Each of them is planned in the world, where a foot that carries the body stands still, and is then
seen from the body that the game moves. So the game must move the body the way the plan did: `ROAD`
holds the speeds, and scripts/player/player_controller.gd the same ones.
"""

import numpy as np

import gait
import moves as mv
import stage
from library import Motion, inv, mul, rotate, slerp, turn
from moves import X, Y, Z

FLIP = np.array((1.0, 1.0, -1.0, -1.0))
SIDES = np.array((-1.0, 1.0, 1.0))
JOG, SPRINT = 4.5, 7.0
# Metres per second squared: speeding up, slowing down, and both in a turn on the run.
ROAD = dict(start=18.0, stop=24.0, turn=26.0)
other = lambda name: name[:-1] + {"L": "R", "R": "L"}[name[-1]] if name[-2:] in (".L", ".R") else name


def mirrored(m):
    """The same motion, left for right."""
    return Motion({b: m.rot[other(b)] * FLIP for b in m.rot}, m.hips * SIDES,
                  {side: m.feet["R" if side == "L" else "L"] * SIDES for side in "LR"})


def bump(n, *keys):
    return mv.curve(n, *keys)


def ahead(way):
    """A track of distances as a track of places."""
    return np.stack((0 * way, 0 * way, way), -1)


def run_on(g, frames):
    """A gait read at any frame, also beyond its end."""
    return g.at(np.mod(np.asarray(frames, float), len(g) - 1))


def placed(m, side, track, weight):
    """Leads a foot from its own path to that of another motion, ankle and sole."""
    m, weight = m.copy(), np.asarray(weight, float)
    m.feet[side] = m.feet[side] + (track.feet[side] - m.feet[side]) * weight[:, None]
    for bone in ("Foot.", "ToeBase."):
        m.rot[bone + side] = slerp(m.rot[bone + side], track.rot[bone + side], weight)
    return m


def raised(m, side, start, end, height):
    m, u = m.copy(), np.clip((np.arange(len(m)) - start) / (end - start), 0, 1)
    m.feet[side] = m.feet[side] + np.stack((0 * u, height * np.sin(np.pi * u), 0 * u), -1)
    return m


def finished(m):
    return stage.heels(mv.plant(m))


def set_off(idle, jog):
    """The front foot pushes, the rear one swings through; at the end the jog's right foot lands."""
    n, land = 18, 0.54 * (len(jog) - 1)
    time = np.arange(n) / 60
    top = JOG / ROAD["start"]
    way = np.where(time < top, ROAD["start"] * time ** 2 / 2, JOG * (time - top / 2))
    still = mv.hold(idle, 0, n)
    # The clip ends where the foot lands, and before that the steps are slower with the body.
    pace = np.clip(np.gradient(way) * 60 / JOG, 0.55, 1)
    clock = np.cumsum(pace) - np.sum(pace) + land
    go = mv.move(run_on(jog, clock), ahead(way))
    m = mv.between(still, go, mv.ease(np.arange(n) / 13))
    m = mv.mix(m, go, mv.ARM["L"] + mv.ARM["R"], mv.ease(np.arange(n) / 10))
    # First the weight falls ahead of the feet, and only then the leg can push.
    m = mv.twist(m, X, bump(n, (0, 0), (6, 11), (n - 1, 0)))
    m = mv.lean(m, "Head", X, bump(n, (0, 0), (6, -8), (n - 1, 0)))
    m.hips += np.stack((0 * way, bump(n, (0, 0), (5, -0.045), (n - 1, 0)), 0 * way), -1)
    m = placed(m, "L", still, 1 - mv.ease((np.arange(n) - 5) / 7))
    m = placed(m, "R", go, mv.ease(np.arange(n) / 9))
    m = raised(m, "R", 0, 10, 0.05)
    return finished(mv.move(m, -ahead(way)))


def pull_up(idle, g, speed, phase, n, front, lean, sink):
    """Brakes on the foot that lands next (the left one here), sets the other beside it, and stands."""
    time = np.arange(n) / 60
    end = speed / ROAD["stop"]
    way = np.where(time < end, speed * time - ROAD["stop"] * time ** 2 / 2, speed * end / 2)
    pace = np.clip(1 - time / end, 0.25, 1)
    go = mv.move(run_on(g, phase * (len(g) - 1) + np.concatenate(((0,), np.cumsum(pace)[:-1]))), ahead(way))
    home = mv.move(mv.hold(idle, 0, n), ahead(np.full(n, way[-1])))
    t = np.arange(n, dtype=float)
    late = n - 22
    m = mv.between(go, mv.move(mv.hold(idle, 0, n), ahead(way)), mv.ease(t / (n * 0.55)))
    # What is carried runs on: the arms come forward after the body has stopped.
    m = mv.mix(m, mv.hold(idle, 0, n), mv.ARM["L"] + mv.ARM["R"], mv.ease((t - 5) / (n * 0.62)))
    for side in "LR":
        m = mv.lean(m, "UpperArm." + side, X, bump(n, (0, 0), (12, -20), (24, 6), (n - 1, 0)))
    m = mv.twist(m, X, bump(n, (0, 0), (7, -lean * 0.8), (20, lean * 0.45), (n - 8, -1), (n - 1, 0)))
    m = mv.lean(m, "Hips", X, bump(n, (0, 0), (6, -lean), (20, 2), (n - 1, 0)))
    m = mv.lean(m, "Head", X, bump(n, (0, 0), (7, lean * 0.9), (20, -lean * 0.3), (n - 1, 0)))
    m.hips += np.stack((0 * t, bump(n, (0, 0), (9, -sink), (late, -sink * 0.35), (n - 1, 0)), bump(n, (0, 0), (7, -front * 0.3), (24, 0.015), (n - 1, 0))), -1)
    # Its own steps say where the braking foot stands and when it comes home.
    foot = home.feet["L"][0]
    track = stage.steps(home, "L", [(-30, -20, foot[0], foot[2] + front, 0.0), (late, late + 14, foot[0], foot[2], 0.0)], 0.15)
    m = placed(m, "L", track, mv.ease((t + 1) / 6))
    m = placed(m, "R", home, mv.ease((t - 2) / 15))
    m = raised(m, "R", 3, 17, 0.05)
    return finished(mv.move(m, -ahead(way)))


TURN_FRAMES = 30


def about_face(idle, jog):
    """Runs, plants the right foot, turns to the left over it, and runs back the way she came.

    The body turns 180 degrees from frame 3 to frame 21, as `turned_share` in player_animator.gd."""
    n = TURN_FRAMES
    t = np.arange(n, dtype=float)
    rate = ROAD["turn"]
    swap = 2 * JOG / rate
    time = t / 60
    way = np.where(time < swap, JOG * time - rate * time ** 2 / 2, -JOG * (time - swap))
    yaw = 180 * np.clip((t - 3) / 18, 0, 1) ** 2 * (3 - 2 * np.clip((t - 3) / 18, 0, 1))
    steps, land = len(jog) - 1, 0.54 * (len(jog) - 1)
    # She lands on the right foot at frame 3 and again, after the turn, at the last frame.
    before = run_on(jog, land - 3 + t * 0.7)
    after = run_on(jog, land - (n - 1 - t) * 0.85)
    m = mv.between(before, after, mv.ease((t - 7) / 13))
    m = mv.lean(m, "Hips", X, bump(n, (0, 0), (6, -14), (12, -4), (18, 8), (n - 1, 0)))
    m = mv.twist(m, X, bump(n, (0, 0), (7, 5), (14, 10), (n - 1, 0)))
    m = mv.lean(m, "Hips", Z, bump(n, (0, 0), (11, 9), (22, 0), (n - 1, 0)))
    # Eyes first, then the shoulders, and the hips last.
    m = mv.twist(m, Y, bump(n, (0, 0), (8, 22), (17, 6), (n - 1, 0)))
    m = mv.lean(m, "Head", Y, bump(n, (0, 0), (7, 26), (15, 8), (n - 1, 0)))
    m.hips += np.stack((0 * t, bump(n, (0, 0), (10, -0.12), (17, -0.09), (n - 1, 0)), 0 * t), -1)
    # From the world to the body and back.
    road = ahead(way)
    m = mv.move(mv.spin(m, yaw), road)
    flat = mv.hold(idle, 0, n)
    first = stage.steps(flat, "R", [(-30, -20, -0.05, 0.60, 0.0)], 0.0)
    second = stage.steps(flat, "L", [(-30, -20, 0.10, 0.27, 0.0)], 0.0)
    first.rot["Foot.R"], first.rot["ToeBase.R"] = (mul(turn(Y, np.full(n, 76.0)), flat.rot[b + ".R"]) for b in ("Foot", "ToeBase"))
    second.rot["Foot.L"], second.rot["ToeBase.L"] = (mul(turn(Y, 158 * mv.ease((t - 1) / 10)), flat.rot[b + ".L"]) for b in ("Foot", "ToeBase"))
    m = placed(m, "R", first, mv.ease((t + 1) / 5) * (1 - mv.ease((t - 13) / 7)))
    m = placed(m, "L", second, mv.ease((t - 2) / 8) * (1 - mv.ease((t - 19) / 7)))
    m = raised(raised(m, "L", 1, 10, 0.05), "R", 13, 25, 0.05)
    m = mv.spin(mv.move(m, -road), -yaw)
    # The rear leg swings round the outside of the one that carries her, and not through it.
    m.feet["R"][:, 0] -= bump(n, (0, 0), (13, 0), (18, 0.16), (24, 0), (n - 1, 0))
    return finished(m)


def leap(sprint, top, fall, sway):
    """A jump on the run is one long stride: the sprint's flight from the left foot to the right one,
    drawn out over the whole time in the air."""
    n = fall + sway + 1
    at = mv.curve(n, (0, 0.20), (8, 0.25), (top, 0.36), (fall - 10, 0.455), (fall, 0.475), (n - 1, 0.475))
    m = sprint.at(at * (len(sprint) - 1))
    m = mv.lean(m, "UpperLeg.R", X, bump(n, (0, 0), (top, -16), (fall, -6), (n - 1, -6)))
    m = mv.lean(m, "UpperLeg.L", X, bump(n, (0, 0), (top, 10), (fall, 4), (n - 1, 4)))
    m = mv.twist(m, X, bump(n, (0, -4), (top, -8), (fall, 2), (n - 1, 2)))
    beat = np.sin(2 * np.pi * np.maximum(np.arange(n) - fall, 0) / sway)
    for side, sign in (("L", 1), ("R", -1)):
        m = mv.lean(m, "UpperArm." + side, Z, sign * (bump(n, (0, 0), (top, 26), (fall, 38), (n - 1, 38)) + 6 * beat))
        m = mv.lean(m, "UpperLeg." + side, X, 4 * sign * beat)
    m.hips[:, 1] = sprint.hips[:-1, 1].mean() + 0.03
    # No ground: the legs keep their own angles.
    places = m.places()
    m.feet = {s: places["Foot." + s].copy() for s in "LR"}
    return m


def free_legs(m, weight=1.0):
    """Feet that touch nothing follow their legs, and not the animator's path for longer ones."""
    m, places = m.copy(), m.places()
    for side in "LR":
        m.feet[side] = m.feet[side] + (places["Foot." + side] - m.feet[side]) * np.broadcast_to(weight, len(m))[:, None]
    return m


def tumble(lib, jog):
    """Hands, shoulder, back, and up into the run, as from a height that knees alone cannot take."""
    roll = free_legs(lib["Roll"], mv.curve(89, (0, 0), (8, 1), (46, 1), (54, 0), (88, 0)))
    m = mv.retime(roll, (0, 25), (8, 33), (18, 42), (27, 52), (34, 60), (44, 68))
    n = len(m)
    m.hips[:, 1] -= bump(n, (0, 0.08), (6, 0), (n - 1, 0))
    go = run_on(jog, 0.54 * (len(jog) - 1) - (n - 1 - np.arange(n)) * 0.9)
    return mv.between(m, go, mv.ease((np.arange(n) - 27) / 16))


def crash(lib, idle):
    """Down from high up, on the spot: a deep crouch, a moment of stillness, and up."""
    m = mv.retime(lib["NinjaJump_Land"], (0, 4), (5, 9), (12, 14), (24, 19), (38, 33), (62, 76))
    n = len(m)
    m.hips[:, 1] += bump(n, (0, 0), (9, -0.07), (24, -0.06), (40, 0), (n - 1, 0))
    m = mv.twist(m, X, bump(n, (0, 0), (10, 16), (24, 13), (40, 0), (n - 1, 0)))
    m = mv.gaze(m, bump(n, (0, 6), (10, 22), (24, 26), (n - 1, 9)))
    return mv.between(m, mv.hold(idle, 0, n), mv.ease((np.arange(n) - 38) / 22))


def hop_back(lib, idle):
    """Both feet push, the body folds over them in the air, and the balls of the feet catch it."""
    up = mv.retime(lib["NinjaJump_Start"], (0, 1), (3, 5), (8, 10))
    down = mv.retime(lib["NinjaJump_Land"], (0, 2), (5, 8), (11, 15), (30, 62))
    m = mv.join(up, down, 5, travel=False)
    n = len(m)
    low = mv.hold(idle, 0, 1).hips[0, 1]
    # A hop, not a jump: a third of the height.
    lift = np.maximum(np.minimum(m.feet["L"][:, 1], m.feet["R"][:, 1]) - idle.feet["L"][0, 1], 0) * 0.62
    m = mv.move(m, np.stack((0 * lift, -lift, 0 * lift), -1))
    m = mv.mix(m, mv.hold(idle, 0, n), mv.ARM["L"] + mv.ARM["R"], 0.45)
    m = mv.lean(m, "Hips", X, bump(n, (0, 0), (3, -8), (9, 6), (16, 12), (n - 1, 0)))
    back = bump(n, (0, 0), (3, 0.10), (9, 0.05), (15, -0.13), (n - 1, 0))
    for side in "LR":
        m.feet[side] = m.feet[side] + ahead(back)
    m = mv.gaze(m, bump(n, (0, 9), (9, 14), (n - 1, 9)))
    return finished(mv.between(m, mv.hold(idle, 0, n), mv.ease((np.arange(n) - 18) / 18)))


def slip_left(lib, idle):
    """A low glide to her left: the right leg has pushed and trails, the left one catches the body."""
    n = 36
    t = np.arange(n, dtype=float)
    low = mv.hold(lib["NinjaJump_Land"], 13, n)
    m = mv.between(mv.hold(idle, 0, n), low, bump(n, (0, 0), (4, 0.75), (14, 0.7), (30, 0.0), (n - 1, 0)))
    m = mv.lean(m, "Hips", Z, bump(n, (0, 0), (4, -20), (11, -12), (18, 7), (n - 1, 0)))
    m = mv.twist(m, Z, bump(n, (0, 0), (5, -6), (12, 5), (20, 6), (n - 1, 0)))
    m = mv.lean(m, "Head", Z, bump(n, (0, 0), (5, 18), (12, 8), (20, -6), (n - 1, 0)))
    m = mv.twist(m, Y, bump(n, (0, 0), (5, -14), (18, 4), (n - 1, 0)))
    m = mv.gaze(m, 9)
    # Arms are left behind by the push and swing past the body when it stops.
    for side in "LR":
        m = mv.lean(m, "UpperArm." + side, Z, bump(n, (0, 0), (6, 26), (12, 14), (20, -10), (n - 1, 0)))
    foot = idle.feet
    left = stage.steps(mv.hold(idle, 0, n), "L", [(0, 10, foot["L"][0, 0] + 0.30, foot["L"][0, 2], 0.0), (19, 30, foot["L"][0, 0], foot["L"][0, 2], 0.0)], 0.06)
    right = stage.steps(mv.hold(idle, 0, n), "R", [(0, 4, foot["R"][0, 0] - 0.30, foot["R"][0, 2], 0.0), (9, 20, foot["R"][0, 0], foot["R"][0, 2], 0.0)], 0.05)
    m = placed(m, "L", left, np.ones(n))
    m = placed(m, "R", right, np.ones(n))
    return finished(m)


def thrown(lib):
    """Off her feet and onto her back; the animator's own fall, with a little more time in the air."""
    m = free_legs(lib["Hit_Knockback"], mv.curve(51, (0, 0), (4, 1), (50, 1)))
    return mv.retime(m, (0, 1), (7, 6), (14, 10), (23, 18), (38, 32), (54, 50))


def get_up(lib, fallen, idle):
    """Rolls up over one hand and one knee. The animator's clip, a third faster."""
    rise = free_legs(lib["LayToIdle"], mv.curve(93, (0, 1), (20, 1), (40, 0), (92, 0)))
    rise = mv.retime(rise, (0, 0), (20, 26), (34, 46), (50, 66), (70, 92))
    m = mv.join(mv.hold(fallen, len(fallen) - 1, 3), rise, 12)
    n = len(m)
    # Up again she stands where the clip puts her feet, looking ahead.
    m = mv.gaze(m, bump(n, (0, 0), (40, 6), (n - 1, 9)))
    home = mv.move(mv.hold(idle, 0, n), (m.feet["L"][-1] - idle.feet["L"][0]) * (1, 0, 1))
    m = mv.between(m, home, mv.ease((np.arange(n) - n + 24) / 23))
    # The fall has already carried the body this far. She lies where it ended and stands on her own
    # spot; the little that lies between passes while she turns over.
    lain = (fallen.hips[-1] - fallen.hips[0]) * (1, 0, 1)
    stood = (m.feet["L"][-1] - idle.feet["L"][0]) * (1, 0, 1)
    return mv.move(m, -(lain + (stood - lain) * mv.ease((np.arange(n) - 14) / 34)[:, None]))


def other_foot(g):
    """A gait left for right, so that its left foot lands when the right one did."""
    return mirrored(run_on(g, np.arange(len(g)) + (len(g) - 1) / 2))


def build(lib, idle, sprint, jog, air):
    """Name, motion, and note of every clip, before the dressing that clips.py gives to all."""
    left_stop = pull_up(idle, jog, JOG, 0.98, 40, 0.19, 11, 0.07)
    long_stop = pull_up(idle, sprint, SPRINT, 0.96, 54, 0.28, 17, 0.12)
    fallen = thrown(lib)
    side = slip_left(lib, idle)
    # The left clip mirrored would end in a mirrored stance.
    def righted(m):
        n = len(m)
        return finished(mv.between(mirrored(m), mv.hold(idle, 0, n), mv.ease((np.arange(n) - n + 22) / 20)))
    return [
        ("Jog_Start", set_off(idle, jog), "Falls ahead, pushes with the front foot, runs"),
        ("Jog_Stop_L", left_stop, "Brakes on the left foot"),
        ("Jog_Stop_R", righted_stop(idle, jog, JOG, 0.98, 40, 0.19, 11, 0.07), "Brakes on the right foot"),
        ("Sprint_Stop_L", long_stop, "Brakes low on the left foot"),
        ("Sprint_Stop_R", righted_stop(idle, sprint, SPRINT, 0.96, 54, 0.28, 17, 0.12), "Brakes low on the right foot"),
        ("Jog_Turn_L", about_face(idle, jog), "Plants the right foot and turns to the left"),
        ("Jog_Turn_R", mirrored(about_face(mirrored(idle), other_foot(jog))), "Plants the left foot and turns to the right"),
        ("Leap_R", leap(sprint, *air), "A long stride from the left foot; the right one lands"),
        ("Leap_L", mirrored(leap(other_foot(sprint), *air)), "A long stride from the right foot; the left one lands"),
        ("Land_Roll", tumble(lib, jog), "Rolls over the shoulder into the run"),
        ("Land_Hard", crash(lib, idle), "Falls into a deep crouch"),
        ("Dodge_Back", hop_back(lib, idle), "A hop back, eyes on the enemy"),
        ("Dodge_Left", side, "A low glide to the left"),
        ("Dodge_Right", righted(side), "A low glide to the right"),
        ("Knockdown", fallen, "Thrown on the back"),
        ("Get_Up", get_up(lib, fallen, idle), "Up over one hand and one knee"),
    ]


def righted_stop(idle, g, *rest):
    """The same stop on the other foot. It is planned left for right and ends in the true stance."""
    return mirrored(pull_up(mirrored(idle), other_foot(g), *rest))
