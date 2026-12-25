# Paints ground colour (with soft shading and mountain shadows), detail weights and plant density from height.npz.
import sys, time; sys.path.insert(0, sys.argv[1])
import numpy as np
from PIL import Image
from scipy import ndimage as nd
here, out = sys.argv[2], sys.argv[3]; Z = np.load(here + "/height.npz"); L = np.load(here + "/layers.npz"); T0 = time.time(); h = Z["h"]; land = Z["land"]; reg = Z["reg"]; vd, lk, ld, pdm, dl, ds, clear, r1, r2 = [Z[k] for k in ("vd", "lk", "ld", "pdm", "dl", "ds", "clear", "r1", "r2")]; N = h.shape[0]; PX = 6000 / N
g = lambda a, s: nd.gaussian_filter(a.astype(np.float32), s, mode="nearest"); up = lambda a: nd.zoom(a.astype(np.float32), 2, order=1, mode="nearest", grid_mode=True)
def ss(a, b, x): t = np.clip((x - a) / (b - a), 0, 1); return t * t * (3 - 2 * t)
src = open(__file__.replace("5_paint_ground.py", "4_build_heights.py")).read(); s0 = src.index("def basis("); ns = dict(np=np, N=N, PX=PX, nd=nd); exec(src[s0:src.index("W1 = (noise(")], ns); noise = ns["noise"]
def mix(a, b, t): return np.asarray(a, np.float32) + (np.asarray(b, np.float32) - np.asarray(a, np.float32)) * (t[..., None] if np.ndim(t) else t)
J, M, Sn, Lv, D = [g(reg == k, 4) for k in range(5)]; gy, gx = np.gradient(h, PX); slope = np.degrees(np.arctan(np.hypot(gx, gy))); steep = ss(33, 43, slope + noise(30, 2, seed=201) * 6)
n1, n2, n3 = noise(230, 3, seed=202) * .5 + .5, noise(62, 3, seed=203) * .5 + .5, noise(17, 2, seed=204) * .5 + .5; tree = up(L["tree"]); wood = ss(0.12, 0.6, g(tree, 3)); meadow = 1 - ss(60, 120, vd)
# regions
gr = mix((.34, .56, .12), (.46, .69, .17), n1); gr = mix(gr, (.58, .69, .22), ss(.64, .9, n2) * .55); gr = mix(gr, (.50, .74, .19), meadow * .75); gr = mix(gr, (.22, .41, .11), wood * .62 * (1 - meadow)); gr = gr * (0.90 + 0.2 * n3)[..., None]; cj = mix(gr, mix((.50, .45, .37), (.66, .59, .47), n2), steep)
mr = mix((.40, .39, .39), (.55, .53, .50), n2 * .6 + n1 * .4); alp = (1 - ss(17, 27, slope)) * (1 - ss(95, 150, h)); cm = mix(mr, mix((.37, .45, .19), (.47, .52, .25), n1), alp * ss(.25, .55, n2 + n1 * .3)); cap = ss(168, 205, h + noise(70, 3, seed=205) * 22) * (1 - ss(40, 54, slope)); cm = mix(cm, (.93, .95, .99), cap)
cs = mix((.80, .87, .96), (.95, .97, 1.0), n1 * .5 + n2 * .5); cs = mix(cs, mix((.42, .46, .53), (.58, .62, .68), n2), ss(37, 47, slope + noise(25, 2, seed=206) * 6) * .9)
ice = 1 - ss(-2, 5, lk); r = np.random.default_rng(4); pts = r.uniform(0, N, (5200, 2)); from scipy.spatial import cKDTree; yy, xx = np.where(lk < 9); q = np.stack([yy, xx], 1) + np.stack([noise(28, 2, seed=207)[yy, xx], noise(28, 2, seed=208)[yy, xx]], 1) * 5; dd = cKDTree(pts).query(q, k=2, workers=4)[0]; crack = np.zeros((N, N), np.float32); crack[yy, xx] = 1 - ss(0.2, 1.7, dd[:, 1] - dd[:, 0]); ci = mix((.47, .74, .87), (.66, .87, .94), n2); ci = mix(ci, (.90, .96, .99), crack * .75); ci = mix(ci, (.93, .97, 1), ss(-6, 1, lk - 3) * .8 * (lk < 6)); cs = mix(cs, ci, ice)
cl = mix((.15, .135, .14), (.29, .27, .27), n2); cl = mix(cl, (.31, .19, .16), ss(.55, .9, n1) * .6); cl = mix(cl, (.36, .33, .32), ss(.6, .95, n3 * .5 + n1 * .5) * .5); cl = mix(cl, (.09, .07, .07), 1 - ss(4, 26, ld)); cl = mix(cl, (.22, .20, .21), steep * .6)
band = (np.sin(h * 1.15 + noise(90, 2, seed=209) * 2.2) * .5 + .5) * .6 + (np.sin(h * .43 + 1) * .5 + .5) * .4; cd = mix((.80, .61, .34), (.93, .78, .50), np.clip(ss(-1.6, 1.8, h - g(h, 9)) * .7 + n1 * .3, 0, 1)); mes = np.clip(Z["mesa"] * 1.2, 0, 1); cd = mix(cd, mix((.68, .37, .21), (.87, .60, .36), band), np.maximum(ss(24, 36, slope) * .85, mes * ss(14, 30, slope))); cd = mix(cd, (.84, .60, .37), mes * .45 * (1 - ss(14, 30, slope)))
W_ = np.stack([J, M, Sn, Lv, D]); W_ /= W_.sum(0); C = sum(W_[k][..., None] * c for k, c in enumerate((cj, cm, cs, cl, cd)))
# beach, river banks, trails, camps
bw = 1 - ss(44, 78, dl + noise(60, 2, seed=210) * 14); bc = mix(mix((.87, .78, .57), (.94, .87, .68), n2), (.40, .36, .34), ss(.3, .8, g(reg == 3, 10))); C = mix(C, bc, bw * (1 - steep * .6)); C = mix(C, bc * .80, (1 - ss(1, 9, dl)) * .75)
bank = 1 - ss(12, 19, vd + noise(26, 2, seed=211) * 5); C = mix(C, mix((.52, .47, .36), (.68, .62, .48), n3), bank)
import json as _j; _hubs = _j.load(open(here + "/hubs.json"))["hubs"]; _yy, _xx = np.mgrid[0:N, 0:N]; hubd = np.min([np.hypot(_xx - u * N, _yy - v * N) * PX for u, v in _hubs.values()], 0)
tr = (1 - ss(1.6, 3.6, pdm + noise(22, 2, seed=212) * 1.3)) * ss(10, 24, hubd); camp = (1 - ss(6, 13, hubd + noise(20, 2, seed=213) * 4)) * (reg != 4) * .85; tc = W_[0][..., None] * np.array((.55, .43, .28)) + W_[1][..., None] * np.array((.50, .44, .36)) + W_[2][..., None] * np.array((.72, .73, .76)) + W_[3][..., None] * np.array((.38, .34, .33)) + W_[4][..., None] * np.array((.75, .57, .35)); path = np.clip(np.maximum(tr, camp), 0, 1) * land * (vd > 13); C = mix(C, tc * (0.88 + .24 * n3)[..., None], path * .9)
# lava: rivers, crater pools and trickles down the big cone
ang = np.arctan2(np.mgrid[0:N, 0:N][0] - 494, np.mgrid[0:N, 0:N][1] - 1589); streak = np.zeros((N, N), np.float32)
for a0, ln, wd in ((1.2, 185, .055), (1.95, 215, .045), (2.6, 120, .05), (0.35, 105, .05)): streak = np.maximum(streak, (1 - ss(wd * .5, wd, np.abs(np.angle(np.exp(1j * (ang - a0 - .10 * np.sin(r1 / 19)))))) * 1) * (r1 > 26) * (1 - ss(ln * .6, ln, r1)))
lava = np.maximum.reduce([1 - ss(0, 4.5, ld), 1 - ss(19, 25, r1), 1 - ss(16, 21, r2), streak * .95]) * land; lava = np.clip(lava, 0, 1)
# shading: hollows darker, ridges lighter, long shadows from peaks (sun from the south-west, 42 degrees up)
ao = np.ones((N, N), np.float32)
for s, k in ((2.2, .10), (7, .050), (24, .009)): ao *= np.clip(1 - k * (g(h, s) - h), .72, 1.10)
sx, sy = -0.62, 0.785; el = np.tan(np.radians(42)); occ = np.zeros((N, N), np.float32); hs = np.where(land, h, 0)
for i in range(2, 74, 2): d = i * 1.6; occ = np.maximum(occ, nd.shift(hs, (-sy * d, -sx * d), order=1, mode="nearest") - hs - d * PX * el)
sh = g(ss(0, 7, occ), 1.4); C = C * ao[..., None]; C = C * (1 - sh[..., None] * np.array((.46, .40, .30)))
# water colour by depth; alpha holds lava on land and shore foam in water
dep = -h; sea = mix(mix((.36, .74, .70), (.10, .47, .60), ss(.4, 5.5, dep)), (.035, .17, .34), ss(5, 16, dep)); riv = mix((.42, .60, .46), (.17, .43, .42), ss(.05, .7, dep)); wat = ss(.02, -.05, h); inl = land & (vd < 40); C = mix(C, np.where(inl[..., None], riv, sea), wat); foam = (1 - ss(.0, 1.3, dep)) * wat; A_ = np.where(h < 0, foam, lava)
Image.fromarray((np.dstack([np.clip(C, 0, 1), np.clip(A_, 0, 1)]) * 255 + .5).astype(np.uint8)).save(out + "/ground_color_30km.png", optimize=False, compress_level=6)
# detail weights: grass, sand, snow, dirt
wg = W_[0] * (1 - steep) + W_[1] * alp * .8; wn = W_[2] * (1 - ice * .85) + W_[1] * cap; wd_ = W_[4]; dirt = np.clip(1 - wg - wn - wd_, 0, 1); sand = np.maximum(bw * (reg != 3), bank * .5); w = np.stack([wg, wd_, wn, dirt], -1); w = mix(w, (0, 1, 0, 0), sand); w = mix(w, (0, 0, 0, 1), path); w = mix(w, (0, 0, .25, 0), ice * W_[2] * .95); w /= np.maximum(w.sum(-1, keepdims=True), 1); hot = (lava > .5) & land; w = np.where(hot[..., None], 0, np.maximum(w, 0)); q = lambda a: a.reshape(N // 2, 2, N // 2, 2, *a.shape[2:]).mean((1, 3)); qw = q(w); qw = np.where((q(hot[..., None].astype(np.float32)) > .5), 0, qw); Image.fromarray((np.clip(qw, 0, 1) * 255 + .5).astype(np.uint8)).save(out + "/ground_weights_30km.png", optimize=True)
# plants: trees, grass, rocks, bushes
free = land * ss(.3, 1.2, h) * (1 - np.clip(path * 1.6, 0, 1)) * ss(17, 24, vd); flat = 1 - ss(29, 38, slope); op = 1 - ss(.10, .55, clear); pine, palm = up(L["pine"]), up(L["palm"]); shore = ss(48, 85, dl)
tj = np.clip(.10 + 1.15 * ss(.05, .5, tree), 0, 1) * (1 - meadow * .93); tm = alp * ss(.35, .7, n1 * .6 + n2 * .4) * .75; ts = np.clip(.05 + 1.2 * pine, 0, 1) * (lk > 9); tl = .5 * ss(.35, .75, n1) * (ld > 22) * (r1 > 120) * (r2 > 70); td = np.clip(palm * 1.25, 0, 1) * (1 - mes); tr_ = (W_[0] * tj + W_[1] * tm + W_[2] * ts + W_[3] * tl + W_[4] * td) * free * flat * op * shore
gs = (W_[0] * (1 - .45 * wood) * (.72 + .28 * n2) + W_[1] * alp * .55 + W_[4] * np.clip(palm * .5, 0, .35)) * free * (1 - ss(31, 40, slope)) * (1 - bw) * (1 - ss(.6, 1, clear) * .25)
foot = ss(1.5, 9, nd.maximum_filter(h, 13) - h) * (1 - ss(28, 40, slope)); rk = (W_[0] * (.16 + .7 * foot + .10 * meadow) + W_[1] * (.35 + .6 * foot) + W_[2] * (.14 + .5 * foot) * (lk > 6) + W_[3] * .55 * (ld > 9) + W_[4] * (.10 + .8 * foot)) * free * op; bu = (W_[0] * (.35 + .5 * wood) + W_[1] * alp * .4 + W_[2] * .08 + W_[4] * (.25 + palm * .5) * (1 - mes) + W_[3] * .15 * (ld > 12)) * free * flat * (1 - ss(.2, .8, clear)) * shore
Image.fromarray((np.clip(q(np.stack([tr_, gs, rk, bu], -1)), 0, 1) * 255 + .5).astype(np.uint8)).save(out + "/plants_30km.png", optimize=True)
lit = np.clip((-(gx * -sx * -1 + gy * -sy * -1) * .74 + .67) / np.sqrt(1 + gx ** 2 + gy ** 2), 0, 1); lit = np.clip(((gx * -sx + gy * -sy) * -1 * -.74 + .67) / np.sqrt(1 + gx ** 2 + gy ** 2), 0, 1); V = C * np.where(land, .45 + .85 * lit, 1)[..., None]; V = np.where((lava > .4)[..., None], (1, .42, .08), V); dots = np.random.default_rng(1).random((N, N)) < tr_ * .10; V = np.where(nd.binary_dilation(dots)[..., None], V * .42, V)
im = Image.fromarray((np.clip(V, 0, 1) * 255).astype(np.uint8)); im.resize((1280, 1280), Image.LANCZOS).save(here + "/painted.png"); im.crop((480, 760, 1120, 1240)).resize((1280, 960), Image.LANCZOS).save(here + "/painted_jungle.png")
print("painted in %.0fs; tree cover %.2f, grass %.2f of land" % (time.time() - T0, tr_[land].mean(), gs[land].mean()))
