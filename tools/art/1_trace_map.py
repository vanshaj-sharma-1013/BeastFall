# Turns the user's drawn map into clean layers (region ids, lakes, valleys, lava, volcanoes, dunes).
import sys; sys.path.insert(0, sys.argv[1])
import numpy as np
from PIL import Image
from scipy import ndimage as nd
src, out = sys.argv[2], sys.argv[3]
im = np.asarray(Image.open(src).convert("RGB")).astype(np.float32) / 255
R, G, B = im[..., 0], im[..., 1], im[..., 2]
mx, mn = im.max(-1), im.min(-1); sat = (mx - mn) / np.maximum(mx, 1e-4)
sea = (B > R * 1.8) & (B > G * 1.25) & (mx < 0.62)
sea = nd.binary_opening(sea, iterations=2)
lab, n = nd.label(sea); sizes = nd.sum(sea, lab, range(1, n + 1)); sea = lab == (1 + int(np.argmax(sizes)))
land = nd.binary_fill_holes(~sea); land = nd.binary_opening(land, iterations=3)
# 0 jungle 1 mountains 2 snow 3 lava_ash 4 desert, then 5 = beach (belongs to its neighbour)
proto = np.full(land.shape, -1)
proto[(G > R * 1.6) & (G > B * 1.6)] = 0
proto[(sat < 0.22) & (mx > 0.27) & (mx < 0.72)] = 1
proto[((mn > 0.78) & (sat < 0.12)) | ((B > 0.8) & (B > R * 1.05) & (mx > .8))] = 2
proto[(sat < 0.3) & (mx <= 0.27)] = 3
proto[(R > 0.75) & (G > 0.5) & (B < 0.52) & (R > G)] = 4
beach = (R > 0.85) & (G > 0.8) & (B > 0.52) & (B < 0.8)
proto[beach] = -1
proto[~land] = -1
# smooth vote so palms, trees, shading and outlines disappear
score = np.stack([nd.gaussian_filter((proto == k).astype(np.float32), 5) for k in range(5)])
region = score.argmax(0); known = score.max(0) > 0.12
idx = nd.distance_transform_edt(~(known & land), return_distances=False, return_indices=True)
region = region[idx[0], idx[1]]
np.save(out + "/region.npy", region.astype(np.uint8)); np.save(out + "/land.npy", land)
lake = (region == 2) & (B > 0.78) & (B - R > 0.09); lake = nd.binary_opening(lake, iterations=1)
lab, n = nd.label(lake); s = nd.sum(lake, lab, range(1, n + 1)); lake = np.isin(lab, 1 + np.where(s > 120)[0])
lava = land & (R > 0.72) & (R > G * 1.5) & (R > B * 2.2) & (region != 4)
lg = nd.gaussian_filter(im, (1.2, 1.2, 0)); valley = (region == 0) & (lg[..., 1] > 0.47) & (lg[..., 0] > 0.15) & (lg[..., 2] > 0.13)
valley = nd.binary_opening(valley, iterations=1); lab, n = nd.label(valley); s = nd.sum(valley, lab, range(1, n + 1)); valley = np.isin(lab, 1 + np.where(s > 90)[0])
dune = (region == 4) & (R > 0.85) & (G < 0.71) & (G > 0.5); dune = nd.binary_opening(dune, iterations=1)
for k, v in dict(lake=lake, lava=lava, valley=valley, dune=dune, beach=beach & land).items(): np.save(f"{out}/{k}.npy", v)
names = "jungle mountains snow lava_ash desert".split(); ys, xs = np.mgrid[0:1024, 0:1024]
print("land share %.3f" % land.mean(), "x", xs[land].min(), xs[land].max(), "y", ys[land].min(), ys[land].max())
for i, nme in enumerate(names):
    m = (region == i) & land; d = nd.distance_transform_edt(m); y, x = np.unravel_index(d.argmax(), d.shape)
    print(f"{nme:9s} {m.sum()/land.sum():.3f} of land; mean uv {xs[m].mean()/1024:.3f},{ys[m].mean()/1024:.3f}; deepest point uv {x/1024:.3f},{y/1024:.3f} ({d.max():.0f}px from an edge)")
for k, v in dict(lake=lake, lava=lava, valley=valley, dune=dune).items():
    lab, n = nd.label(v); print(k, n, "parts", [f"({c[1]:.0f},{c[0]:.0f}):{int(a)}" for c, a in zip(nd.center_of_mass(v, lab, range(1, n+1)), nd.sum(v, lab, range(1, n+1)))][:16])
col = np.array([[40, 130, 45], [125, 125, 130], [240, 245, 250], [60, 50, 52], [235, 195, 90]], np.uint8)[region]
col[lake] = (120, 190, 230); col[lava] = (255, 90, 20); col[valley] = (130, 220, 110); col[dune] = (220, 140, 50); col[~land] = (15, 40, 90)
Image.fromarray(np.concatenate([(im * 255).astype(np.uint8), col], 1)).save(out + "/seg.png")
