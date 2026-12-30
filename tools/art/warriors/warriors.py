"""Settings of every warrior's face and its repairs. warriors.py <libs> shape|paint <folder> <id> ..."""
import os, sys, time; sys.path[:0] = [sys.argv[1], os.path.dirname(os.path.abspath(__file__))]
import numpy as np, cv2; from scipy import ndimage as nd; from PIL import Image
import texel; from face import *; from texpaint import Paint; from soles import paint_soles; from arms import lift_arms, join_fingers, paint_palms

W = {}
W["coyote"] = dict(X0=-2.5, eyes=dict(at=(47.5, 1657), n=(.55, .06, .83), inn=(-20, -5.5), out=(21, 6), up=(11.5, .45, .8), lo=(7.5, .52, .9), iris=(-4.0, 1.0, 11.5), cols=((.98, .74, .24), (.88, .54, .10), (.52, .25, .04), (.10, .05, .02)), pupil=("round", 4.4), R=24, bulge=1.5,
    rim=((.055, .032, .028), 2.5, 1.4), tails=(9, 7), tear=.55, wing=.35, shade=[((.16, .09, .055), .75, 3.2, "all")], rims=[((.93, .84, .70), .62, 6.0, 2.6, "low"), ((.90, .74, .54), .35, 7.5, 2.8, "up")], old=[(0, -2, 27, 15)]), heal=[((-1, 1681), 11, 21)])

W["raccoon"] = dict(X0=1.5, eyes=dict(at=(48.5, 1720.5), n=(.5, .05, .86), inn=(-17, -3), out=(17, 3.5), up=(9.5, .47, .78), lo=(7.2, .5, .88), iris=(-2.8, .4, 9.8), cols=((1.0, .74, .24), (.99, .50, .08), (.64, .22, .03), (.09, .035, .02)), pupil=("round", 3.7), R=20, bulge=1.5,
    rim=((.022, .017, .017), 2.2, 1.4), tails=(8, 7), shade=[], rims=[((.36, .30, .28), .50, 5.0, 1.8, "all")], old=[(0, 1, 19, 14)]))
W["barn_owl"] = dict(X0=-3, eyes=dict(at=(46.5, 1713.5), n=(.45, .05, .89), inn=(-18.5, -.5), out=(18.5, 2), up=(14.5, .5, .60), lo=(12, .5, .62), iris=(-2.2, .8, 15.5), cols=((.30, .165, .07), (.40, .225, .095), (.20, .10, .04), (.035, .022, .018)), pupil=("round", 8.2), ball=(.06, .04, .035), R=25, bulge=2.0,
    rim=((.10, .07, .065), 2.4, 1.9), tails=(4, 3), lidshade=.5, shade=[((.20, .145, .125), .55, 4.0, "all")], rims=[((.72, .60, .55), .35, 5.5, 1.6, "low")], old=[(0, -1, 25, 19)]))
W["painted_dog"] = dict(X0=-8, eyes=dict(at=(44.5, 1713), n=(.5, .08, .86), inn=(-20, -4.5), out=(20, 4.5), up=(10.5, .46, .8), lo=(7.6, .5, .9), iris=(-3.6, .8, 11.0), cols=((.92, .62, .26), (.74, .42, .13), (.40, .19, .05), (.07, .038, .025)), pupil=("round", 4.5), R=23, bulge=1.5,
    rim=((.030, .024, .026), 2.7, 1.6), tails=(9, 7), tear=.5, shade=[((.09, .07, .07), .75, 3.2, "all")], rims=[((.66, .53, .45), .42, 6.5, 2.2, "low"), ((.72, .52, .33), .35, 7.5, 2.4, "up")], old=[(0, 0, 28, 15)]))
W["bengal_tiger"] = dict(X0=-15.5, eyes=dict(at=(45, 1744), n=(.42, .05, .9), inn=(-19.5, -6.5), out=(20, 5.5), up=(11, .47, .8), lo=(7.8, .5, .9), iris=(-3.4, .5, 11.4), cols=((1.0, .90, .42), (.95, .74, .18), (.66, .42, .06), (.10, .055, .02)), pupil=("round", 4.1), R=23, bulge=2.0,
    rim=((.030, .020, .018), 3.2, 2.0), tails=(13, 10), tear=.75, wing=.25, shade=[((.22, .10, .05), .55, 3.0, "all")], rims=[], old=[(0, -3, 29, 21)]))
W["gila_monster"] = dict(X0=-13, eyes=dict(at=(56, 1784), n=(.62, .10, .78), inn=(-16.5, -3), out=(16.5, 3), up=(10, .48, .66), lo=(8.4, .5, .70), iris=(-1.6, .3, 11.4), cols=((1.0, .80, .20), (.98, .50, .06), (.60, .17, .02), (.07, .022, .012)), pupil=("slit", 2.7, 9.3), R=20, bulge=2.5,
    rim=((.022, .018, .016), 2.1, 1.7), tails=(4, 4), shade=[], rims=[((.40, .34, .30), .60, 4.4, 1.5, "all")], fibre=.4, old=[]))
W["peregrine_falcon"] = dict(X0=-15, eyes=dict(at=(55, 1790), n=(.70, .05, .71), inn=(-16, -4), out=(15.5, 3.5), up=(11.5, .52, .62), lo=(9.8, .5, .68), iris=(-1.8, .2, 12.4), cols=((1.0, .84, .32), (.99, .62, .10), (.70, .32, .03), (.075, .038, .02)), pupil=("round", 5.2), R=21, bulge=1.8,
    rim=((.018, .018, .024), 1.9, 1.2), tails=(5, 4), shade=[], rims=[((.98, .74, .18), .85, 2.7, .95, "all")], old=[(0, 1, 22, 16)]))
W["wolverine"] = dict(X0=4.5, eyes=dict(at=(45, 1764.5), n=(.45, .05, .89), inn=(-15, -4), out=(15, 3.5), up=(8.3, .47, .78), lo=(6.4, .5, .88), iris=(-2.4, .4, 8.9), cols=((.96, .62, .22), (.74, .38, .085), (.36, .15, .03), (.05, .026, .018)), pupil=("round", 3.5), R=18, bulge=1.5,
    rim=((.028, .020, .018), 2.4, 1.6), tails=(5, 7), tear=.5, shade=[((.07, .045, .035), .7, 3.0, "all")], rims=[((.52, .38, .28), .38, 6.0, 2.0, "low")], old=[(0, 1, 16, 12)]))
W["mountain_ram"] = dict(X0=6, eyes=dict(at=(53.5, 1707.5), n=(.70, .05, .71), inn=(-18.5, -4), out=(18, 2.5), up=(11, .5, .70), lo=(7.8, .5, .85), iris=(-1.8, -.3, 12.2), cols=((.99, .80, .36), (.90, .62, .18), (.56, .33, .08), (.12, .065, .03)), pupil=("bar", 7.6, 2.7), R=23, bulge=2.0,
    rim=((.085, .052, .036), 2.6, 1.5), tails=(7, 6), shade=[((.30, .18, .10), .60, 3.6, "all")], rims=[((.80, .68, .55), .40, 6.5, 2.4, "low"), ((.62, .42, .25), .4, 6.5, 2.2, "up")], old=[(0, 2, 25, 16)]))

def skin_depth(V, x, y, r=5):
    m = np.hypot(V[:, 0] - x, V[:, 1] - y) < r; return float(np.percentile(V[m, 2], 97)) if m.any() else 0.0
def canvases(V, w):
    out = []
    for side in (1, -1): E = dict(w["eyes"]); x, y = E["at"][:2]; E["at"] = (x, y, skin_depth(V, w["X0"] + side * x, y)); out.append((eye_canvas(None, w["X0"], E, side), E))
    return out

# ---- what only one warrior needs
def beak_path(s):
    """The owl's beak in side view (z, y) for s 0..1, which way its back looks, and its half height and half width there."""
    s = np.asarray(s, float); a, b, c = np.array([77., 1673.5]), np.array([106., 1675.]), np.array([103.5, 1638.]); q = (1 - s)[..., None] ** 2 * a + 2 * (s * (1 - s))[..., None] * b + s[..., None] ** 2 * c; t = 2 * (1 - s)[..., None] * (b - a) + 2 * s[..., None] * (c - b); t /= np.linalg.norm(t, axis=-1, keepdims=True)
    return q, np.stack([-t[..., 1], t[..., 0]], -1), np.interp(s, [0, .15, .35, .55, .75, .9, 1], [18, 16.5, 14, 10.8, 7.0, 3.6, .6]), np.interp(s, [0, .15, .35, .55, .75, .9, 1], [10, 9.6, 8.6, 7.0, 4.7, 2.5, .5])
def owl_shape(S):
    S.split((-1.5, 1668, 92), 34); V = S.V; m = np.nonzero((V[:, 2] > 72) & (np.abs(V[:, 0] + 1) < 19) & (V[:, 1] > 1640) & (V[:, 1] < 1706))[0]; x, y, z = V[m].T; zs = [77, 82, 87, 92, 97, 102, 107, 112, 117, 119.8]
    yc = np.interp(z, zs, [1674, 1673.5, 1672, 1669.5, 1668, 1667, 1666.3, 1666, 1665.2, 1664.5]); h = np.interp(z, zs, [19, 18.5, 18, 16, 14, 12.8, 11.1, 9.4, 5.5, 2.5]); wd = np.interp(z, zs, [10.5, 9, 8.6, 8.4, 7.9, 6.8, 5.2, 3.2, 1.8, 1.0]); s = np.clip((z - 77) / 42.8, 0, 1)
    q, n, hn, wn = beak_path(s); a, b = ((x + 1) / wd).clip(-1.25, 1.25), ((y - yc) / h).clip(-1.25, 1.25); new = np.stack([-1.5 + a * wn, q[:, 1] + n[:, 1] * b * hn, q[:, 0] + n[:, 0] * b * hn], 1); k = ss(74, 84, z) * np.maximum(ss(1.5, 1.2, np.abs((x + 1) / wd)) * ss(1.6, 1.25, np.abs((y - yc) / h)), ss(84, 90, z)); V[m] += (new - V[m]) * k[:, None]
    r = np.linalg.norm(V - [-1.5, 1665, 92], axis=1); S.relax(ss(36, 26, r) * .8, 6); S.zoom.append([-.0015, 1.663, .096, .026, 2.1])
def owl_paint(P, SP, V):
    x, y, z = P.p.T; ss_ = np.linspace(0, 1, 120); q, n, hh, ww = beak_path(ss_); d = np.hypot(z[:, None] - q[None, :, 0], y[:, None] - q[None, :, 1]) / np.maximum(hh, 1.5)[None]; i = d.argmin(1); s = ss_[i]; b = ((z - q[i, 0]) * n[i, 0] + (y - q[i, 1]) * n[i, 1]) / np.maximum(hh[i], 1); on = ss(1.45, 1.2, d.min(1)) * ss(78, 83, z + 2.5 - .055 * (x + 1.5) ** 2 - .10 * np.clip(y - 1678, 0, 99) * (1 + .02 * (x + 1.5) ** 2)) * (np.abs(x + 1.5) < 16)
    side = np.abs(x + 1.5) / np.maximum(ww[i], 1); c = np.array([.225, .235, .285])[None] * (1 + .55 * ss(.25, 1.0, b) * ss(1.0, .2, side) - .45 * ss(.45, 1, s) - .30 * ss(-.2, -1, b))[:, None]; rng = np.random.default_rng(3); grain = np.interp(s * 40 + b * 3, np.arange(60), rng.normal(0, 1, 60)); c = c * (1 + .045 * grain)[:, None]
    c = mix(c, (.52, .55, .62), .55 * G(b - .72 + .3 * s, .13) * G(side - .30, .16) * ss(.02, .15, s) * ss(.8, .5, s)); c = mix(c, (.035, .035, .045), .85 * G(b + .38 - .55 * s, .05) * ss(.72, .5, s) * ss(.45, .7, side)); c = mix(c, (.03, .03, .035), .9 * ss(1.2, .7, np.hypot((s - .13) / .045, (b - .32) / .13)) * ss(.5, .75, side)); base = P.col; P.col = base * (1 - on[:, None]) + c.clip(0, 1) * on[:, None]

def lynx_canvas(z0=50): return Canvas((47, 1683, z0), (0, 0, 1), (116, 95), 6)
def lynx_shape(S):
    """The face that was approved: its height map, laid over the new body."""
    q = np.load(os.path.join(HERE, "lynx/lynx_face_shape.npz")); t, u, zz = q["t"] * 1000, q["u"] * 1000, q["z"] * 1000; cv = Canvas((47, 1683, 50), (0, 0, 1), (116, 95), 4)
    for c, r in (((0, 1702, 78), 32), ((94, 1702, 78), 32), ((47, 1645, 100), 36)): S.split(c, r)
    for c, r in (((0, 1702, 78), 27), ((94, 1702, 78), 27), ((47, 1650, 105), 17)): S.split(c, r)
    f = nd.map_coordinates(t, [np.interp(cv.b + 1683, zz[::-1], np.arange(len(zz))[::-1]), np.interp(cv.a, u, np.arange(len(u)))], order=1, mode="nearest"); r = np.hypot(cv.a / 104, (cv.b + 1683 - 1684) / 84); k = ss(.97, .75, r) * ss(1626, 1637, cv.b + 1683); S.push(cv, f - 50, k, reach=95, behind=.01); q = S.V; m = ss(1.25, .8, np.hypot((q[:, 0] - 47) / 40, (q[:, 1] - 1626) / 16)) * (q[:, 2] > 20); S.relax(m * .7, 8)
    for x in (0, 94): S.zoom.append([x / 1000, 1.7025, .078, .026, 2.1])
    S.zoom.append([.047, 1.648, .104, .020, 1.8])
def lynx_paint(P, SP, V):
    img = np.asarray(Image.open(os.path.join(HERE, "lynx/lynx_canvas.png")).convert("RGB")).astype(float) / 255; cv = lynx_canvas(); r = np.hypot(cv.a / 104, (cv.b + 1683 - 1684) / 84); P.through(cv, img, ss(1.02, .84, r), facing=(.08, .30), deep=4.0)
def line(d, w, s=.35): return ss(w + s, w - s, np.abs(d))
def tiger_lines(A): return 1668.3 - 3.0 * G(A - 9, 6) + ss(14, 44, A) * 6.5                    # his mouth
def tiger_nose(A, y): top = 1710.3 + 1.4 * G(A - 11, 6) - 1.2 * G(A, 5); u = (y - 1693.2) / 17; return np.minimum(np.minimum(2.6 + 15.0 * np.clip(u, 0, 1) ** .68 - A, (top - y) * .95), (y - 1693.2) * .9)
def tiger_shape(S):
    cv = Canvas((-15.5, 1690, 130), (0, 0, 1), (56, 50), 4); S.split((-15.5, 1692, 154), 40); S.split((-15.5, 1697, 158), 26); h = cv2.resize(S.front(cv, 70), (cv.W, cv.H), interpolation=cv2.INTER_LINEAR); A, y = np.abs(cv.a), cv.b + 1690; m = (h + h[:, ::-1]) / 2; h = h + (nd.gaussian_filter(m, 6) - h) * ss(1.1, .7, np.hypot(A / 40, (y - 1688) / 26))
    d = nd.gaussian_filter(tiger_nose(A, y), 3); h += 2.2 * ss(-1, 2.2, d) - 2.4 * G(np.hypot(A - 11.4, (y - 1699.6) * 1.3), 2.4) + 2.2 * G(np.hypot((A - 17) / 1.5, y - 1681), 9) - 1.8 * G(cv.a, 1.7) * ss(1669, 1673, y) * ss(1696, 1692, y) - 2.0 * G(y - tiger_lines(A), 1.7) * ss(46, 30, A)
    S.push(cv, h, ss(1.0, .8, np.hypot(A / 50, (y - 1688) / 42)), reach=70); S.zoom.append([-.0155, 1.695, .156, .030, 1.8])
def tiger_paint(P, SP, V):
    cv = Canvas((-15.5, 1690, skin_depth(V, -15.5, 1690)), (0, 0, 1), (60, 56), 8); cv.take(SP, 90, 90); c = cv.img; a, A, y = cv.a, np.abs(cv.a), cv.b + 1690; rng = np.random.default_rng(21); lips = tiger_lines(A); d = nd.gaussian_filter(tiger_nose(A, y), 3)
    old = np.maximum(ss(1.05, .85, np.hypot(A / 45, (y - 1680) / 19)), ss(1.1, .85, np.hypot(A / 24, (y - 1704) / 13))); old = np.maximum(old, ss(1.1, .85, np.hypot(A / 31, (y - 1654) / 13))); c = clear(c, old, 5.0)
    c = mix(c, (.80, .355, .095), .75 * ss(1.15, .7, np.hypot(A / 21, (y - 1713) / 10)))                                                                  # the bridge runs cleanly into the nose
    pads = ss(1.14, .80, np.hypot((A - 17) / 25.5, (y - 1681.5) / 14.5)); c = mix(c, (.95, .905, .83), .96 * pads); tuft = strands(cv, a * .25, 0 * a - 12., 31, 15, .9); low = y + 2.6 * tuft; chin = ss(1.15, .55, np.hypot(A / 26, np.minimum(low - 1657, 0) / 17)) * ss(1.1, .8, A / 27); c = mix(c, np.array((.885, .83, .745)) * (.86 + .14 * ss(1646, 1662, y))[..., None], .92 * chin * ss(lips + 1, lips - 2, y))
    c = mix(c, (.60, .46, .36), .55 * pads * ss(8, 0, y - lips) * ss(-.5, .5, y - lips)); c = mix(c, (.70, .56, .44), .5 * pads * G(A, 5) * ss(1696, 1686, y)); c = mix(c, (.80, .50, .28), .55 * pads * ss(1688, 1697, y) * ss(9, 24, A))
    da, db = a * 1.0, np.where(y < 1672, -14., (y - 1698) * .55); hair = strands(cv, da, db, 9, 8, .5); c = c * (1 + .052 * hair * np.maximum(np.maximum(pads, chin), old))[..., None]
    c = mix(c, (.36, .24, .19), .55 * np.exp(-np.clip(lips - y, 0, 99) / 2.6) * (y < lips) * ss(46, 34, A)); w = 1.25 - .5 * ss(14, 44, A); c = mix(c, (.075, .042, .036), .95 * nd.gaussian_filter(line(y - lips, w, .5) * ss(49, 36, A), 1.2)); c = mix(c, (.085, .05, .042), .92 * line(a, .8) * ss(1665, 1668, y) * ss(1696, 1693, y))
    for yy, k0, cnt in ((1689.5, 17, 4), (1684, 14.5, 5), (1678.5, 16.5, 5)):
        for i in range(cnt):
            for sg in (1, -1): jx, jy = rng.uniform(-.7, .7, 2); c = mix(c, (.13, .075, .06), (.90 - .09 * i) * ss(1.2, .45, np.hypot((sg * a - (k0 + i * 5.1 + jx)) / 1.5, (y - (yy - .35 * i + jy)) / 1.15)))
    c = mix(c, (.10, .05, .04), .88 * ss(-2.6, -.3, d)); nose = ss(-.35, .45, d); pink = np.array((.80, .455, .385)) * (.70 + .42 * ss(1695, 1709, y))[..., None]; c = c * (1 - nose[..., None]) + pink * nose[..., None]; grain = nd.gaussian_filter(rng.standard_normal(A.shape), 2.2); c = c * (1 + .05 * nose * grain / grain.std())[..., None]
    c = mix(c, (1.0, .82, .75), .55 * nose * G(y - 1706.8, 1.7) * G(A - 4.5, 5)); nost = ss(1.12, .78, np.hypot((A - 11.2 + .45 * (y - 1700)) / 4.4, (y - 1699.8 - .22 * (A - 11)) / 2.6)); c = mix(c, (.055, .022, .022), .96 * nost * ss(-.6, .4, d + .8)); c = mix(c, (.34, .14, .12), .75 * nose * line(a, .55) * ss(1702.5, 1697, y))
    m = np.maximum(np.maximum(ss(.02, .5, nd.gaussian_filter(old, 6)), pads), ss(-3.4, -2.2, d)); m = np.maximum(m, line(y - lips, 2.2, .8) * ss(50, 40, A)) * ss(59, 53, A) * ss(55, 49, np.abs(cv.b)); Image.fromarray((c.clip(0, 1) * 255).astype(np.uint8)).save(P.out + "_front.png"); P.through(cv, c.clip(0, 1), m, deep=4.0)

def wolf_mouth(P, SP, V):
    """The wolverine's teeth: four fangs, small front teeth and side teeth in a dark mouth."""
    cv = Canvas((3, 1682, skin_depth(V, 3, 1682)), (0, 0, 1), (48, 26), 10); cv.take(SP, 60, 60); c = cv.img; a, A, b = cv.a, np.abs(cv.a), cv.b; rng = np.random.default_rng(4); s = np.clip(A / 33.5, 0, 1)
    up = 13.5 - 2.6 * G(A, 7) - 8.0 * s ** 3.2; lo = -14.5 + 17.5 * s ** 2.4; e = nd.gaussian_filter(np.minimum(np.minimum(up - b, b - lo), (33.5 - A) * .7), 3); c = clear(c, ss(-4.5, -2.5, e), 4.0); c = mix(c, (.115, .085, .075), .85 * ss(-4.5, -1.0, e)); c = mix(c, (.30, .235, .21), .5 * G(e + 1.9, .7) * ss(3, -6, b)); inside = ss(-.4, .4, e)
    m_ = np.ones(c.shape) * (.060, .018, .018); m_ = mix(m_, (.42, .17, .165), .8 * ss(1.1, .5, np.hypot(a / 15.5, (b + 6.0) / 6.0))); m_ = mix(m_, (.30, .13, .11), .5 * G(a, .8) * ss(1.0, .5, np.hypot(a / 15, (b + 6) / 6))); m_ = mix(m_, (.36, .13, .125), .9 * ss(4.4, 2.6, up - b)); m_ = mix(m_, (.36, .13, .125), .9 * ss(4.0, 2.2, b - lo)); c = c * (1 - inside[..., None]) + m_ * inside[..., None]
    def tooth(c, x, root, tip, half, lean=0.0, dim=1.0):
        q = (b - root) / (tip - root); mid = x + lean * q; w = half * np.clip(1 - np.clip(q, 0, 1) ** 1.7, 0, 1) ** .62; dd = np.minimum(w - np.abs(a - mid), (np.minimum(q, 1 - q) + .10) * abs(tip - root)); k = ss(-.28, .30, dd) * (q > -.08) * (q < 1); r = np.clip((a - mid) / np.maximum(w, .3), -1, 1)
        col = np.array([.95, .895, .765])[None, None] * (1 - .42 * np.abs(r - .18) ** 2.2 - .20 * ss(.45, 0, q))[..., None] * dim; col = mix(col, (.63, .47, .30), .55 * ss(.32, 0, q)); c = mix(c, (.035, .012, .012), .75 * ss(-1.4, -.1, dd) * (q > -.1) * (q < 1.12) * inside); return c * (1 - k[..., None]) + col * k[..., None]
    U = lambda x: float(np.interp(abs(x), A[0, cv.W // 2:], up[0, cv.W // 2:])); L = lambda x: float(np.interp(abs(x), A[0, cv.W // 2:], lo[0, cv.W // 2:]))
    for sg in (1, -1):
        for x, h, w in ((28.0, 4.2, 2.3), (23.8, 5.2, 2.4)): c = tooth(c, sg * x, U(x) - .6, U(x) - .6 - h, w, 0, .84)
        for x, h, w in ((25.6, 4.0, 2.2), (21.2, 5.0, 2.3)): c = tooth(c, sg * x, L(x) + .6, L(x) + .6 + h, w, 0, .80)
        for x in (1.9, 5.5, 9.0): c = tooth(c, sg * x, L(x) + 1.0, L(x) + 1.0 + 4.6 + .25 * x, 1.75, 0, .90); c = tooth(c, sg * x * 1.08, U(x) - 1.2, U(x) - 1.2 - 4.4 - .15 * x, 1.85, 0, .93)
        c = tooth(c, sg * 13.6, L(13.6) + .4, L(13.6) + 14.2, 3.1, sg * -.9, .95); c = tooth(c, sg * 17.8, U(17.8) - .2, U(17.8) - 17.0, 3.5, sg * -1.6, 1.0)
    m = ss(-5.0, -3.0, e); Image.fromarray((c.clip(0, 1) * 255).astype(np.uint8)).save(P.out + "_front.png"); P.through(cv, c.clip(0, 1), m, facing=(.02, .12), deep=9.0)
SHAPE = dict(barn_owl=owl_shape, lynx=lynx_shape, bengal_tiger=tiger_shape); PAINT = dict(barn_owl=owl_paint, lynx=lynx_paint, bengal_tiger=tiger_paint, wolverine=wolf_mouth); HERE = os.path.dirname(os.path.abspath(__file__))
W["lynx"] = dict(X0=47)

def do_shape(d, id):
    w = W[id]; S = Shape(f"{d}/{id}_body.npz")
    if id in SHAPE: SHAPE[id](S)
    for c, rx, ry in w.get("heal", ()):
        z = skin_depth(S.V, *c); p = np.array([c[0], c[1], z]); q = S.V - p; r = np.sqrt((q[:, 0] / rx) ** 2 + (q[:, 1] / ry) ** 2 + (q[:, 2] / 25) ** 2); S.relax(ss(1.5, .9, r), 60)
    cvs = canvases(S.V, w) if "eyes" in w else []
    for cv, E in cvs: S.split(cv.o, 34)
    for cv, E in cvs: cv.e = cv.e; lv = shape_eye(S, cv, E); S.zoom.append([*(cv.o / 1000), .026, 2.0]); print(id, "eye level %.1f mm at depth %.1f" % (lv, cv.o[2]))
    S.save(f"{d}/{id}_shape.npz"); print(id, "corners", len(S.V))

def paint_eyes(P, SP, V, w):
    for cv, E in canvases(V, w):
        cv.take(SP); c = cv.img.copy(); old = np.zeros((cv.H, cv.W))
        for a, b, ra, rb in E.get("old", ()): old = np.maximum(old, ss(1.12, .9, np.hypot((cv.a - a) / ra, (cv.b - b) / rb)))
        old = np.maximum(old, ss(-5.0, -3.0, cv.e)); c = clear(c, old, 3.5); da, db = cv.a + 40, (cv.b) * .9 + 4; c = c * (1 + .055 * strands(cv, da, db, 3 + cv.side) * nd.gaussian_filter(old, 6))[..., None]
        c = paint_eye(cv, c, E); m = np.maximum(ss(-13, -9, cv.e), ss(.05, .5, nd.gaussian_filter(old, 8))); m = m * ss(cv.half[0], cv.half[0] - 5, np.abs(cv.a)) * ss(cv.half[1], cv.half[1] - 5, np.abs(cv.b)); Image.fromarray((c * 255).astype(np.uint8)).save(f"{P.out}_eye{cv.side}.png"); P.through(cv, c, m)

def do_paint(d, id):
    t = time.time(); w = W[id]; out = f"{d}/{id}"; V = np.load(out + "_body.npz")["v"].astype(float) * 1000; P = Paint(out); SP = texel.Splats(out + "_splats.npz"); lift_arms(P); join_fingers(P); P.pick(lambda x, y, z: (y > 1500) & (np.abs(x) < 220))
    for c, rx, ry in w.get("heal", ()):
        cv = Canvas((c[0], c[1], skin_depth(V, *c)), (0, .25, 1), (rx * 3.2, ry * 3.2)); cv.take(SP); m = ss(1.35, .95, np.hypot(cv.a / rx, cv.b / ry)); c_ = clear(cv.img, m, 3.0); c_ *= (1 + .05 * strands(cv, 0 * cv.a, 1 + 0 * cv.a, 5) * m)[..., None]; P.through(cv, c_, ss(1.5, 1.2, np.hypot(cv.a / rx, cv.b / ry)))
    if "eyes" in w: paint_eyes(P, SP, V, w)
    if id in PAINT: PAINT[id](P, SP, V)
    paint_soles(P, id); paint_palms(P, id); P.save(); print(id, "painted %.0fs" % (time.time() - t))

if __name__ == "__main__":
    for id in sys.argv[4:]: (do_shape if sys.argv[2] == "shape" else do_paint)(sys.argv[3], id)
