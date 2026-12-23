"""The character's hand-made animations, as sparse key poses. See rig.py for the channels.

Attacks follow one structure: wind-up, strike, follow-through, recovery. The hips lead, the
chest follows, and the weapon comes last; the strike is fastest at about two thirds of its arc.
"""

import math

from rig import Clip, Curve

TAU = math.tau


# --- Gaits ------------------------------------------------------------------


def gait(name, speed, seconds, stance, lift, width=0.055, bob=0.02, rises=True, lean=5, sway=0.018,
         hip_turn=9, chest_turn=10, hip_roll=4, arm=0.2, bend=0.0, crouch=0.0, toe_off=48, strike=-16,
         weapon=None, base=None, arms=(1, 1), note="", kick=0.0, foot_yaw=5):
    """A walk or run whose planted foot moves back exactly as fast as the character moves.

    Phase 0 is the middle of the left foot's stance. The body is highest there in a walk
    and lowest in a run.
    """
    reach = speed * seconds * stance
    half = stance / 2
    heel = Curve([
        (-half, strike), (-half + stance * 0.22, 0), (half - stance * 0.42, 0), (half, toe_off),
        (half + (1 - stance) * 0.25, toe_off + 14 + kick * 30), (1 - half - (1 - stance) * 0.22, 4),
        (1 - half, strike),
    ], 1.0, False)
    height = Curve([
        (half, 0), (half + (1 - stance) * (0.38 - kick * 0.08), lift), (1 - half - (1 - stance) * 0.2, lift * 0.3), (1 - half, 0),
    ], 1.0, False)

    def feet(side, phase):
        phase = (phase + (0.0 if side == "L" else 0.5) + half) % 1.0 - half
        mirror = 1 if side == "L" else -1
        if phase <= half:
            place, up = -speed * seconds * phase, 0.0
        else:
            u = (phase - half) / (1 - stance)
            slope = -speed * seconds * (1 - stance) * 0.55
            place = (
                (1 + 2 * u) * (1 - u) ** 2 * -reach / 2 + u * (1 - u) ** 2 * slope
                + u * u * (3 - 2 * u) * reach / 2 + u * u * (u - 1) * slope
            )
            up = height.at(phase)
        return width * mirror, up, place + 0.02, foot_yaw * mirror, heel.at(phase)

    def channels(phase):
        ahead = -math.sin(TAU * phase)  # 1 when the left foot is furthest forwards.
        late = -math.sin(TAU * (phase - 0.04))
        on_left = math.cos(TAU * phase)
        beat = math.cos(2 * TAU * phase)
        beat_late = math.cos(2 * TAU * (phase - 0.06))
        values = {
            "hx": sway * on_left, "hy": bob * beat * (1 if rises else -1) - crouch,
            "hyaw": -hip_turn * ahead, "hroll": hip_roll * on_left, "hpitch": lean * 0.8 + 1.5 * beat,
            "cyaw": chest_turn * late, "cpitch": lean + 1.5 * beat_late, "croll": -hip_roll * 0.55 * on_left,
            "nyaw": chest_turn * 0.12 * late, "npitch": lean * 0.25 - 1.2 * beat_late, "nroll": -0.8 * on_left,
        }
        for side, forwards, weight in (("l", -late, arms[0]), ("r", late, arms[1])):
            ahead_only = max(forwards, 0.0)
            values[side + "z"] = weight * (arm * forwards + bend * 0.2)
            values[side + "y"] = weight * (bend * 0.45 + (0.05 + bend * 0.3) * ahead_only + abs(forwards) * arm * 0.12)
            values[side + "x"] = weight * (-0.07 * ahead_only - 0.02)
        return values

    return Clip(name, round(seconds * 60), loop=True, feet=feet, channels=channels, weapon=weapon, base=base, note=note)


def breathe(depth=1.0, sway=1.0, cycles=2):
    """Breathing in the chest, slow weight shift in the hips, and a head that trails them."""
    def channels(phase):
        breath = math.sin(TAU * cycles * phase)
        late = math.sin(TAU * cycles * (phase - 0.05))
        shift = math.sin(TAU * phase)
        return {
            "hy": -0.0035 * depth * (1 - breath), "hx": 0.012 * sway * shift, "hroll": 1.3 * sway * shift,
            "hyaw": 1.5 * sway * math.sin(TAU * (phase - 0.1)),
            "cpitch": -1.5 * depth * breath, "croll": -1.0 * sway * shift, "cyaw": 1.2 * sway * math.sin(TAU * (phase - 0.18)),
            "npitch": 1.0 * depth * late, "nroll": 1.2 * sway * math.sin(TAU * (phase - 0.15)),
            "ly": 0.006 * depth * late, "ry": 0.006 * depth * late,
            "lx": 0.006 * depth * late, "rx": 0.006 * depth * late,
            "b": 1.5 * depth * late, "gpitch": 0.8 * depth * late, "gy": 0.004 * depth * breath, "py": 0.004 * depth * breath,
        }
    return channels


FALL_ARMS = {"lx": 0.075, "ly": -0.405, "lz": 0.03, "rx": 0.075, "ry": -0.405, "rz": 0.03, "lf": 0.3, "rf": 0.3}

MOVEMENT = [
    Clip("Idle", 300, loop=True, channels=breathe(), base=dict(
        FALL_ARMS, hx=0.014, hroll=2.2, hyaw=-4, croll=-1.6, cyaw=2, nyaw=3, nroll=-2, lx=0.085, lz=0.045),
        left=[(0, 0, 0.07, -0.015, 4)], right=[(0, 0, -0.095, 0.05, -16)],
        note="Breath, weight on one leg, soft knees"),
    gait("Walk", 1.45, 1.0, 0.6, 0.075, bob=0.016, lean=2.5, sway=0.02, hip_turn=8, chest_turn=7, hip_roll=4.5,
         arm=0.17, base=FALL_ARMS, width=0.062, note="Heel strike, hip sway, arms against the legs"),
    gait("Jog_Fwd", 4.4, 0.64, 0.31, 0.2, bob=0.032, rises=False, lean=17, sway=0.012, hip_turn=12, chest_turn=16,
         hip_roll=4, arm=0.17, bend=0.36, crouch=0.045, toe_off=52, strike=-8, base=dict(FALL_ARMS, lf=0.7, rf=0.7, lx=0.1, rx=0.1),
         width=0.035, kick=0.4, note="A flight phase and bent arms"),
    gait("Sprint", 7.2, 0.5, 0.235, 0.34, bob=0.036, rises=False, lean=33, sway=0.008, hip_turn=15, chest_turn=20,
         hip_roll=3, arm=0.2, bend=0.42, crouch=0.065, toe_off=58, strike=4, base=dict(FALL_ARMS, lf=0.85, rf=0.85, lx=0.09, rx=0.09),
         width=0.022, kick=1.0, note="Deep lean, long reach, high heel"),
    Clip("Crouch_Idle", 240, loop=True, channels=breathe(0.8, 0.5), base=dict(
        hy=-0.33, hz=-0.06, hpitch=22, hyaw=-14, cpitch=30, cyaw=-6, npitch=2, lx=0.1, ly=-0.27, lz=0.27, rx=0.12, ry=-0.3, rz=0.2,
        lf=0.4, rf=0.4, lk=10, rk=12), left=[(0, 0, 0.11, 0.17, 6)], right=[(0, 0, -0.13, -0.17, -24)],
        note="Low, balanced, ready to move"),
    gait("Crouch_Fwd", 1.9, 0.86, 0.56, 0.1, bob=0.014, lean=30, sway=0.02, hip_turn=10, chest_turn=7, hip_roll=3, arm=0.1,
         crouch=0.28, toe_off=44, strike=-6, width=0.075, base=dict(lx=0.12, ly=-0.29, lz=0.2, rx=0.12, ry=-0.29, rz=0.2, lf=0.4, rf=0.4),
         note="The head stays level"),
]


def air_feet(side, phase):
    wave = math.sin(TAU * phase + (0 if side == "L" else 2.2))
    if side == "L":
        return 0.02, -0.52 + 0.015 * wave, 0.2 + 0.02 * wave, 4, 24
    return -0.03, -0.655 + 0.015 * wave, -0.16 + 0.02 * wave, -6, 42


def air(phase):
    wave, late = math.sin(TAU * phase), math.sin(TAU * phase - 0.9)
    return {"cpitch": 1.5 * wave, "npitch": 1.5 * late, "ly": 0.025 * wave, "ry": 0.025 * late, "lx": 0.012 * late, "croll": 1.2 * late}


def swim_feet(side, phase):
    mirror = 1 if side == "L" else -1
    out = Curve([(0, 0.0), (0.3, 0.02), (0.52, 0.12), (0.62, 0.24), (0.76, 0.03)], 1.0, True).at(phase)
    drop = Curve([(0, -0.735), (0.3, -0.72), (0.52, -0.42), (0.62, -0.55), (0.76, -0.735)], 1.0, True).at(phase)
    fold = Curve([(0, -0.03), (0.3, -0.05), (0.52, -0.06), (0.62, -0.1), (0.76, -0.04)], 1.0, True).at(phase)
    point = Curve([(0, 62), (0.3, 60), (0.52, 10), (0.62, 20), (0.76, 62)], 1.0, True).at(phase)
    return out * mirror, drop, fold, (4 + 120 * max(out - 0.05, 0)) * mirror, point


def tread_feet(side, phase):
    mirror = 1 if side == "L" else -1
    wave = TAU * phase + (0 if side == "L" else math.pi)
    return (0.04 + 0.05 * math.cos(wave)) * mirror, -0.6 + 0.07 * math.sin(wave), 0.1 + 0.11 * math.sin(wave + 0.6), 8 * mirror, 32 + 14 * math.sin(wave)


def tread(phase):
    wave, slow = math.sin(TAU * 2 * phase), math.sin(TAU * phase)
    return {
        "hy": 0.018 * wave, "croll": 2 * slow, "cyaw": 3 * slow, "npitch": -1.5 * wave,
        "lx": 0.07 * math.sin(TAU * 2 * phase + 1), "rx": 0.07 * math.sin(TAU * 2 * phase + 1),
        "lz": 0.05 * math.cos(TAU * 2 * phase + 1), "rz": 0.05 * math.cos(TAU * 2 * phase + 1),
        "ly": 0.02 * wave, "ry": 0.02 * wave,
    }


LANDING = Clip("Jump_Land", 54, [
    (0, dict(hy=-0.03, cpitch=4, hpitch=2, npitch=8, lx=0.29, ly=-0.2, lz=0.08, rx=0.31, ry=-0.14, rz=-0.02, lh=30, rh=34)),
    (4, dict(hy=-0.1, lh=0, rh=0)),
    (9, dict(hy=-0.36, hz=-0.07, cpitch=36, hpitch=26, npitch=14, lx=0.24, ly=-0.34, lz=0.16, rx=0.26, ry=-0.33, rz=0.1)),
    (14, dict(hy=-0.37, cpitch=38, npitch=12)),
    (30, dict(hy=-0.07, hz=-0.01, cpitch=5, hpitch=4, npitch=-1, lx=0.12, ly=-0.39, lz=0.02, rx=0.12, ry=-0.39, rz=0.0)),
    (54, dict(FALL_ARMS, hy=-0.02, hz=0, cpitch=0, hpitch=0, npitch=0, lf=0.3, rf=0.3)),
], left=[(0, 0, 0.1, 0.06, 6)], right=[(0, 0, -0.11, -0.05, -10)], base=dict(lf=0.2, rf=0.2, lk=8, rk=8),
    note="Toes first, deep absorb, slight overshoot")

MOVEMENT += [
    Clip("Jump", 90, loop=True, feet=air_feet, hip_feet=True, channels=air, base=dict(
        hy=0.0, hpitch=8, cpitch=5, npitch=4, hyaw=-6, cyaw=4, lx=0.29, ly=-0.2, lz=0.08, rx=0.31, ry=-0.13, rz=-0.06, lf=0.15, rf=0.15,
        le=30, re=30), note="One knee up, arms open for balance"),
    LANDING,
    Clip("Swim_Fwd", 96, [
        (0, dict(lx=0.0, ly=0.41, lz=0.08, rx=0.0, ry=0.41, rz=0.08, cpitch=78, hpitch=82, npitch=52, le=50, re=50)),
        (26, dict(lx=0.0, ly=0.415, lz=0.08, rx=0.0, ry=0.415, rz=0.08)),
        (42, dict(lx=0.3, ly=0.22, lz=0.14, rx=0.3, ry=0.22, rz=0.14, cpitch=70, npitch=30)),
        (54, dict(lx=0.1, ly=-0.08, lz=0.3, rx=0.1, ry=-0.08, rz=0.3, cpitch=60, hpitch=78, npitch=16)),
        (62, dict(lx=-0.05, ly=0.0, lz=0.27, rx=-0.05, ry=0.0, rz=0.27)),
        (76, dict(lx=-0.01, ly=0.36, lz=0.13, rx=-0.01, ry=0.36, rz=0.13, cpitch=75, npitch=44)),
    ], loop=True, feet=swim_feet, hip_feet=True, base=dict(lf=0.05, rf=0.05, hy=0.0), note="Breaststroke: pull, breathe, kick, glide"),
    Clip("Swim_Idle", 180, loop=True, feet=tread_feet, hip_feet=True, channels=tread, base=dict(
        hpitch=6, cpitch=8, npitch=-4, lx=0.27, ly=-0.12, lz=0.2, rx=0.27, ry=-0.12, rz=0.2, lf=0.08, rf=0.08, le=25, re=25),
        note="Sculling hands and cycling legs"),
]


# --- Combat -----------------------------------------------------------------


def keys(guard, *rows):
    """Starts from the guard and returns to it: a row of just a frame number.

    The swing plane holds until the row before its next key, so a cut stays in one plane.
    """
    rows = [(0, guard)] + [(row, guard) if isinstance(row, int) else row for row in rows]
    rows = [(time, dict(values)) for time, values in rows]
    for channel in ("t", "e"):
        value = guard.get(channel)
        for (_, values), (_, following) in zip(rows, rows[1:]):
            value = values.get(channel, value)
            if channel in following and value is not None:
                values[channel] = value
    return rows


FEET = dict(left=[(0, 0, 0.1, 0.2, 8)], right=[(0, 0, -0.13, -0.18, -48)])
FISTS = dict(hyaw=-28, hy=-0.07, hz=0.01, cyaw=-30, cpitch=7, nyaw=-3, npitch=4,
             lx=0.0, ly=-0.03, lz=0.27, rx=0.0, ry=-0.06, rz=0.17, lf=1, rf=1, le=8, re=8)
SWORD = dict(hyaw=-26, hy=-0.07, hz=0.01, hpitch=2, cyaw=-24, cpitch=6, croll=0, nyaw=-2, npitch=2, t=90, a=-52, r=0.41, b=22, e=-10,
             px=-0.16, py=0, pz=0, lx=0.15, ly=-0.3, lz=0.06, lf=0.45, le=15, hroll=0, hpitch_=0)
SWORD.pop("hpitch_")
GREAT = dict(hyaw=-32, hy=-0.1, hz=0, hpitch=3, cyaw=-36, cpitch=8, croll=0, nyaw=-4, npitch=2, t=90, a=-58, r=0.3, b=38, e=-12, px=-0.1, py=0,
             pz=0.04, on2=1, hroll=0)
SPEAR = dict(hyaw=-48, hy=-0.1, hz=0, hpitch=2, cyaw=-52, cpitch=5, croll=0, nyaw=-6, npitch=2, t=90, a=-82, r=0.3, b=6, e=-6, px=-0.17, py=0, pz=0.0,
             on2=1, slide=-0.08, hroll=0)
PISTOL_LOW = dict(hyaw=-10, hy=-0.03, hz=0, hpitch=1, cyaw=-8, cpitch=2, croll=0, nyaw=3, npitch=0, gx=-0.2, gy=-0.42, gz=0.1, gyaw=0, gpitch=-68, groll=0,
                  on2=0, lx=0.085, ly=-0.4, lz=0.04, lf=0.3)
PISTOL_AIM = dict(hyaw=-16, hy=-0.05, hz=0.01, hpitch=2, cyaw=-14, cpitch=5, nyaw=-2, npitch=3, nroll=-2, gx=-0.02, gy=0.13, gz=0.43, gyaw=0, gpitch=0,
                  on2=1, croll=0)
RIFLE_LOW = dict(hyaw=-22, hy=-0.05, hz=0, hpitch=2, cyaw=-26, cpitch=4, croll=0, nyaw=4, npitch=0, nroll=0, gx=-0.12, gy=-0.17, gz=0.17, gyaw=24, gpitch=-32,
                 groll=0, on2=1)
RIFLE_AIM = dict(hyaw=-30, hy=-0.07, hz=0.02, hpitch=3, cyaw=-34, cpitch=8, croll=-2, nyaw=-5, npitch=5, nroll=-9, gx=-0.085, gy=0.045, gz=0.2, gyaw=0,
                 gpitch=0, groll=0, on2=1)


def armed_run(name, weapon, speed=5.2, arms=(1, 0), **base):
    return gait(name, speed, 0.6, 0.28, 0.24, bob=0.03, rises=False, lean=18, sway=0.01, hip_turn=12, chest_turn=11, hip_roll=3.5,
                arm=0.18, bend=0.38, crouch=0.055, toe_off=54, strike=-4, width=0.03, kick=0.6, weapon=weapon, arms=arms,
                base=dict(FALL_ARMS, lf=0.75, lx=0.1, **base), note="Runs with the weapon carried")


COMBAT = [
    # Bare hands.
    Clip("Fist_Idle", 150, loop=True, channels=breathe(1.4, 0.8), base=FISTS, note="Boxing guard", **FEET),
    Clip("Fist_Combo", 104, keys(
        FISTS,
        (5, dict(cyaw=-38, hyaw=-32, lz=0.2, hz=-0.01)),
        (10, dict(cyaw=-52, hyaw=-34, hz=0.07, lx=-0.04, ly=0.03, lz=0.435, cpitch=10)),
        (13, dict(lz=0.43, cyaw=-52)),
        (20, dict(lx=0.0, ly=-0.03, lz=0.24, cyaw=-34, rz=0.12, rx=0.03, hyaw=-34)),
        (27, dict(hyaw=22, rh=30)),
        (29, dict(cyaw=36, hz=0.12, rx=-0.09, ry=0.04, rz=0.435, cpitch=13, hy=-0.1, lz=0.18, ly=-0.02)),
        (33, dict(cyaw=39, rz=0.43, hyaw=26)),
        (44, dict(cyaw=30, rx=0.02, ry=-0.12, rz=0.16, lx=0.17, ly=-0.27, lz=0.1, hyaw=30, hy=-0.17, croll=5, cpitch=16)),
        (50, dict(hyaw=-10, hy=-0.07)),
        (54, dict(cyaw=-46, lx=-0.13, ly=0.16, lz=0.3, hy=-0.02, croll=-7, cpitch=-2, npitch=-4, hz=0.13, lh=20, le=-10)),
        (59, dict(cyaw=-56, lx=-0.18, ly=0.23, lz=0.24, hyaw=-20)),
        (72, dict(cyaw=-50, lx=-0.14, ly=0.17, lz=0.25, npitch=0, hy=-0.03)),
        (100, dict(FISTS, rh=0, lh=0)), (104, dict(FISTS, rh=0, lh=0)),
    ), left=[(0, 0, 0.1, 0.2, 8), (5, 11, 0.1, 0.3, 6), (76, 88, 0.1, 0.2, 8)],
        right=[(0, 0, -0.13, -0.18, -48), (28, 34, -0.13, -0.1, -20), (80, 94, -0.13, -0.18, -48)], note="Jab, cross, uppercut"),
    Clip("Fist_Heavy", 78, keys(
        dict(FISTS, rfx=0, rfy=0, rfz=0, rfp=0, rk=0),
        (12, dict(hyaw=-50, cyaw=-60, hy=-0.13, hz=-0.04, rx=0.1, rz=0.1, cpitch=10)),
        (19, dict(hyaw=-6, rfx=-0.12, rfy=0.42, rfz=0.1, rfp=30, rk=50, hy=-0.06, hz=0.08)),
        (25, dict(hyaw=62, cyaw=24, rfx=0.02, rfy=0.95, rfz=0.78, rfp=52, rk=78, hpitch=-14, cpitch=-15, croll=-16, hroll=22, hy=-0.02,
                  hz=0.1, npitch=6, nyaw=6, rx=0.26, ry=-0.3, rz=-0.1, lx=0.04, lz=0.2, lh=14)),
        (28, dict(hyaw=80, cyaw=34, rfx=0.32, rfy=0.97, rfz=0.68, rfp=50)),
        (34, dict(hyaw=92, rfx=0.5, rfy=0.78, rfz=0.45)),
        (46, dict(hyaw=36, cyaw=10, rfx=0.2, rfy=0.22, rfz=0.32, rfp=20, hpitch=4, cpitch=9, croll=0, hroll=0, hy=-0.1, rk=20)),
        (54, dict(rfx=0, rfy=0, rfz=0.26, rfp=0, hyaw=10, hy=-0.13, rx=0.02, ry=-0.08, rz=0.18, lh=0)),
        (64, dict(rfz=0.0)), 74, 78,
    ), note="Roundhouse kick", **FEET),
    # One-handed sword.
    Clip("Sword_Idle", 180, loop=True, weapon="sword", channels=breathe(1.2, 0.8), base=SWORD, note="Point towards the opponent", **FEET),
    armed_run("Sword_Run", "sword", t=90, a=-105, r=0.42, b=-168, e=12, px=-0.17, pz=-0.06),
    Clip("Sword_Combo", 150, keys(
        SWORD,
        # Falling cut from the right shoulder.
        (9, dict(t=-38, a=-104, b=-158, e=0, r=0.4, px=-0.06, cyaw=-58, hyaw=-42, cpitch=0, croll=5, hz=-0.03, lx=0.02, ly=-0.12, lz=0.3)),
        (12, dict(hyaw=-10, a=-88, b=-138)),
        (15, dict(a=-8, b=-8, r=0.46, cyaw=12, hz=0.15, hy=-0.13, cpitch=13)),
        (18, dict(a=66, b=104, cyaw=42, hyaw=22, r=0.42, croll=-5, lx=0.2, ly=-0.26, lz=-0.1, px=0)),
        (24, dict(a=80, b=134, cyaw=50, hyaw=27, cpitch=15, hz=0.18)),
        (34, dict(a=78, b=130, cyaw=47)),
        # Level cut back to the right.
        (41, dict(t=8, a=92, b=152, cyaw=58, hyaw=34, hz=0.15, cpitch=9, r=0.36)),
        (45, dict(hyaw=2, a=74, b=118)),
        (48, dict(a=2, b=0, cyaw=2, r=0.47, hz=0.26, hy=-0.14)),
        (51, dict(a=-68, b=-100, cyaw=-44, hyaw=-30, r=0.44, lx=0.24, ly=-0.18, lz=0.02)),
        (57, dict(a=-84, b=-128, cyaw=-54, hyaw=-36, cpitch=6)),
        (66, dict(a=-84, b=-126, cyaw=-54)),
        # Rising spin into a vertical cut.
        (76, dict(t=88, a=112, b=172, r=0.36, px=-0.05, cyaw=-30, hyaw=-34, cpitch=-10, hy=-0.05, hz=0.2, npitch=-4, lx=0.12, ly=0.1, lz=0.26, lh=16)),
        (81, dict(a=122, b=186, cpitch=-13, hyaw=-14)),
        (84, dict(a=92, b=128)),
        (87, dict(a=14, b=16, r=0.47, cyaw=6, cpitch=20, hy=-0.18, hz=0.4, lh=0)),
        (90, dict(a=-36, b=-46, cyaw=14, hyaw=6, cpitch=32, hpitch=14, hy=-0.25, lx=0.24, ly=-0.22, lz=-0.16, npitch=4)),
        (97, dict(a=-42, b=-56, cpitch=34, hy=-0.265)),
        (112, dict(a=-42, b=-52, cpitch=31, hy=-0.25, hz=0.38)),
        (128, dict(t=90, a=-56, b=0, cpitch=12, hpitch=4, hy=-0.1, hz=0.12)),
        144, 150,
    ), weapon="sword", left=[(0, 0, 0.1, 0.2, 8), (10, 16, 0.11, 0.42, 6), (79, 87, 0.12, 0.72, 4), (116, 130, 0.1, 0.2, 8)],
        right=[(0, 0, -0.13, -0.18, -48), (42, 49, -0.14, 0.02, -40), (83, 91, -0.12, 0.16, -36), (124, 138, -0.13, -0.18, -48)],
        note="Falling cut, return cut, overhead cut"),
    Clip("Sword_Heavy", 100, keys(
        dict(SWORD, spin=0, leap=0),
        (18, dict(t=4, a=-118, b=-176, r=0.38, px=-0.05, e=0, cyaw=-74, hyaw=-56, hy=-0.2, cpitch=12, hz=-0.06, lx=-0.04, ly=-0.08, lz=0.34)),
        (30, dict(a=-124, b=-184, cyaw=-78, hyaw=-58, hy=-0.215)),
        (35, dict(hyaw=-26, spin=20)),
        (39, dict(a=-60, b=-92, cyaw=-34, hy=-0.14, spin=90, hz=0.02, r=0.46)),
        (44, dict(a=-14, b=-22, cyaw=8, spin=240, hyaw=8, lx=0.3, ly=-0.12, lz=-0.06, leap=0.05)),
        (49, dict(a=34, b=62, cyaw=34, spin=346, hyaw=22, hy=-0.18, leap=0)),
        (55, dict(a=66, b=112, cyaw=48, spin=360, hyaw=26, r=0.42, cpitch=15)),
        (72, dict(a=68, b=116, cyaw=46, hy=-0.17, spin=360)),
        (92, dict(SWORD, spin=360)), (100, dict(SWORD, spin=360)),
    ), weapon="sword", left=[(0, 0, 0.1, 0.2, 8), (74, 86, 0.1, 0.2, 8)], right=[(0, 0, -0.13, -0.18, -48), (48, 54, -0.15, -0.16, -44)],
        note="Charge, then a full spinning cut"),
    Clip("Sword_Finisher", 170, keys(
        dict(SWORD, leap=0, tuck=0, mz=0, spin=0),
        # Gather.
        (20, dict(t=60, a=-88, b=-120, r=0.4, e=0, cyaw=-66, hyaw=-52, hy=-0.27, cpitch=22, hpitch=12, hz=-0.05, lx=0.0, ly=-0.12, lz=0.33, npitch=-6)),
        (38, dict(a=-92, b=-126, cyaw=-70, hy=-0.29, mz=0, leap=0, tuck=0)),
        # Rising cut into a leap.
        (42, dict(hyaw=-16, hy=-0.1)),
        (46, dict(a=-6, b=0, cyaw=6, r=0.47, leap=0.12, mz=0.25, cpitch=2)),
        (50, dict(t=80, a=78, b=104, cyaw=22, hyaw=12, cpitch=-14, hpitch=-6, leap=0.45, tuck=0.05, mz=0.45, lx=0.26, ly=-0.16, lz=-0.1)),
        (64, dict(t=88, a=116, b=182, r=0.36, cyaw=-22, hyaw=-20, cpitch=-20, hpitch=-8, leap=0.86, tuck=0.22, mz=0.75, npitch=10, px=-0.03,
                  lx=0.06, ly=0.18, lz=0.26, on2=0)),
        (74, dict(a=124, b=194, leap=0.8, tuck=0.24, mz=0.92, cpitch=-23, npitch=16)),
        # Falling cut that lands with the body behind it.
        (78, dict(a=96, b=130, hpitch=6)),
        (82, dict(a=10, b=6, r=0.47, leap=0.16, tuck=0.02, mz=1.12, cpitch=30, cyaw=8, hyaw=0)),
        (85, dict(a=-44, b=-34, leap=0, tuck=0, mz=1.15, cpitch=46, hpitch=26, hy=-0.4, cyaw=16, hyaw=8, npitch=8, lx=0.3, ly=-0.04, lz=-0.22)),
        (92, dict(a=-50, b=-40, hy=-0.43, cpitch=50, npitch=2)),
        (116, dict(a=-49, b=-38, hy=-0.42, cpitch=48, npitch=-6)),
        # Rise and flick the blade clean.
        (132, dict(t=20, a=-70, b=-70, r=0.44, hy=-0.12, cpitch=8, hpitch=4, cyaw=-20, hyaw=-20, npitch=0, lx=0.15, ly=-0.3, lz=0.06)),
        (137, dict(a=-96, b=-128, cyaw=-34)),
        (146, dict(a=-94, b=-124, cyaw=-32, mz=1.15)),
        (164, dict(SWORD, mz=1.15, leap=0, tuck=0)), (170, dict(SWORD, mz=1.15, leap=0, tuck=0)),
    ), weapon="sword", left=[(0, 0, 0.1, 0.2, 8), (40, 46, 0.1, 0.24, 6)], right=[(0, 0, -0.13, -0.18, -48), (76, 84, -0.15, -0.3, -30), (124, 136, -0.13, -0.18, -48)],
        note="Launching cut, leap, and a falling cut to one knee"),
    # Greatsword.
    Clip("Great_Idle", 210, loop=True, weapon="greatsword", channels=breathe(1.3, 0.9), base=GREAT, note="Both hands, weight low", **FEET),
    armed_run("Great_Run", "greatsword", speed=4.6, t=90, a=-20, r=0.24, b=148, e=16, px=-0.15, py=-0.02, pz=0.02),
    Clip("Great_Combo", 168, keys(
        GREAT,
        (18, dict(t=-28, a=-88, b=-146, r=0.3, e=0, px=-0.06, cyaw=-76, hyaw=-54, hy=-0.12, hz=-0.06, cpitch=2)),
        (24, dict(a=-92, b=-154, cyaw=-80)),
        (28, dict(hyaw=-16, hz=0.06)),
        (30, dict(a=-52, b=-78, cyaw=-36)),
        (34, dict(a=14, b=18, r=0.39, cyaw=22, hy=-0.2, hz=0.2, cpitch=16, px=0)),
        (38, dict(a=58, b=94, r=0.33, cyaw=58, hyaw=34)),
        (47, dict(a=74, b=126, cyaw=72, hyaw=42, cpitch=18, hz=0.24)),
        (62, dict(a=74, b=126, cyaw=71)),
        (76, dict(t=14, a=82, b=142, cyaw=80, hyaw=52, hz=0.18, hy=-0.16, r=0.3)),
        (82, dict(hyaw=14)),
        (84, dict(a=44, b=70, cyaw=38)),
        (88, dict(a=-14, b=-18, r=0.39, cyaw=-20, hz=0.34, hy=-0.2, cpitch=13)),
        (92, dict(a=-58, b=-92, r=0.33, cyaw=-60, hyaw=-36)),
        (101, dict(a=-74, b=-124, cyaw=-74, hyaw=-46, cpitch=9)),
        (118, dict(a=-74, b=-122, cyaw=-72, hz=0.3)),
        (140, dict(t=70, a=-62, b=10, cyaw=-44, hyaw=-36, hz=0.08, hy=-0.11)),
        160, 168,
    ), weapon="greatsword", left=[(0, 0, 0.1, 0.2, 8), (26, 34, 0.13, 0.46, 10), (124, 140, 0.1, 0.2, 8)],
        right=[(0, 0, -0.13, -0.18, -48), (80, 90, -0.16, 0.08, -40), (134, 150, -0.13, -0.18, -48)], note="Two wide, heavy sweeps"),
    Clip("Great_Heavy", 150, keys(
        GREAT,
        (24, dict(t=88, a=84, b=146, r=0.3, e=0, px=-0.02, py=0.06, cyaw=-22, hyaw=-24, cpitch=-14, hpitch=-6, hy=-0.05, hz=-0.08, npitch=-2)),
        (40, dict(a=94, b=164, cpitch=-20, hz=-0.1, lh=18)),
        (45, dict(hz=0.08, hpitch=8)),
        (48, dict(a=70, b=96, cpitch=2)),
        (52, dict(a=2, b=8, r=0.4, cpitch=34, hy=-0.24, hz=0.28, cyaw=0, hyaw=-6, py=0, lh=0)),
        (55, dict(a=-42, b=-30, cpitch=50, hpitch=24, hy=-0.34, npitch=14)),
        (58, dict(a=-39, b=-26, cpitch=47, hy=-0.325)),
        (64, dict(a=-42, b=-30, cpitch=50, hy=-0.34)),
        (92, dict(a=-42, b=-29, cpitch=48, hpitch=23, hy=-0.33, npitch=4)),
        (116, dict(a=-52, b=10, cpitch=18, hpitch=8, hy=-0.16, hz=0.1, cyaw=-20, hyaw=-22)),
        140, 150,
    ), weapon="greatsword", left=[(0, 0, 0.1, 0.2, 8), (42, 51, 0.13, 0.55, 8), (104, 122, 0.1, 0.2, 8)],
        right=[(0, 0, -0.13, -0.18, -48)], note="Overhead slam that sticks in the ground"),
    Clip("Great_Finisher", 210, keys(
        dict(GREAT, spin=0, leap=0, tuck=0, mz=0),
        (22, dict(t=6, a=-90, b=-150, r=0.3, e=0, px=-0.05, cyaw=-80, hyaw=-58, hy=-0.2, hz=-0.05, cpitch=12, spin=0)),
        (34, dict(a=-92, b=-154, hy=-0.22, spin=4)),
        # Two turns that gather speed.
        (46, dict(a=-20, b=-34, r=0.4, cyaw=-10, hyaw=-4, spin=150, hz=0, cpitch=8, hy=-0.16)),
        (56, dict(a=-10, b=-20, r=0.41, spin=360, mz=0.2, leap=0.02)),
        (65, dict(a=-12, b=-22, spin=590, mz=0.4)),
        (73, dict(t=60, a=20, b=40, spin=705, mz=0.6, leap=0.08, cpitch=-4, r=0.36)),
        # Leap and split the ground.
        (86, dict(t=88, a=94, b=164, r=0.3, spin=720, leap=0.8, tuck=0.2, mz=0.95, cpitch=-24, hpitch=-8, cyaw=-10, hyaw=-14, npitch=12, py=0.06, hy=-0.05)),
        (96, dict(a=98, b=172, leap=0.74, tuck=0.22, mz=1.12, cpitch=-27, npitch=18)),
        (100, dict(a=74, b=104, hpitch=8)),
        (104, dict(a=4, b=6, r=0.4, leap=0.12, tuck=0, mz=1.3, cpitch=32, cyaw=2, py=0)),
        (107, dict(a=-44, b=-30, leap=0, mz=1.33, cpitch=54, hpitch=28, hy=-0.42, hyaw=-4, npitch=14)),
        (111, dict(a=-40, b=-25, hy=-0.4, cpitch=50)),
        (117, dict(a=-44, b=-30, hy=-0.43, cpitch=54)),
        (150, dict(a=-44, b=-29, hy=-0.42, cpitch=52, npitch=0)),
        # Drag it free and shoulder it.
        (172, dict(a=-60, b=24, r=0.3, cpitch=10, hpitch=4, hy=-0.12, cyaw=-34, hyaw=-30, npitch=2)),
        (200, dict(GREAT, spin=720, mz=1.33)), (210, dict(GREAT, spin=720, mz=1.33)),
    ), weapon="greatsword", left=[(0, 0, 0.1, 0.2, 8), (98, 105, 0.15, 0.3, 10), (160, 176, 0.1, 0.2, 8)],
        right=[(0, 0, -0.13, -0.18, -48), (98, 106, -0.16, -0.24, -30), (166, 184, -0.13, -0.18, -48)],
        note="Two spinning cuts, a leap, and a slam"),
    # Spear.
    Clip("Spear_Idle", 180, loop=True, weapon="spear", channels=breathe(1.1, 0.8), base=SPEAR, note="Side on, point forwards", left=[(0, 0, 0.08, 0.24, 4)],
         right=[(0, 0, -0.1, -0.22, -66)]),
    armed_run("Spear_Run", "spear", t=90, a=-92, r=0.38, b=24, e=-4, px=-0.18, pz=-0.02),
    Clip("Spear_Combo", 156, keys(
        SPEAR,
        # Two thrusts.
        (9, dict(pz=-0.13, cyaw=-68, hyaw=-56, hz=-0.06, slide=0.02, b=3)),
        (14, dict(hyaw=-26, hz=0.12)),
        (17, dict(pz=0.3, a=-68, cyaw=-22, hz=0.3, hy=-0.18, slide=-0.36, b=4, cpitch=14)),
        (20, dict(pz=0.32, cyaw=-19)),
        (32, dict(pz=-0.1, a=-80, cyaw=-60, hyaw=-50, hz=0.1, slide=0.0, b=6)),
        (37, dict(hyaw=-18)),
        (40, dict(pz=0.34, a=-56, cyaw=-8, hz=0.44, hy=-0.22, slide=-0.38, b=10, cpitch=17)),
        (44, dict(pz=0.35, cyaw=-9)),
        # Wide sweep from the right.
        (62, dict(t=6, a=-84, b=-106, e=0, r=0.32, px=-0.05, pz=0.02, py=-0.1, cyaw=-84, hyaw=-62, hz=0.1, hy=-0.15, slide=-0.12, cpitch=6)),
        (68, dict(hyaw=-20, b=-92)),
        (74, dict(a=-10, b=4, r=0.36, cyaw=2, hz=0.24, hy=-0.2, cpitch=12)),
        (79, dict(a=48, b=76, cyaw=48, hyaw=30, r=0.3, slide=-0.2)),
        (88, dict(a=58, b=100, cyaw=58, hyaw=36, hz=0.26)),
        (106, dict(a=56, b=98, cyaw=57)),
        (130, dict(t=70, a=-60, b=20, r=0.3, cyaw=-30, hyaw=-32, hz=0.06, px=-0.14, py=0, pz=0, slide=-0.1)),
        148, 156,
    ), weapon="spear", left=[(0, 0, 0.08, 0.24, 4), (12, 18, 0.08, 0.6, 4), (35, 41, 0.08, 0.78, 4), (114, 130, 0.08, 0.24, 4)],
        right=[(0, 0, -0.1, -0.22, -66), (38, 44, -0.1, 0.0, -56), (122, 138, -0.1, -0.22, -66)], note="Two thrusts and a wide sweep"),
    Clip("Spear_Heavy", 126, keys(
        SPEAR,
        (20, dict(pz=-0.24, py=0.1, a=-88, cyaw=-88, hyaw=-70, hz=-0.12, hy=-0.2, slide=0.04, b=-2, cpitch=2)),
        (36, dict(pz=-0.27, cyaw=-92, hz=-0.13, hy=-0.22, mz=0)),
        (41, dict(hyaw=-20, hz=0.1, mz=0.3, on2=1)),
        (45, dict(pz=0.36, py=0.06, a=-44, cyaw=8, hz=0.36, hy=-0.25, slide=-0.42, b=4, cpitch=20, mz=0.7, hyaw=2, on2=0, lx=0.24, ly=-0.12, lz=-0.16, lf=0.2)),
        (52, dict(pz=0.42, cyaw=30, mz=0.76)),
        (74, dict(pz=0.41, cyaw=27, hz=0.35, mz=0.77, on2=0)),
        (86, dict(pz=0.02, a=-80, cyaw=-44, slide=-0.1, hz=0.14, hy=-0.14, hyaw=-36, on2=1)),
        (112, dict(SPEAR, mz=0.77, py=0)), (126, dict(SPEAR, mz=0.77, py=0)),
    ), weapon="spear", left=[(0, 0, 0.08, 0.24, 4), (37, 45, 0.08, 0.64, 4), (82, 96, 0.08, 0.24, 4)],
        right=[(0, 0, -0.1, -0.22, -66), (40, 48, -0.12, -0.24, -50), (90, 104, -0.1, -0.22, -66)], note="Long one-handed lunge with the whole body"),
    Clip("Spear_Finisher", 200, keys(
        dict(SPEAR, spin=0, leap=0, tuck=0, mz=0),
        # Sweep low through a full turn.
        (18, dict(t=0, a=-86, b=-112, e=-14, r=0.3, px=-0.05, py=-0.16, cyaw=-84, hyaw=-64, hy=-0.3, cpitch=22, hz=-0.04, slide=-0.1, spin=0)),
        (28, dict(a=-88, b=-116, spin=2)),
        (38, dict(a=-20, b=-10, r=0.34, cyaw=-8, hyaw=-4, spin=170, hy=-0.32)),
        (48, dict(a=20, b=40, cyaw=26, hyaw=14, spin=350, hy=-0.26)),
        # Leap with the point turned down.
        (56, dict(t=88, a=10, b=60, e=0, r=0.32, spin=360, hy=-0.32, cpitch=20, py=0, cyaw=-10, slide=-0.14, leap=0, mz=0.1)),
        (74, dict(a=70, b=196, r=0.34, leap=1.0, tuck=0.26, mz=0.55, cpitch=-16, hpitch=-6, hy=-0.05, cyaw=-34, hyaw=-26, npitch=18, slide=-0.18)),
        (86, dict(a=76, b=206, leap=0.96, tuck=0.28, mz=0.75, cpitch=-22, npitch=26)),
        (92, dict(a=10, b=262, r=0.36, cpitch=16, leap=0.5, tuck=0.12)),
        (97, dict(a=-34, b=278, r=0.36, leap=0, tuck=0, mz=0.95, cpitch=38, hpitch=20, hy=-0.4, cyaw=-6, hyaw=-10, npitch=14)),
        (102, dict(a=-36, b=278, hy=-0.43, cpitch=41)),
        (134, dict(a=-35, b=278, hy=-0.42, cpitch=39, npitch=2)),
        # Pull it out with a flourish.
        (152, dict(a=-10, b=330, r=0.34, hy=-0.1, cpitch=4, hpitch=2, cyaw=-30, hyaw=-34, npitch=0)),
        (180, dict(SPEAR, spin=360, b=366, mz=0.95)), (200, dict(SPEAR, spin=360, b=366, mz=0.95)),
    ), weapon="spear", left=[(0, 0, 0.08, 0.24, 4), (90, 97, 0.12, 0.26, 8), (142, 158, 0.08, 0.24, 4)],
        right=[(0, 0, -0.1, -0.22, -66), (90, 98, -0.15, -0.26, -36), (146, 164, -0.1, -0.22, -66)],
        note="Low turning sweep, leap, and a plunging thrust"),
    # Pistol.
    Clip("Pistol_Idle", 210, loop=True, weapon="pistol", channels=breathe(), base=PISTOL_LOW, note="Lowered, finger off the trigger",
         left=[(0, 0, 0.085, 0.05, 6)], right=[(0, 0, -0.1, -0.06, -24)]),
    armed_run("Pistol_Run", "pistol", gx=-0.2, gy=-0.26, gz=0.14, gpitch=-52),
    Clip("Pistol_Fire", 120, [
        (0, PISTOL_LOW), (4, dict(gy=-0.43)), (16, dict(PISTOL_AIM, gy=0.145)), (21, PISTOL_AIM), (29, PISTOL_AIM),
        (31, dict(gpitch=17, gz=0.385, gy=0.155, cpitch=2.5, npitch=1)), (40, PISTOL_AIM), (45, PISTOL_AIM),
        (47, dict(gpitch=17, gz=0.385, gy=0.155, cpitch=2.5, npitch=1)), (56, PISTOL_AIM), (61, PISTOL_AIM),
        (63, dict(gpitch=21, gz=0.375, gy=0.165, cpitch=1.5, npitch=0)), (75, PISTOL_AIM), (90, PISTOL_AIM), (110, PISTOL_LOW), (120, PISTOL_LOW),
    ], weapon="pistol", left=[(0, 0, 0.085, 0.05, 6), (6, 14, 0.12, 0.16, 6), (94, 106, 0.085, 0.05, 6)],
        right=[(0, 0, -0.1, -0.06, -24), (10, 18, -0.13, -0.14, -36), (98, 110, -0.1, -0.06, -24)], note="Raise, three shots with recoil, lower"),
    Clip("Pistol_Reload", 110, [
        (0, PISTOL_AIM), (12, dict(gx=-0.07, gy=0.02, gz=0.27, gpitch=28, groll=-28, on2=1, npitch=14, cpitch=8)),
        (17, dict(on2=1)), (24, dict(on2=0, lx=0.05, ly=-0.38, lz=0.05, lf=0.6)),
        (32, dict(lx=0.045, ly=-0.41, lz=0.0, lf=0.9)), (48, dict(on2=0, lx=-0.1, ly=-0.2, lz=0.24)),
        (54, dict(on2=1, gy=0.02, gpitch=28)), (57, dict(gy=0.045, gpitch=32)), (62, dict(gy=0.02, gpitch=26, groll=-20)),
        (70, dict(gz=0.27, groll=-8, npitch=10)), (74, dict(gz=0.3, gpitch=14)), (90, PISTOL_AIM), (110, dict(PISTOL_AIM, groll=0)),
    ], weapon="pistol", left=[(0, 0, 0.12, 0.16, 6)], right=[(0, 0, -0.13, -0.14, -36)], base=dict(groll=0), note="Drop, fetch, push home, back on target"),
    # Rifle.
    Clip("Rifle_Idle", 210, loop=True, weapon="rifle", channels=breathe(), base=RIFLE_LOW, note="Low ready across the body",
         left=[(0, 0, 0.09, 0.1, 6)], right=[(0, 0, -0.12, -0.1, -32)]),
    armed_run("Rifle_Run", "rifle", arms=(0, 0), gx=-0.13, gy=-0.14, gz=0.16, gyaw=48, gpitch=16, on2=1),
    Clip("Rifle_Fire", 120, [
        (0, RIFLE_LOW), (4, dict(gy=-0.18)), (16, dict(RIFLE_AIM, gy=0.055)), (22, RIFLE_AIM), (29, RIFLE_AIM),
    ] + [
        key for shot in range(6) for key in (
            (30 + shot * 6, dict(gz=0.17, gpitch=1.5 + shot * 0.45, cpitch=6.5, gyaw=0.5 * (-1) ** shot)),
            (34 + shot * 6, dict(gz=0.195, gpitch=0.4 + shot * 0.4, cpitch=7.6, gyaw=0)),
        )
    ] + [(76, RIFLE_AIM), (90, RIFLE_AIM), (110, RIFLE_LOW), (120, RIFLE_LOW)],
        weapon="rifle", left=[(0, 0, 0.09, 0.1, 6), (6, 14, 0.11, 0.2, 6), (94, 106, 0.09, 0.1, 6)],
        right=[(0, 0, -0.12, -0.1, -32), (10, 18, -0.14, -0.18, -46), (98, 110, -0.12, -0.1, -32)], note="Shoulder it, a burst, lower"),
    Clip("Rifle_Reload", 140, [
        (0, RIFLE_AIM), (14, dict(gx=-0.1, gy=-0.08, gz=0.17, gpitch=22, groll=-24, gyaw=10, npitch=16, nroll=0, cpitch=6, on2=1)),
        (20, dict(on2=1)), (28, dict(on2=0, lx=-0.02, ly=-0.22, lz=0.3, lf=0.7)), (36, dict(lx=0.03, ly=-0.37, lz=0.12)),
        (46, dict(lx=0.05, ly=-0.41, lz=-0.01, lf=0.95)), (62, dict(lx=-0.02, ly=-0.25, lz=0.29)),
        (68, dict(lx=-0.04, ly=-0.17, lz=0.31, gy=-0.08, gpitch=22)), (71, dict(gy=-0.055, gpitch=25)), (78, dict(gy=-0.08, gpitch=20, on2=0)),
        (92, dict(on2=1, groll=-8, npitch=9)), (116, dict(RIFLE_AIM, gy=0.05)), (124, RIFLE_AIM), (140, RIFLE_AIM),
    ], weapon="rifle", left=[(0, 0, 0.11, 0.2, 6)], right=[(0, 0, -0.14, -0.18, -46)], note="Magazine out, new one in, back to the shoulder"),
]

ALL = MOVEMENT + COMBAT
