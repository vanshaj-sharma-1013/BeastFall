"""Stray bits in the original files that must not become part of a body (mm; x its left, y up, z front)."""
import numpy as np
def drop(id, p):
    x, y, z = p.T; m = np.zeros(len(p), bool)
    if id == "raccoon": m |= (np.abs(x - 1.5) > 57) & (np.abs(x - 1.5) < 130) & (z > 26) & (y > 1638) & (y < 1676)          # ghosts of whiskers
    return m

def apart(id, axes, shape):
    """Places where neighbouring parts must not grow together."""
    m = np.zeros(shape, bool); at = lambda k, a, b: np.nonzero((axes[k] > a) & (axes[k] < b))[0]
    if id == "mountain_ram":                                                                                                        # ears and horns
        for s in (1, -1): x = at(0, *sorted((6 + s * 66, 6 + s * 150))); y = at(1, 1690, 1775); m[np.ix_(x, y, np.arange(shape[2]))] = True
    return m

# Places where bits hang in a narrow gap and the skin is evened out: x, y, z, radius (mm).
EVEN = dict(mountain_ram=[(87.6, 1735.2, -88, 7), (-74.2, 1744, -79.6, 7)])
FACES = dict(coyote=(-2.5, 1640, 45, 105), raccoon=(1.5, 1700, 40, 100), barn_owl=(-3, 1690, 30, 95), painted_dog=(-8, 1690, 45, 105), bengal_tiger=(-15.5, 1735, 40, 125), gila_monster=(-13, 1770, 40, 110),
    peregrine_falcon=(-15, 1770, 30, 110), wolverine=(4.5, 1735, 40, 105), mountain_ram=(6, 1690, 45, 95), lynx=(47, 1690, 40, 105))
def face(id):
    """Middle and size of the face, in metres."""
    return np.array(FACES[id], float) / 1000 if id in FACES else None
