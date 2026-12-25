"""The strongest blows, cut from the library's own heavy combo.

An animator made that combo: the legs and hips go first, the blade comes last, the free arm keeps
the balance, and the weight always lies over a foot. Only the timing is changed here, never a pose:

- the gathered pose is reached soon, and then only sinks a little further;
- the cut keeps the animator's own few frames;
- the pose after it is held, still moving a little, before the body goes back to its guard.

Frames of the source: gathered at 20, cut 24 to 33, still until 46; turning cut 62 to 72; gathered
at 98, cut 104 to 112; raised at 150, smash 152 to 159, still until 195; stands again at 240.
"""

import moves as mv
import stage

SOURCE = "Sword_Heavy_Combo"


def burst(lib, guard):
    """One cut from the lowest pose to the widest, and back to the guard on her own feet."""
    source = mv.gaze(lib[SOURCE], 6)
    blow = mv.retime(source, (0, 4), (12, 15), (17, 18.5), (25, 21.5), (37, 34), (51, 45))
    blow = mv.join(mv.hold(guard, 0, 3), blow, 9)
    return mv.join(blow, stage.settle(mv.cut(blow, len(blow) - 1), guard, 34), 1)


def ultimate(lib, guard):
    """A rushing cut, a full turn low over the ground, and the smash from high above the head."""
    rush = mv.gaze(lib["Sword_Dash"], 6)
    rush = mv.join(mv.hold(guard, 0, 3), mv.retime(rush, (0, 0), (36, 36)), 8)
    source = mv.gaze(lib[SOURCE], 6)
    rest = mv.retime(source, (0, 88), (15, 98), (20, 102), (31, 113), (39, 122), (53, 136), (65, 148), (75, 151), (84, 160), (110, 192), (142, 222))
    m = mv.join(rush, rest, 18)
    return back(m, guard, 26)


def great_ultimate(lib, guard):
    """The whole combo with the two-handed blade: three turning cuts and the smash."""
    source = mv.gaze(lib[SOURCE], 6)
    m = mv.retime(source, (0, 8), (9, 16), (18, 21.5), (30, 34), (36, 42), (50, 60), (64, 74), (84, 98), (98, 114), (106, 122), (122, 137), (134, 148), (145, 151),
                  (154, 160), (184, 192), (212, 224))
    m = mv.join(mv.hold(guard, 0, 5), m, 14)
    return back(m, guard, 34)


def back(m, guard, length):
    """Fades into the guard while the library's own steps bring the feet home."""
    return mv.join(m, mv.hold(guard, 0, length + 6), length)
