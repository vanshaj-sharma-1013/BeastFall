# Picks camp centres and four base plots per region: inside the region, away from lakes, lava, rivers and peaks.
import sys, json; sys.path.insert(0, sys.argv[1]); import numpy as np; from scipy import ndimage as nd
H = sys.argv[2]; L = np.load(H + "/layers.npz"); reg, land = L["region"], L["land"]; Y, X = np.mgrid[0:1024, 0:1024]; ed = nd.distance_transform_edt
val = np.zeros((1024, 1024), bool)
for v in np.load(H + "/valleys.npy"): p = v.round().astype(int); val[p[:, 1], p[:, 0]] = True
haz = np.minimum(np.minimum(ed(~L["lake"]), ed(~L["lava"])), ed(~val) - 4); big = nd.binary_opening(L["dune"], iterations=3); haz = np.minimum(haz, ed(~big))
for cx, cy, a in L["peaks"]: haz = np.minimum(haz, np.hypot(X - cx, Y - cy) - 19)
for cx, cy, r in ((794.5, 247, 58), (797, 402, 36)): haz = np.minimum(haz, np.hypot(X - cx, Y - cy) - r)
want = {"jungle": (322, 460), "mountains": (614, 442), "snow": (600, 215), "lava_ash": (790, 560), "desert": (517, 758)}; hubs, plots = {}, {}
for i, n in enumerate(want):
    b = ed((reg == i) & land); s = np.minimum(np.minimum(b, 60) * 0.55, np.minimum(haz, 26)) - 0.045 * np.hypot(X - want[n][0], Y - want[n][1]); s[(b < 16) | (haz < 12)] = -99; y, x = np.unravel_index(s.argmax(), s.shape); hubs[n] = [round(x / 1024, 4), round(y / 1024, 4)]; pts = []; far = np.hypot(X - x, Y - y)
    s = np.minimum(np.minimum(b, haz), 22).astype(float) - np.abs(far - 46) * 0.25; s[(b < 9) | (haz < 8) | (far < 26) | (far > 105)] = -99
    for _ in range(4): py, px = np.unravel_index(s.argmax(), s.shape); assert s[py, px] > -50, n; pts.append([round((px - x) / 1024, 4), round((py - y) / 1024, 4)]); s[np.hypot(X - px, Y - py) < 34] = -99
    plots[n] = pts; print(f"{n:9s} hub px {x},{y} border {b[y,x]:.0f} hazard {haz[y,x]:.0f}; plots", [(x + round(a * 1024), y + round(c * 1024)) for a, c in pts])
json.dump({"hubs": hubs, "plots": plots, "trails": [["jungle", "snow"], ["jungle", "mountains"], ["jungle", "desert"], ["mountains", "desert"], ["mountains", "lava_ash"], ["mountains", "snow"], ["desert", "lava_ash"]]}, open(H + "/hubs.json", "w"))
