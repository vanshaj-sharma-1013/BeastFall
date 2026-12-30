"""The soles: paw pads, bird toes, scales and hooves, painted from below. Places are (x, z) of the left foot in mm;
the right foot is its mirror image, moved to where that foot really stands."""
import os, tempfile, numpy as np, cv2, texel; from scipy import ndimage as nd; from scipy.spatial import cKDTree
from face import *

# toes and pads: (x, z, half width, half length, lean outwards in degrees); claws: (tip x, tip z, length)
FEET = {}
FEET["raccoon"] = dict(kind="paw", at=(268, 118), fur=(.33, .245, .195), skin=(.125, .10, .10), toes=[(223, 233, 10, 14, 8), (260, 240, 11, 15, 9), (295, 229, 10, 14, 8), (328, 203, 9, 13, 13)], main=[(226, 181, 17, 19, 0), (258, 191, 20, 20, 0), (292, 183, 18, 19, 5), (314, 161, 13, 17, 10), (266, 166, 40, 17, 0)], more=[(242, 8, 15, 25, 10), (283, 108, 11, 26, 18)], claws=[(228, 268, 17), (267, 274, 18), (299, 262, 16), (337, 238, 16)], horn=(.10, .085, .085))
FEET["painted_dog"] = dict(kind="paw", at=(307, 65), fur=(.36, .26, .195), skin=(.090, .078, .082), toes=[(243, 133, 11, 15, 3), (288, 163, 12, 18, 13), (341, 162, 12, 18, 14), (373, 114, 10, 14, 14)], main=[(273, 85, 21, 20, 0), (308, 98, 24, 22, 0), (342, 83, 20, 20, 8), (307, 68, 40, 18, 0)], more=[(285, -40, 20, 22, 0)], claws=[(245, 167, 20), (300, 208, 26), (355, 202, 24), (388, 145, 18)], horn=(.085, .075, .08))
FEET["coyote"] = dict(kind="paw", at=(272, 100), fur=(.60, .475, .355), skin=(.175, .130, .120), toes=[(224, 159, 11, 14, 2), (259, 171, 12, 16, 2), (296, 167, 11, 15, 8), (329, 137, 9, 13, 12)], main=[(243, 112, 19, 19, 0), (272, 124, 21, 20, 0), (302, 111, 18, 19, 6), (271, 97, 35, 17, 0)], more=[(247, 24, 13, 20, 18)], claws=[(220, 190, 13), (260, 207, 17), (308, 201, 15), (343, 160, 11)], horn=(.12, .095, .09))
FEET["wolverine"] = dict(kind="paw", at=(290, 145), fur=(.30, .212, .160), skin=(.112, .088, .084), toes=[(244, 243, 14, 20, 15), (298, 252, 14, 20, 13), (346, 232, 13, 18, 16), (378, 189, 10, 14, 18)], main=[(242, 179, 25, 24, 0), (285, 192, 26, 24, 0), (327, 179, 24, 23, 10), (285, 156, 50, 20, 0)], more=[(243, 46, 29, 31, 0), (324, 113, 14, 25, 18)], claws=[(258, 297, 27), (311, 303, 27), (360, 273, 24), (395, 226, 19)], horn=(.30, .215, .165))
FEET["bengal_tiger"] = dict(kind="paw", at=(310, 130), fur=(.79, .675, .55), skin=(.44, .275, .255), toes=[(245, 214, 15, 20, 4), (307, 230, 17, 22, 9), (361, 212, 14, 20, 10), (391, 166, 11, 17, 12)], main=[(263, 148, 27, 25, 0), (305, 163, 29, 27, 0), (346, 148, 24, 24, 8), (303, 126, 50, 21, 0)], more=[(262, 30, 27, 30, 0)], claws=[(248, 260, 15), (320, 284, 17), (375, 255, 15), (410, 204, 11)], horn=(.13, .10, .095))
FEET["barn_owl"] = dict(kind="bird", at=(265, 72), skin=(.70, .565, .455), toes=[[(228, 5), (200, 45), (184, 95), (180, 150)], [(238, 12), (249, 65), (260, 115), (269, 160)], [(256, 8), (290, 40), (314, 80), (336, 113)], [(236, 0), (236, -52)]], wide=[16, 17, 16, 24], claws=[(175, 197, 42), (285, 216, 52), (357, 152, 42)], palm=(236, 8, 34), horn=(.085, .078, .085))
FEET["peregrine_falcon"] = dict(kind="bird", at=(308, 100), skin=(.74, .485, .150), toes=[[(238, 30), (212, 60), (192, 100)], [(278, 40), (292, 95), (304, 150), (313, 210)], [(300, 35), (345, 62), (390, 98), (425, 130)]], wide=[24, 24, 26], claws=[(168, 128, 19), (321, 250, 33), (450, 152, 23)], palm=(256, 2, 44), horn=(.075, .075, .09))
FEET["gila_monster"] = dict(kind="scales", at=(278, 140), skin=(.33, .205, .140), toes=[(228, 220, 11, 15, 0), (258, 232, 10, 22, 6), (318, 228, 11, 22, 18), (351, 196, 10, 16, 28)], main=[(250, 160, 26, 24, 0), (292, 158, 28, 26, 0), (318, 150, 16, 22, 10)], more=[(228, 42, 32, 34, 0)], claws=[(225, 246, 13), (266, 298, 34), (336, 273, 26), (374, 220, 22)], horn=(.19, .155, .14))
FEET["mountain_ram"] = dict(kind="hoof", at=(237, 22), skin=(.27, .225, .195), wall=(.205, .19, .185))

def oval(a, z, p):
    """How deep inside an oval, in mm (negative outside)."""
    x, y, ra, rb, deg = p; t = np.radians(deg); u = (a - x) * np.cos(t) - (z - y) * np.sin(t); v = (a - x) * np.sin(t) + (z - y) * np.cos(t); return (1 - np.hypot(u / ra, v / rb)) * min(ra, rb)
def cells(cv, size, seed, stretch=1.0):
    """The pattern below, kept on disk so that it is worked out only once."""
    path = os.path.join(tempfile.gettempdir(), "cells_%g_%d_%g_%g_%g_%g.npz" % (size, seed, stretch, *cv.half, cv.K))
    if not os.path.exists(path): g, n = _cells(cv, size, seed, stretch); own = path[:-4] + "_%d.npz" % os.getpid(); np.savez(own, g=g.astype(np.float32), n=n.astype(np.float32)); os.replace(own, path)
    d = np.load(path); return d["g"], d["n"]
def _cells(cv, size, seed, stretch=1.0):
    """A pattern of rounded cells: 0 in the grooves, 1 in the middle; and a number for each cell."""
    rng = np.random.default_rng(seed); n = int(4 * cv.half[0] * cv.half[1] * stretch / size ** 2 * 1.35); p = rng.uniform(-1, 1, (n, 2)) * [cv.half[0] + 5, (cv.half[1] + 5) * stretch]
    for _ in range(5):                                             # evens the cells out
        q = rng.uniform(-1, 1, (n * 24, 2)) * [cv.half[0] + 5, (cv.half[1] + 5) * stretch]; i = cKDTree(p).query(q)[1]; k = np.maximum(np.bincount(i, minlength=n), 1); p = np.stack([np.bincount(i, q[:, 0], n), np.bincount(i, q[:, 1], n)], 1) / k[:, None]
    d, i = cKDTree(p).query(np.stack([cv.a, cv.b * stretch], -1).reshape(-1, 2), k=2); g = (d[:, 1] - d[:, 0]).reshape(cv.a.shape); return np.clip(g / (size * .55), 0, 1), rng.uniform(0, 1, n)[i[:, 0]].reshape(cv.a.shape)
def lit(h, K, amount=.5):
    """Light and shade of a relief h (mm), the light coming from the toes and the inner side."""
    gy, gx = np.gradient(h * K / K); return 1 + amount * np.clip((gx * .45 + gy * .9) * K * .55, -.75, .75)
def segment(a, z, line):
    """Way along a bent line, distance from it, and its length."""
    best = None; run = 0.0
    for (x0, y0), (x1, y1) in zip(line[:-1], line[1:]):
        dx, dy = x1 - x0, y1 - y0; L = np.hypot(dx, dy); t = np.clip(((a - x0) * dx + (z - y0) * dy) / L ** 2, 0, 1); d = np.hypot(a - x0 - t * dx, z - y0 - t * dy); s = run + t * L; run += L
        if best is None: best = [d, s]
        else: m = d < best[0]; best = [np.where(m, d, best[0]), np.where(m, s, best[1])]
    return best[1], best[0], run
def claws(c, a, z, D, toward=None):
    if D.get("own"): return c                                       # the claws are pieces of their own
    for i, (x, y, L) in enumerate(D["claws"]):
        base = D["toes"][i]; bx, by = (base[0], base[1]) if len(base) == 5 else base[-1]; ux, uy = np.array([x - bx, y - by]) / np.hypot(x - bx, y - by); s = (a - x) * ux + (z - y) * uy; u = (a - x) * -uy + (z - y) * ux; m = ss(-L - 1.2, -L + .8, s) * ss(L * .40 + 7, L * .40 + 5, np.abs(u))
        col = np.array(D["horn"])[None, None] * (.80 + .75 * np.exp(-((u + .8) / 1.7) ** 2) + .25 * ss(-L, 0, s))[..., None]; c = mix(c, np.array(D["horn"]) * .30, .6 * m * ss(-L + 5, -L, s)) if False else c; c = c * (1 - m[..., None]) + col * m[..., None]; c = mix(c, (.03, .025, .025), .55 * G(s + L, 1.1) * ss(L * .40 + 6, L * .40 + 3, np.abs(u)))
    return c

def paw(cv, a, z, D, edge):
    rng = np.random.default_rng(5); fur = np.array(D["fur"]); mx, mz = D["main"][-1][:2]; hair = strands(cv, (a - mx) * .5, np.abs(z - mz) * .35 + 26, 11, 10, .5); hair2 = strands(cv, (a - mx) * .5, np.abs(z - mz) * .35 + 26, 12, 16, 1.3)
    c = fur[None, None] * (1 + .10 * hair + .10 * hair2)[..., None]; c = c * (.84 + .16 * ss(14, 2, edge))[..., None]; T = [oval(a, z, p) for p in D["toes"]]; M = np.max([oval(a, z, p) for p in D["main"]], 0); M = nd.gaussian_filter(M, 1.6 * cv.K); M = M + .45; R = [oval(a, z, p) for p in D["more"]]
    for p, q in zip(D["toes"][:-1], D["toes"][1:]):               # the folds between the toes
        x0, y0, x1, y1 = (p[0] + q[0]) / 2, max(p[1], q[1]) + 2, (p[0] + q[0]) / 2 * .8 + mx * .2, (p[1] + q[1]) / 2 - 24; s, d, L = segment(a, z, [(x0, y0 + 14), (x0, y0 - 8), (x1, y1)]); c = mix(c, fur * .28, .75 * ss(4.2, .6, d) * ss(L, L * .55, s))
    skin = np.array(D["skin"]); grain, _ = cells(cv, 3.4, 6)
    for d in [M] + R + T:
        c = mix(c, fur * .26, .85 * np.exp(-np.clip(-d - .2, 0, 99) / 2.6)); h = 5.5 * (1 - np.exp(-np.clip(d, 0, 99) / 4.5)); m = ss(-.45, .45, d + .35 * hair * ss(1.5, -1, np.abs(d)))
        col = skin[None, None] * ((.80 + .06 * h) * lit(nd.gaussian_filter(h, 2), cv.K, .75) * (.86 + .16 * grain))[..., None]; col = col + .085 * (ss(1.5, 4.5, h) * ss(5.5, 4.0, h) * (1 - grain * .2))[..., None] * lit(nd.gaussian_filter(h, 3), cv.K, 1.0)[..., None] ** 3; c = c * (1 - m[..., None]) + col * m[..., None]
    return claws(c, a, z, D)

def bird(cv, a, z, D, edge):
    skin = np.array(D["skin"]); g, num = cells(cv, 5.2, 8); g2, num2 = cells(cv, 3.0, 9); base = skin[None, None] * ((.62 + .44 * g) * (.92 + .16 * num))[..., None]; c = base.copy(); px, pz, pr = D["palm"]; best = np.full(a.shape, 1e9)
    for line, wide in zip(D["toes"], D["wide"]):
        s, d, L = segment(a, z, line); w = np.clip(d / wide, 0, 1.4); k = 9.0; f = ((s + 1.6 * w * wide * .35) % k) / k; bump = np.sin(np.pi * f) ** .5; joint = .5 + .5 * np.cos((s / L * 2.4 + .15) * 2 * np.pi); m = (d < best) * ss(1.35, 1.05, w) * ss(6, 20, s); best = np.minimum(best, d)
        col = skin[None, None] * ((.56 + .50 * bump) * (1 - .34 * w ** 2.2) * (.93 + .15 * joint * (1 - w ** 2)))[..., None]; pad = ss(.62, .42, w); col = col * (1 - pad[..., None] * .8) + skin[None, None] * ((.70 + .42 * g2) * (.95 + .16 * joint))[..., None] * pad[..., None] * .8; c = c * (1 - m[..., None]) + col * m[..., None]
    r = np.hypot(a - px, z - pz); c = c * (1 + .10 * ss(pr, pr * .3, r) - .22 * G(r - pr * .92, 3.5))[..., None]; c = c * (.72 + .28 * ss(0, 6, edge))[..., None]; return claws(c, a, z, D)

def scales(cv, a, z, D, edge):
    skin = np.array(D["skin"]); g, num = cells(cv, 7.2, 14, .85); big, nb = cells(cv, 10.5, 15); pad = np.max([oval(a, z, p) for p in D["toes"] + D["main"] + D["more"]], 0); m = ss(-1.5, 1.5, pad); g = g * (1 - m) + big * m; num = num * (1 - m) + nb * m
    tone = np.where(num[..., None] < .42, np.array((.56, .50, .47))[None, None], np.where(num[..., None] > .86, np.array((1.75, 1.45, .75))[None, None], 1.0)); h = np.clip(g * 1.5, 0, 1) ** .6; c = skin[None, None] * tone * ((.34 + .78 * h) * lit(nd.gaussian_filter(h * 1.6, 2), cv.K, .55))[..., None]; c = c * (1 + .10 * m - .28 * G(pad, 2.5))[..., None]; c = c * (.75 + .25 * ss(0, 7, edge))[..., None]; return claws(c, a, z, D)

def hoof(cv, a, z, D, edge):
    rng = np.random.default_rng(3); skin, wall = np.array(D["skin"]), np.array(D["wall"]); front = ss(-24, -16, z); mid = 243 - .05 * (z - 20); cleft = np.abs(a - mid) - (1.6 + 3.0 * ss(30, 135, z) + 2.0 * ss(20, -10, z)); e = np.minimum(edge, np.maximum(cleft, -3) + 1.0 * 0); n1 = nd.gaussian_filter(rng.standard_normal(a.shape), 9); n2 = nd.gaussian_filter(rng.standard_normal(a.shape), 2.5); grain = 1 + .07 * n1 / n1.std() + .05 * n2 / n2.std()
    c = skin[None, None] * (grain * (.78 + .34 * ss(40, 8, e)))[..., None]; bulb = ss(1.25, .75, np.hypot((np.abs(a - mid) - 27) / 24, (z - 4) / 24)); c = mix(c, skin * (.86, .80, .80), .8 * bulb); c = c * (1 - .30 * G(np.hypot((np.abs(a - mid) - 27) / 24, (z - 4) / 24) - 1.1, .12) * ss(-12, 10, z))[..., None]
    ring = ss(8.6, 7.2, e) * ss(-14, 14, z); c = c * (1 - ring[..., None]) + wall[None, None] * (grain * (.80 + .35 * ss(0, 5, e)))[..., None] * ring[..., None]; c = mix(c, (.42, .36, .31), .55 * G(e - 8.4, .75) * ss(-6, 16, z)); gap = ss(.7, -.7, cleft) * ss(-22, -8, z); c = mix(c, (.035, .028, .026), .95 * gap); c = mix(c, (.035, .028, .026), .45 * np.exp(-np.clip(cleft, 0, 99) / 2.2) * ss(-22, -8, z))
    heel = wall[None, None] * (grain * (.86 + .30 * ss(1, 9, edge)))[..., None]; heel = mix(heel, (.05, .04, .038), .8 * ss(3.0, .8, np.abs(a - 227 + .10 * (z + 88)))); fur = np.array((.24, .19, .155))[None, None] * (1 + .10 * strands(cv, 0 * a, 1 + 0 * a, 4))[..., None]; k = ss(-52, -58, z)[..., None]; back = heel * k + fur * (1 - k); return c * front[..., None] + back * (1 - front[..., None])

def paint_soles(P, id):
    if id not in FEET: return
    import toes; D = dict(FEET[id], own=id in toes.TOES); P.pick(lambda x, y, z: (y < 62)); V, F = P.L["v"].astype(float) * 1000, P.L["f"].astype(np.int64); y0 = V[:, 1].min(); half = (112, 182); prints = []; cx, cz = D["at"]
    def look(cv):
        A, B, C = cv.local(V); near = (V[:, 1] < 62)[F].all(1) & (P.L["piece"] == 0); return texel.seen_depth(A, B, C, F[near], float(half[0]), float(half[1]), .5)
    for side in (1, -1): cv = Canvas((side * cx, y0, cz), (0, -1, 0), half, 5, side, (0, 0, 1)); prints.append(look(cv) > -16)
    A, B = [np.pad(q.astype(float), 60) for q in prints]; r = np.fft.irfft2(np.fft.rfft2(B) * np.conj(np.fft.rfft2(A)), A.shape); j, i = np.unravel_index(r.argmax(), r.shape); j, i = [(k + n // 2) % n - n // 2 for k, n in zip((j, i), r.shape)]; move = (i * .5, j * .5)   # right foot against the mirrored left one
    for side, (mx, mz) in ((1, (0, 0)), (-1, move)):
        cv = Canvas((side * (cx + mx), y0, cz + mz), (0, -1, 0), half, 5, side, (0, 0, 1)); foot = look(cv) > -60; a, z = cv.a + cx, cv.b + cz; e = nd.distance_transform_edt(foot) * .5; edge = np.clip(nd.map_coordinates(e, [(cv.b + half[1]) / .5 - .5, (cv.a + half[0]) / .5 - .5], order=1, mode="nearest"), 0, 60)
        c = dict(paw=paw, bird=bird, scales=scales, hoof=hoof)[D["kind"]](cv, a, z, D, edge); m = np.ones_like(a)
        if id == "peregrine_falcon": m = np.maximum(ss(1.02, .94, np.hypot(a - 256, z - 2) / 43), np.max([ss(1.55, 1.35, segment(a, z, l)[1] / w) for l, w in zip(D["toes"], D["wide"])] + [ss(L + 12, L + 8, np.hypot(a - x, z - y)) for x, y, L in D["claws"]], 0))
        P.through(cv, c.clip(0, 1), m * ss(half[0], half[0] - 2, np.abs(cv.a)) * ss(half[1], half[1] - 2, np.abs(cv.b)), facing=(.25, .60) if D["kind"] in ("paw", "bird") else (.02, .38), deep=8.0)
        if side == 1: cv2.imwrite(P.out + "_sole.png", (c.clip(0, 1) * 255).astype(np.uint8)[..., ::-1])
    if D["kind"] != "hoof": f, h = -P.n[:, 1], P.p[:, 1] - y0; P.col *= (1 - .45 * ss(.05, .35, f) * ss(.98, .72, f) * ss(36, 22, h))[:, None]      # shade where the sole turns up into the foot, so that no light rim shows from the front
    print(id, "right foot stands %.1f %.1f mm off the mirrored left one" % move)
