"""Fingers and claws as clean pieces of their own. In the original files they are a few fuzzy splats that run into each other; a body made
from those gets webs and wires. Every finger was read off the original from above (pixels of a grid picture: x, y, half its
width) and is put back in exactly that place, with the height and the colours the original shows there.
FRAME: middle of the picture in m (x, z) and pixels per mm, for the left and the right hand."""
import os, tempfile, numpy as np, texel; from pieces import spots, horn, plug, web, discs, toe_claws, feathers; from scipy.interpolate import PchipInterpolator as Smooth; from scipy.spatial import cKDTree
K = 700 / 170
FRAME = dict(raccoon=((.681, -.060, K), (-.683, -.057, K)), barn_owl=((.656, -.047, K), (-.664, -.051, K)), painted_dog=((.683, -.100, K), (-.707, -.090, K)), lynx=((.697, -.037, K), (-.603, -.039, K)), coyote=((.696, -.120, K), (-.727, -.108, K)),
    mountain_ram=((.738, -.091, K), (-.728, -.087, K)), peregrine_falcon=((.817, -.050, K), (-.850, -.046, K)), gila_monster=((.668, -.100, 10 / 3), (-.695, -.096, 10 / 3)), bengal_tiger=((.605, .190, 10 / 3), (-.638, .188, 10 / 3)), wolverine=((.715, .080, 10 / 3), (-.705, .095, 10 / 3)))
# (kind, flesh, claw): f a finger, t a thumb, c only a claw on a paw that stays
HANDS = {}
HANDS["raccoon"] = ([("f", [(392, 50, 23), (430, 60, 25), (470, 73, 24), (530, 77, 22), (566, 80, 19)], 0), ("f", [(392, 152, 38), (440, 155, 41), (490, 158, 38), (540, 160, 28), (600, 160, 24), (650, 160, 21)], 0),
      ("f", [(425, 277, 34), (470, 277, 38), (520, 282, 36), (570, 289, 26), (640, 292, 23), (684, 294, 20)], 0), ("f", [(400, 415, 40), (450, 412, 47), (510, 418, 42), (560, 422, 36), (620, 421, 27), (674, 421, 23)], 0), ("t", [(222, 590, 46), (250, 630, 32), (268, 665, 26), (282, 698, 19)], 0)],
     [("f", [(1010, 90, 25), (965, 82, 24), (920, 72, 23), (870, 69, 20), (846, 69, 17)], 0), ("f", [(995, 165, 36), (945, 170, 38), (890, 170, 37), (840, 160, 30), (790, 148, 25), (762, 146, 21)], 0),
      ("f", [(990, 268, 36), (940, 272, 40), (880, 277, 36), (830, 282, 27), (760, 283, 24), (722, 283, 21)], 0), ("f", [(1000, 402, 46), (930, 408, 46), (870, 410, 42), (810, 412, 33), (765, 412, 26), (735, 412, 22)], 0), ("t", [(1180, 585, 46), (1155, 625, 32), (1140, 655, 26), (1118, 694, 19)], 0)])
HANDS["barn_owl"] = ([("f", [(270, 108, 27), (330, 100, 30), (400, 78, 28), (450, 69, 20), (482, 64, 13)], [(476, 65, 14), (515, 61, 13), (552, 58, 4)]), ("f", [(330, 184, 32), (380, 180, 28), (440, 176, 28), (500, 170, 29), (550, 166, 24), (578, 166, 15)], [(570, 167, 14), (620, 170, 13), (662, 169, 4)]),
      ("f", [(375, 275, 26), (420, 285, 27), (500, 294, 29), (570, 294, 30), (610, 296, 24), (630, 298, 15)], [(622, 298, 14), (670, 301, 13), (714, 304, 4)]), ("f", [(400, 385, 44), (450, 392, 36), (500, 400, 34), (560, 405, 40), (605, 408, 29), (634, 410, 15)], [(626, 410, 14), (672, 409, 13), (716, 408, 4)]),
      ("t", [(262, 525, 42), (300, 560, 42), (350, 592, 36), (385, 607, 24), (402, 616, 16)], [(396, 614, 15), (430, 643, 14), (459, 674, 4)])],
     [("f", [(1105, 105, 30), (1050, 98, 33), (1000, 86, 29), (960, 80, 19), (944, 77, 14)], [(952, 78, 14), (905, 61, 13), (862, 48, 4)]), ("f", [(1010, 192, 33), (950, 181, 32), (900, 180, 32), (860, 179, 30), (825, 178, 20), (810, 180, 13)], [(836, 200, 14), (785, 194, 13), (733, 180, 4)]),
      ("f", [(1020, 312, 32), (960, 304, 33), (900, 302, 33), (850, 308, 34), (800, 315, 26), (762, 318, 14)], [(772, 317, 14), (730, 316, 13), (690, 313, 4)]), ("f", [(1020, 402, 40), (960, 398, 36), (915, 400, 31), (860, 402, 33), (800, 402, 29), (762, 403, 16)], [(772, 401, 14), (730, 392, 13), (692, 386, 4)]),
      ("t", [(1115, 535, 42), (1070, 562, 45), (1015, 598, 38), (988, 613, 25), (976, 619, 16)], [(984, 616, 15), (945, 640, 14), (908, 662, 4)])])
HANDS["painted_dog"] = ([("f", [(300, 124, 25), (360, 118, 26), (410, 107, 27), (460, 102, 23), (495, 101, 17)], 0), ("f", [(455, 205, 38), (500, 222, 38), (545, 240, 44), (590, 260, 38), (630, 270, 26), (664, 274, 17)], 0), ("f", [(420, 300, 42), (460, 299, 44), (500, 299, 43), (530, 299, 32)], 0),
      ("f", [(400, 415, 47), (460, 414, 46), (520, 422, 42), (580, 430, 37), (635, 428, 30), (676, 427, 20)], 0), ("t", [(300, 552, 44), (350, 565, 36), (395, 580, 30), (432, 600, 21)], 0)],
     [("f", [(1105, 110, 34), (1050, 101, 33), (1000, 92, 30), (950, 85, 23), (902, 80, 17)], 0), ("f", [(960, 190, 36), (910, 204, 40), (860, 228, 44), (815, 246, 36), (780, 248, 22), (748, 247, 17)], 0), ("f", [(985, 300, 46), (940, 299, 48), (900, 297, 44), (875, 296, 32)], 0),
      ("f", [(1030, 416, 46), (960, 411, 43), (900, 407, 37), (850, 404, 38), (800, 407, 33), (755, 403, 23), (728, 398, 17)], 0), ("t", [(1110, 560, 43), (1060, 582, 36), (1020, 602, 29), (992, 616, 20)], 0)])
HANDS["lynx"] = ([("t", [(284, 587, 22), (308, 598, 23), (335, 609, 23), (364, 621, 19)], 0)], [("t", [(1122, 593, 22), (1099, 603, 23), (1072, 615, 22), (1043, 631, 18)], 0)])
HANDS["gila_monster"] = ([("f", [(255, 105, 31), (310, 92, 30), (360, 77, 29), (400, 60, 23), (425, 49, 17)], [(418, 52, 16), (448, 36, 13), (476, 20, 4)]), ("f", [(330, 200, 34), (385, 193, 33), (430, 198, 33), (480, 203, 34), (520, 202, 29), (548, 198, 20)], [(540, 198, 18), (580, 195, 14), (612, 192, 4)]),
      ("f", [(400, 305, 36), (450, 306, 32), (500, 313, 33), (540, 317, 28), (566, 320, 20)], [(558, 320, 18), (605, 322, 14), (647, 325, 4)]), ("f", [(330, 420, 34), (380, 420, 33), (430, 421, 34), (480, 428, 33), (530, 439, 31), (580, 453, 19)], [(572, 451, 18), (620, 468, 14), (655, 484, 4)]), ("t", [(228, 520, 35), (255, 555, 35), (285, 592, 32), (308, 620, 21)], [(303, 613, 19), (333, 657, 15), (356, 692, 4)])],
     [("f", [(1145, 95, 28), (1100, 84, 29), (1050, 65, 29), (1010, 48, 21), (985, 39, 16)], [(992, 42, 15), (950, 23, 12), (919, 11, 4)]), ("f", [(1070, 183, 35), (1010, 180, 33), (950, 185, 33), (900, 187, 29), (868, 189, 20)], [(876, 189, 18), (825, 187, 14), (785, 186, 4)]),
      ("f", [(1010, 300, 35), (950, 303, 36), (900, 310, 31), (855, 314, 25), (822, 318, 19)], [(830, 318, 17), (787, 320, 13), (750, 321, 4)]), ("f", [(1050, 412, 36), (1000, 413, 34), (950, 419, 35), (900, 427, 34), (860, 434, 28), (826, 443, 19)], [(834, 441, 18), (790, 458, 14), (751, 475, 4)]), ("t", [(1172, 527, 35), (1145, 562, 34), (1113, 598, 31), (1090, 623, 20)], [(1095, 617, 18), (1066, 660, 14), (1043, 694, 4)])])
HANDS["coyote"] = ([("f", [(360, 90, 34), (400, 89, 33), (435, 92, 25)], [(428, 90, 21), (490, 88, 19), (540, 89, 5)]), ("f", [(440, 168, 32), (490, 179, 35), (535, 190, 28), (562, 196, 18)], [(552, 193, 17), (600, 196, 15), (643, 199, 5)]), ("f", [(460, 283, 36), (510, 287, 37), (560, 288, 31), (594, 286, 19)], [(582, 284, 18), (635, 264, 16), (682, 243, 5)]),
      ("f", [(400, 379, 44), (450, 381, 42), (500, 389, 36), (542, 396, 24)], [(530, 393, 20), (610, 376, 18), (698, 359, 5)]), ("t", [(230, 555, 46), (270, 575, 34), (300, 592, 24)], [(292, 586, 22), (332, 612, 18), (372, 643, 5)])],
     [("f", [(1130, 70, 36), (1080, 72, 35), (1045, 75, 27), (1024, 76, 19)], [(1034, 76, 20), (950, 82, 18), (868, 98, 5)]), ("f", [(1030, 152, 42), (980, 147, 43), (930, 143, 36), (885, 144, 22)], [(898, 146, 19), (825, 172, 17), (757, 196, 5)]), ("f", [(1030, 264, 47), (970, 265, 50), (910, 265, 47), (860, 267, 34), (826, 270, 20)], [(840, 271, 19), (775, 298, 17), (712, 326, 5)]),
      ("f", [(1080, 384, 48), (1020, 377, 46), (960, 375, 41), (905, 374, 30), (880, 376, 21)], [(892, 376, 20), (815, 379, 18), (743, 379, 5)]), ("t", [(1172, 565, 46), (1140, 588, 34), (1116, 605, 24)], [(1124, 600, 22), (1085, 632, 18), (1049, 667, 5)])])
HANDS["wolverine"] = ([("c", 0, [(596, 270, 20), (630, 292, 17), (658, 308, 5)]), ("c", 0, [(596, 402, 20), (634, 412, 17), (663, 421, 5)]), ("c", 0, [(468, 506, 21), (525, 522, 18), (580, 550, 5)]), ("c", 0, [(160, 640, 22), (175, 676, 18), (190, 710, 5)])],
     [("c", 0, [(792, 276, 20), (765, 308, 17), (739, 340, 5)]), ("c", 0, [(804, 402, 20), (768, 424, 17), (737, 446, 5)]), ("c", 0, [(918, 520, 21), (870, 540, 18), (820, 573, 5)]), ("c", 0, [(1240, 636, 22), (1222, 675, 18), (1204, 712, 5)])])
HANDS["bengal_tiger"] = ([("f", [(450, 250, 50), (500, 272, 44), (550, 290, 36), (590, 303, 26), (612, 311, 19)], [(604, 308, 17), (638, 321, 14), (669, 334, 4)]), ("f", [(470, 385, 52), (520, 418, 56), (570, 455, 49), (605, 483, 34), (622, 497, 22)], [(614, 491, 19), (643, 516, 16), (669, 545, 4)]),
      ("f", [(360, 482, 54), (420, 530, 52), (480, 582, 47), (530, 625, 38), (562, 650, 24)], [(554, 644, 19), (578, 664, 16), (599, 684, 4)]), ("t", [(205, 545, 46), (228, 582, 42), (252, 612, 32), (268, 634, 22)], [(264, 626, 19), (283, 660, 16), (299, 695, 4)])],
     [("f", [(950, 268, 54), (900, 290, 47), (850, 305, 38), (805, 317, 27), (782, 323, 19)], [(790, 321, 17), (758, 331, 14), (727, 339, 4)]), ("f", [(930, 398, 56), (880, 442, 58), (835, 484, 48), (802, 510, 32), (786, 522, 21)], [(794, 517, 19), (762, 531, 16), (732, 545, 4)]),
      ("f", [(1050, 493, 57), (980, 548, 53), (920, 594, 46), (872, 628, 34), (848, 645, 22)], [(856, 640, 19), (830, 664, 16), (804, 690, 4)]), ("t", [(1200, 545, 47), (1178, 585, 42), (1155, 612, 31), (1138, 632, 21)], [(1142, 624, 19), (1126, 658, 16), (1111, 695, 4)])])
HANDS["mountain_ram"] = ([("f", [(395, 68, 30), (430, 62, 39), (470, 63, 38), (505, 67, 27)], 0), ("f", [(425, 178, 38), (470, 176, 48), (530, 176, 47), (575, 174, 34), (594, 173, 22)], 0), ("f", [(445, 297, 36), (500, 299, 50), (570, 304, 51), (630, 312, 36), (672, 319, 20)], 0), ("f", [(400, 436, 40), (450, 440, 48), (520, 448, 44), (575, 456, 33), (614, 462, 20)], 0), ("t", [(262, 588, 40), (290, 615, 41), (315, 645, 33), (330, 670, 21)], 0)],
     [("f", [(1005, 72, 32), (960, 64, 40), (915, 60, 37), (880, 60, 24)], 0), ("f", [(995, 172, 40), (940, 170, 49), (880, 166, 47), (825, 160, 34), (798, 157, 21)], 0), ("f", [(975, 297, 40), (910, 295, 53), (840, 294, 51), (770, 295, 35), (732, 296, 20)], 0), ("f", [(990, 422, 44), (930, 433, 49), (870, 444, 42), (820, 456, 30), (790, 463, 20)], 0), ("t", [(1135, 590, 44), (1105, 622, 40), (1083, 655, 32), (1070, 684, 20)], 0)])
HANDS["peregrine_falcon"] = ([("f", [(340, 82, 48), (400, 66, 44), (440, 51, 36), (480, 38, 26), (506, 32, 15)], [(497, 34, 13), (535, 30, 12), (566, 27, 4)]), ("f", [(345, 212, 54), (420, 209, 56), (500, 198, 50), (560, 196, 45), (600, 189, 28), (622, 185, 15)], [(612, 187, 14), (655, 183, 13), (694, 184, 4)]),
      ("f", [(330, 362, 56), (400, 374, 56), (470, 380, 49), (540, 382, 44), (590, 381, 30), (624, 380, 15)], [(614, 380, 14), (660, 372, 13), (708, 361, 4)]), ("t", [(135, 528, 48), (170, 568, 44), (200, 603, 33), (222, 627, 16)], [(215, 619, 14), (255, 660, 13), (290, 699, 4)])],
     [("f", [(1090, 97, 44), (1030, 98, 44), (960, 105, 43), (905, 103, 33), (870, 99, 17)], [(880, 100, 14), (830, 87, 13), (785, 83, 4)]), ("f", [(1030, 243, 54), (960, 246, 54), (880, 254, 50), (820, 253, 40), (780, 255, 23), (762, 257, 15)], [(772, 257, 14), (730, 260, 13), (686, 262, 4)]),
      ("f", [(1050, 390, 54), (980, 390, 54), (890, 389, 51), (830, 391, 45), (785, 389, 28), (764, 387, 15)], [(774, 388, 14), (730, 381, 13), (690, 376, 4)]), ("t", [(1200, 545, 47), (1140, 584, 42), (1095, 608, 30), (1070, 618, 16)], [(1078, 615, 14), (1035, 634, 13), (1002, 648, 4)])])
# The claws' colour, and how much of a claw's own light there is on its back.
CLAWS = dict(barn_owl=(.135, .125, .135), gila_monster=(.245, .215, .195), coyote=(.155, .115, .095), wolverine=(.47, .35, .29), bengal_tiger=(.47, .37, .31), peregrine_falcon=(.12, .11, .125))
TIPS = dict(bengal_tiger=(.20, .14, .12), wolverine=(.60, .47, .40), gila_monster=(.27, .24, .22))
ss = lambda a, b, x: (lambda t: t * t * (3 - 2 * t))(np.clip((np.asarray(x, float) - a) / (b - a), 0, 1))

def mend(id, g, pieces, say=print):
    """New fingers and claws go to `pieces`, discs that close the palm under them into the splats; also takes care of the toes and the owl's feathers."""
    P = g["pos"] * 1000; A = g["alpha"]; ok = A > .02; tmp = os.path.join(tempfile.gettempdir(), "fingers_%s_%d.npz" % (id, os.getpid())); np.savez(tmp, **{k: g[k].astype(np.float32) for k in ("pos", "rgb", "alpha", "cov")}); S = texel.Splats(tmp); os.remove(tmp)
    rng = np.random.default_rng(4); gone = np.zeros(len(P), bool); new = dict(pos=[], rgb=[], cov=[]); bare = []
    def put(p, n, c): new["pos"].append(p); new["rgb"].append(np.broadcast_to(np.asarray(c), p.shape).clip(0, 1)); new["cov"].append(discs(p, n))
    def shown(p, n, tone):
        """What the original shows there; `tone` where it shows nothing."""
        c, v, _ = S.look(p / 1000, n, .010, .008); c = np.where((v > .75)[:, None], c, tone); l = np.maximum(c @ [.3, .59, .11], .004); c = c * np.maximum(1, .62 * float(np.dot(tone, [.3, .59, .11])) / l)[:, None]; c = np.where((l < .2 * float(np.dot(tone, [.3, .59, .11])))[:, None], tone * .7, c);      # no black spots between the fingers
        c = tone + (c - tone) * ss(.05, .55, n[:, 1])[:, None]                                                                # what faces up goes on from the back of the hand, the rest lies in the shade
        d, j = cKDTree(p).query(p, k=min(14, len(p))); w = np.exp(-(d / 1.6) ** 2)[..., None]; return (c[j] * w).sum(1) / w.sum(1)
    for side, digits, frame in zip((1, -1), HANDS[id], FRAME[id]):
        cx, cz, k = frame; mm = lambda q: np.array([[(x - (350 if side > 0 else 1050)) / k + cx * 1000, (y - 350) / k + cz * 1000, w / k] for x, y, w in q]); area = (side * P[:, 0] > side * cx * 1000 - 95) & (P[:, 1] > 1200); at = np.nonzero(area)[0]; Q = P[at]; mid = np.median(Q[(A[at] > .3) & (side * Q[:, 0] > side * cx * 1000), 1])
        def height(q, w):
            """Top and bottom of the original at a place seen from above."""
            t = np.linspace(-.35, .35, 5); X = np.array([[q[0] + a * w, mid, q[1] + b * w] for a in t for b in t]) / 1000; o = []
            for up in (1., -1.): _, c, d = S.look(X, np.broadcast_to([0., up, 0], X.shape), .05, .05); good = c > .6; o.append(mid + up * 1000 * np.median(d[good]) if good.sum() > 4 else np.nan)
            return o
        knuckles, rules = [], []
        for kind, flesh, claw in digits:
            tubes = []; F = mm(flesh) if flesh else None; W = mm(claw) if claw else None
            if F is not None:
                h = np.array([height(q[:2], q[2]) for q in F]); hh = np.clip((h[:, 0] - h[:, 1]) / 2, .70 * F[:, 2], 1.02 * F[:, 2]); hh = np.where(np.isfinite(hh), hh, .85 * F[:, 2]); top = h[:, 0]; bad = ~np.isfinite(top)
                if bad.any(): top[bad] = np.interp(np.nonzero(bad)[0], np.nonzero(~bad)[0], top[~bad])
                yc = top - hh; s0 = np.r_[0, np.cumsum(np.linalg.norm(np.diff(F[:, :2], axis=0), axis=1))]; fit = np.polyfit(s0, yc, 2 if len(F) > 3 else 1, w=F[:, 2]); yc = .35 * yc + .65 * np.polyval(fit, s0); tubes.append(("flesh", np.c_[F[:, 0], yc, F[:, 1]], F[:, 2], hh))
            if W is not None:
                L = np.r_[0, np.cumsum(np.linalg.norm(np.diff(W[:, :2], axis=0), axis=1))]; h = np.array([height(q[:2], q[2] * .8) for q in W[:2]]); r0 = W[0, 2]
                if F is not None: d = (yc[-1] - yc[-2]) / max(s0[-1] - s0[-2], 1); y0 = yc[-1] - .15 * hh[-1] - d * np.linalg.norm(W[0, :2] - F[-1, :2]); slope = np.clip(d, -.35, .1)
                else: y0 = h[0, 0] - r0 - .5 if np.isfinite(h[0, 0]) else mid; slope = -.28
                y1 = h[1, 0] - W[1, 2]; y1 = y0 + slope * L[1] if not np.isfinite(y1) or abs(y1 - y0) > .45 * L[1] else .6 * y1 + .4 * (y0 + slope * L[1]); y2 = y1 + ((y1 - y0) / L[1] - .16) * (L[2] - L[1]); tubes.append(("claw", np.c_[W[:, 0], [y0, y1, y2], W[:, 1]], np.array([W[0, 2], W[1, 2], .5]), np.array([W[0, 2] * 1.12, W[1, 2] * 1.12, .5])))
            for name, c, w, hh in tubes:
                s = np.r_[0, np.cumsum(np.linalg.norm(np.diff(c, axis=0), axis=1))]; cap = w[-1] if name == "flesh" else 0; f = [Smooth(s, c[:, i]) for i in range(3)]; fw, fh = Smooth(s, w), Smooth(s, hh); u = np.arange(0, s[-1] + 1e-6, .5); path = np.stack([q(u) for q in f], 1)
                if name == "claw": rw = w[0] * (1 - (u / s[-1]) ** 1.9) ** .80 * np.interp(u / s[-1], [0, .5, 1], [1, 1.0, .9]) + .45; rh = rw * 1.12; path[:, 1] += .10 * w[0] * np.sin(np.pi * u / s[-1])     # a claw bows a little
                else: rw, rh = fw(u), fh(u)
                t = np.gradient(path, axis=0); t /= np.linalg.norm(t, axis=1, keepdims=True)
                if cap:                                                                            # the round end of a finger
                    v = np.arange(.5, cap * .98, .5); q = np.sqrt(1 - (v / cap) ** 2); path = np.r_[path, path[-1] + v[:, None] * t[-1]]; rw, rh = np.r_[rw, rw[-1] * q], np.r_[rh, rh[-1] * q]; t = np.r_[t, np.repeat(t[-1:], len(v), 0)]
                back = 11. if name == "flesh" else 5.; v = np.arange(back, .4, -.5); path = np.r_[path[0] - v[:, None] * t[0], path]; root_ = np.interp(v, [0, 6, back] if name == "flesh" else [0, back], [1, 1, .55] if name == "flesh" else [1, .80]); rw, rh = np.r_[rw[0] * root_, rw], np.r_[rh[0] * root_, rh]; t = np.r_[np.repeat(t[:1], len(v), 0), t]; start = len(v)      # hidden in the palm
                rules.append((name, kind, path[start:], rw[start:], rh[start:], t[start, [0, 2]] / np.linalg.norm(t[start, [0, 2]])))
                if name == "claw" and kind == "c": pp, nn = plug(path, rw, rh, t, start + 5, rng); bare.append((pp, nn)); pieces.roots.append((*path[start], rw[start]))
                if name == "claw": base = np.array(CLAWS[id]); end = np.array(TIPS.get(id, tuple(base * 1.15))); pieces.claw(path, rw, rh, t, start, lambda th, q: horn(base, end, th, q, rng), rng); continue
                pp, nn, th, uu = spots(path, rw, rh, t, rng, .95, 1.0); i = np.clip(uu.astype(int), 0, len(path) - 1)
                if name == "flesh":
                    # colours: looked up on the original from above; the underside takes those of the back, a little darker
                    e1 = np.cross(t[i], [0, 1, 0]); e1 /= np.linalg.norm(e1, axis=1, keepdims=True); e2 = np.cross(e1, t[i]); sg = np.sign(((pp - path[i]) * e1).sum(1)); f_ = np.minimum(th, np.where(th > np.pi / 2, np.pi - th, th)); f_ = np.minimum(f_, 1.1); X = path[i] + (np.sin(f_) * sg * rw[i])[:, None] * e1 * .92 + (np.cos(f_) * rh[i])[:, None] * e2; D = (np.sin(f_ * .55) * sg)[:, None] * e1 + np.cos(f_ * .55)[:, None] * e2
                    col, cov, _ = S.look(X / 1000, D, .010, .014); good = cov > .75; tr = cKDTree(pp[good]); dd, jj = tr.query(pp, k=60)
                    def soft(k, w): ww = np.exp(-(dd[:, :k] / w) ** 2) + 1e-9; return (col[good][jj[:, :k]] * ww[..., None]).sum(1) / ww.sum(1)[:, None]
                    fine, wide = soft(5, .8), soft(60, 5.0); m_ = ss(.75, 1.5, th)[:, None]; col = fine * (1 - m_) + wide * m_; low = ss(1.15, 2.5, th); warm = np.array([.79, .73, .70]); col = col * (1 - low[:, None] * (1 - warm))
                pieces.finger(path, rw, rh, t, start, start + len(u) - 1, pp, nn, col.clip(0, 1), 10 if rw.max() > 11 else 8); pieces.roots.append((*path[start], rw[start])); tone = col[np.abs(uu - start) < 8].mean(0) * .68; q_ = plug(path, rw, rh, t, start + 8, rng, .86, 1.2); put(*q_, shown(*q_, tone))
                if kind == "f": knuckles.append((path[start], t[start], rw[start], rh[start], tone))
        for K1, K2 in zip(knuckles[:-1], knuckles[1:]): q_ = web(K1[:4], K2[:4], rng); put(*q_, shown(*q_, (K1[4] + K2[4]) / 2))
        # What is left out of the original: everything beyond the roots around the fingers, but not the knuckle of the next one, which may lie further out.
        q2 = Q[:, [0, 2]]; keep_ = np.zeros(len(Q), bool); hit = np.zeros(len(Q), bool)
        for name, kind, c, rw, rh, a in rules:
            if name == "flesh":
                v = q2 - c[0, [0, 2]]; f = v @ a; keep_ |= (f > -25) & (f < 1.0) & (np.abs(v @ [a[1], -a[0]]) < rw[0] + 1)
        for name, kind, c, rw, rh, a in rules:
            d, j = cKDTree(c[:, [0, 2]]).query(q2); x_, y_ = dict(f=([0, 6, 14], [2.6, 5, 9]), t=([0, 6, 14], [3, 6, 10]), c=([0, 8, 16], [2, 3, 5]))[kind]; room = np.interp(j * .5, x_, y_)
            if kind == "f":                                                    # wider towards the next finger, where crumbs hang between them
                side_ = ((q2 - c[j][:, [0, 2]]) @ [a[1], -a[0]]) > 0; next_ = [(k_[0] - c[0])[[0, 2]] @ [a[1], -a[0]] for k_ in knuckles]
                for s_, there in ((True, max(next_) > 5), (False, min(next_) < -5)):
                    if there: m_ = side_ == s_; room[m_] = np.interp(j[m_] * .5, [0, 3, 8], [5, 10, 16])
            past = (q2 - c[0, [0, 2]]) @ a > (1.0 if name == "flesh" else 2.5)
            hit |= (d < rw[j] + room) & past & (np.abs(Q[:, 1] - c[j, 1]) < rh[j] + (14 if kind != "c" else 9)) & (~keep_ | (name == "claw"))
        gone[at] |= hit
    say("hands: %d old splats left out, %d put in" % (gone.sum(), sum(map(len, new["pos"])))); old = gone.copy(); g1, more = toe_claws(id, g, S, pieces, say); gone |= g1 | feathers(id, g, S, pieces, say); E = np.zeros((0, 3))
    if bare: lum = g["rgb"] @ np.array([.3, .59, .11]); near = np.nonzero(~old & (A > .4) & (lum > .10) & (P[:, 1] > 1200) & (np.abs(P[:, 0]) > 500))[0]; tree = cKDTree(P[near]); more += [(p, n, g["rgb"][near][tree.query(p, k=24)[1]].mean(1) * .8) for p, n in bare]
    for p, n, c in more: put(p, n, c)
    pos, rgb, cov = [np.concatenate(new[q] or [d]) for q, d in (("pos", E), ("rgb", E), ("cov", np.zeros((0, 3, 3))))]; keep = ~gone; add = dict(pos=pos / 1000, rgb=rgb, alpha=np.full(len(pos), .97), cov=cov / 1e6)
    return {q: np.concatenate([g[q][keep], add[q].astype(g[q].dtype)]) for q in ("pos", "rgb", "alpha", "cov")}
