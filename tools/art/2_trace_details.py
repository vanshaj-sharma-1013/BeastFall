# Refines seg.py: mountain/lava border, named lakes, ice peaks, dunes, tree/pine/palm density from the drawing.
import sys; sys.path.insert(0, sys.argv[1])
import numpy as np
from PIL import Image, ImageDraw
from scipy import ndimage as nd
from scipy.interpolate import splprep, splev
src, out = sys.argv[2], sys.argv[3]
im = np.asarray(Image.open(src).convert("RGB")).astype(np.float32) / 255; R, G, B = im[..., 0], im[..., 1], im[..., 2]
region = np.load(out + "/region.npy").astype(int); land = np.load(out + "/land.npy"); ys, xs = np.mgrid[0:1024, 0:1024]
line = [(742, 250), (736, 285), (730, 312), (742, 350), (750, 385), (757, 420), (770, 452), (764, 490), (750, 520), (722, 545), (700, 575)]
bx = np.interp(ys, [p[1] for p in line], [p[0] for p in line]) + 7 * np.sin(ys / 13.0) + 4 * np.sin(ys / 5.7)
dark = (region == 1) | (region == 3); region[dark] = np.where(xs < bx, 1, 3)[dark]
region = np.stack([nd.gaussian_filter((region == k).astype(np.float32), 2) for k in range(5)]).argmax(0)
lake = np.load(out + "/lake.npy"); lab, n = nd.label(lake); keep = np.zeros_like(lake); peaks = []
for i, (cy, cx) in enumerate(nd.center_of_mass(lake, lab, range(1, n + 1))):
    a = int((lab == i + 1).sum())
    if 430 < cx < 690 and 125 < cy < 240 and a > 150 and not (abs(cx - 522) < 8 and abs(cy - 136) < 8): keep |= lab == i + 1
    else: peaks.append([float(cx), float(cy), a])
lake = nd.binary_fill_holes(nd.binary_closing(keep, iterations=2))
def spline(pts, n=400):
    p = np.array(pts, float).T; tck, _ = splprep(p, s=2, k=3); return np.array(splev(np.linspace(0, 1, n), tck)).T
valleys = [spline(v) for v in [
 [(250,395),(262,410),(247,440),(253,470),(264,500),(272,522),(292,540),(298,562),(286,592),(279,618),(245,632),(205,630),(180,612),(173,592),(186,579),(215,575),(240,572)],
 [(422,382),(413,352),(394,334),(368,336),(344,352),(334,382),(341,408),(366,426),(378,445),(362,464),(338,474),(352,488),(372,498),(372,522),(355,543),(357,560),(371,570)],
 [(177,347),(194,360),(214,366),(225,384)], [(211,686),(228,692),(247,694),(276,684)]]]
np.save(out + "/valleys.npy", np.array(valleys))
lava = np.load(out + "/lava.npy"); lab, n = nd.label(nd.binary_dilation(lava, iterations=3)); s = nd.sum(lava, lab, range(1, n + 1))
lava = lava & np.isin(lab, 1 + np.where(s > 60)[0])
dune = (region == 4) & land & (R > 0.88) & (G < 0.757) & (G > 0.5) & (B < 0.36); dune = nd.binary_opening(nd.gaussian_filter(dune.astype(np.float32), 1.5) > 0.5, iterations=2)
green = (region == 4) & land & (G > R * 1.02) & (B < 0.35)
palm = nd.gaussian_filter(green.astype(np.float32), 7)
lum = nd.gaussian_filter(im.mean(-1), 2.2); jungle = (region == 0) & land
tree = np.where(jungle, np.clip((0.150 - lum) / 0.055, 0, 1), 0); tree = nd.gaussian_filter(tree, 2.5)
dk = (region == 2) & land & (im.max(-1) < 0.45) & ~nd.binary_dilation(region == 1, iterations=6) & ~nd.binary_dilation(region == 3, iterations=6) & ~nd.binary_dilation(region == 0, iterations=5)
pine = nd.gaussian_filter(dk.astype(np.float32), 6)
np.savez_compressed(out + "/layers.npz", region=region.astype(np.uint8), land=land, lake=lake, lava=lava, dune=dune, palm=palm / palm.max(), tree=tree / tree.max(), pine=pine / pine.max(), peaks=np.array(peaks))
print("lakes", nd.label(lake)[1], "ice peaks", len(peaks), "dunes", nd.label(dune)[1], "tree cover in jungle %.2f" % (tree[jungle] > 0.4 * tree.max()).mean())
for i, nme in enumerate("jungle mountains snow lava_ash desert".split()):
    m = (region == i) & land; d = nd.distance_transform_edt(m); y, x = np.unravel_index(d.argmax(), d.shape); print(f"{nme:9s} {m.sum()/land.sum():.3f} deepest {x},{y} ({d.max():.0f}px)")
col = np.array([[40, 130, 45], [125, 125, 130], [240, 245, 250], [60, 50, 52], [235, 195, 90]], np.float32)[region]
col = col * (1 - 0.55 * (tree / tree.max())[..., None]) ; col = col * (1 - 0.6 * np.clip(palm / palm.max() + pine / pine.max(), 0, 1)[..., None])
col[lake] = (120, 190, 230); col[lava] = (255, 90, 20); col[dune] = (205, 120, 40); col[~land] = (15, 40, 90)
o = Image.fromarray(col.astype(np.uint8)); d = ImageDraw.Draw(o)
for v in valleys: d.line([tuple(p) for p in v], fill=(140, 240, 120), width=7); d.line([tuple(p) for p in v], fill=(60, 150, 230), width=2)
for p in peaks: d.ellipse([p[0]-5, p[1]-5, p[0]+5, p[1]+5], outline=(255, 0, 255))
o.save(out + "/seg2.png")
