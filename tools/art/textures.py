"""Bakes the small shared textures from CC0 sources (Quaternius, ambientCG) and from noise.
Usage: python build_textures.py <libs> <nature glTF dir> <ambientCG dir> <out dir> <part>"""
import sys; sys.path.insert(0, sys.argv[1])
import numpy as np
from PIL import Image
from scipy import ndimage as nd
NAT, ACG, OUT, PART = sys.argv[2:6]
def img(p, s, mode="RGB"): return np.asarray(Image.open(p).convert(mode).resize((s, s), Image.LANCZOS)).astype(np.float32) / 255
def save(a, n): Image.fromarray((np.clip(a, 0, 1) * 255 + 0.5).astype(np.uint8)).save(f"{OUT}/{n}.png", optimize=True); print(n, a.shape, a.reshape(-1, a.shape[-1] if a.ndim == 3 else 1).mean(0).round(2), flush=True)
wrap = lambda a, s: nd.gaussian_filter(a, s, mode="wrap")
def spectral(n, power, seed, lo=1, hi=1e9):
    """Tileable noise with a power-law spectrum, scaled to unit variance."""
    r = np.random.default_rng(seed); f = np.fft.fftfreq(n) * n; k = np.hypot(f[:, None], f[None]); k[0, 0] = 1; a = k ** -power * (k >= lo) * (k <= hi); a[0, 0] = 0
    x = np.fft.ifft2(np.fft.fft2(r.standard_normal((n, n))) * a).real; return ((x - x.mean()) / x.std()).astype(np.float32)
if PART in ("leaves", "all"):
    s = 512; tiles = []
    for i, n in enumerate(["Bark_NormalTree", "Bark_TwistedTree", "Bark_DeadTree", "Leaves_NormalTree", "Leaves_TwistedTree", "Leaf_Pine", "Leaves", "Flowers"]):
        a = img(f"{NAT}/{n}.png", s, "RGBA")
        if i < 3: a[..., 3] = 1; a[..., :3] = a[..., :3] * (1.25 if i else 1.05)
        elif i < 6:
            m = a[..., 3] > 0.5; lab, k = nd.label(m); r = np.random.default_rng(i).uniform(0.70, 1.0, k + 1); d = nd.distance_transform_edt(m); near = nd.distance_transform_edt(~m, return_distances=False, return_indices=True); tone = r[lab]; y = np.mgrid[0:s, 0:s][0] / s
            v = (tone * (0.86 + 0.14 * np.clip(d / 16, 0, 1)) if i < 5 else 0.78 + 0.22 * np.abs(np.sin(y * 60 + np.abs(np.mgrid[0:s, 0:s][1] / s - .5) * 40)) * np.clip(d / 20, 0.2, 1)); v = v[near[0], near[1]]; a[..., :3] = v[..., None]
        else: near = nd.distance_transform_edt(a[..., 3] < 0.6, return_distances=False, return_indices=True); a[..., :3] = a[near[0], near[1], :3]
        tiles.append(a)
    tiles.append(np.ones((s, s, 4), np.float32)); g = np.concatenate([np.concatenate(tiles[r * 3:r * 3 + 3], 1) for r in range(3)], 0); save(g, "leaf_layers")
if PART in ("ground", "all"):
    s = 512; ch = []
    for n, kc, kn in (("Grass004", 1.0, 0.25), ("Ground080", 0.5, 0.85), ("Snow010A", 0.5, 1.0), ("Ground103", 0.9, 0.45)):
        c = img(f"{ACG}/{n}/{n}_1K-JPG_Color.jpg", s).mean(-1); ao = img(f"{ACG}/{n}/{n}_1K-JPG_AmbientOcclusion.jpg", s, "L"); nr = img(f"{ACG}/{n}/{n}_1K-JPG_NormalGL.jpg", s) * 2 - 1; lit = nr[..., 0] * -0.6 + nr[..., 1] * 0.8
        hp = lambda x, q: (lambda y: (y - y.mean()) / y.std())(x - wrap(x, q)); v = hp(c * ao, 34) * kc + hp(lit, 40) * kn; v = v / v.std(); ch.append(0.5 + np.clip(v, -2.7, 2.7) * 0.17)
    save(np.stack(ch, -1), "ground_detail")
    s = 1024; c = img(f"{ACG}/Rock030/Rock030_1K-JPG_Color.jpg", s); ao = img(f"{ACG}/Rock030/Rock030_1K-JPG_AmbientOcclusion.jpg", s, "L"); nr = img(f"{ACG}/Rock030/Rock030_1K-JPG_NormalGL.jpg", s) * 2 - 1; l = c * (0.45 + 0.55 * ao[..., None]) * (1 + 0.55 * (nr[..., 1] * 0.75 - nr[..., 0] * 0.5))[..., None]
    l = l / (0.35 * l.mean() + 0.65 * np.stack([wrap(l.mean(-1), 90)] * 3, -1)) * 0.5; m = l.mean(-1, keepdims=True); l = m + (l - m) * 1.25; save(l, "rock")
    l = img(f"{ACG}/Lava004/Lava004_1K-JPG_Color.jpg", 512); save(l, "lava")
    a = spectral(256, 1.7, 1); b = spectral(256, 1.1, 2, 4, 60); w = spectral(256, 1.6, 3, 3, 40); gy, gx = np.gradient(np.pad(w, 1, mode="wrap")); gx, gy = gx[1:-1, 1:-1], gy[1:-1, 1:-1]; q = 2.4 * gx.std(); save(np.stack([0.5 + a * 0.19, 0.5 + b * 0.17, 0.5 + gx / q * 0.2, 0.5 + gy / q * 0.2], -1), "noise")
if PART in ("sky", "all"):
    n = 1024; warp = spectral(n, 1.9, 9) * 10; base = spectral(n, 1.55, 7, 3) + 0.55 * spectral(n, 1.2, 8, 14); Y, X = np.mgrid[0:n, 0:n]; base = nd.map_coordinates(base, [Y + warp, X + np.roll(warp, 311, 0)], order=1, mode="wrap")
    cover = np.clip((base - 0.62) / 0.85, 0, 1); cover = cover * cover * (3 - 2 * cover); thick = wrap(cover, 9); lit = np.clip(0.93 - 0.42 * np.clip(np.roll(thick, (10, 10), (0, 1)) - 0.25, 0, 1) + 0.16 * (cover - thick), 0, 1); wisp = np.clip((spectral(n, 1.7, 12, 2) * 0.5 + np.repeat(spectral(n, 1.2, 13, 5), 1, 0) * 0.5 - 0.35) / 1.6, 0, 1)
    H, Wd = 256, 2048; z = np.full((H, Wd), -1e9, np.float32); nx = np.zeros((H, Wd), np.float32); ny = np.zeros_like(nx); r = np.random.default_rng(21); yy, xx = np.mgrid[0:H, 0:Wd].astype(np.float32); alpha = np.zeros((H, Wd), np.float32)
    for cx, wd, ht in ((180, 190, 150), (520, 120, 80), (820, 240, 190), (1180, 130, 95), (1480, 210, 160), (1830, 150, 105)):
        for _ in range(170):
            u = r.normal(0, 0.42); u = np.clip(u, -1, 1); top = ht * (1 - abs(u) ** 1.7); h = r.uniform(0, 1) ** 0.8 * top; rad = r.uniform(9, 26) * (0.65 + 0.6 * (1 - h / ht)); px = cx + u * wd; py = H - 14 - h; dx = (xx - px + Wd / 2) % Wd - Wd / 2; dy = yy - py; d2 = dx * dx + dy * dy; m = d2 < rad * rad; zz = np.sqrt(np.maximum(rad * rad - d2, 0)) + r.uniform(-14, 14); k = m & (zz > z); z[k] = zz[k]; nx[k] = (dx / rad)[k]; ny[k] = (-dy / rad)[k]; alpha[m] = 1
    dist = spectral(512, 1.3, 31, 6); dist = np.tile(dist, (1, 4))[:H] * 3.0; mc = lambda a, o=1: nd.map_coordinates(a, [yy + dist, xx + np.roll(dist, 97, 1)], order=o, mode="grid-wrap"); al = nd.gaussian_filter(mc(alpha), 1.3, mode="wrap"); lt = nd.gaussian_filter(np.clip(0.66 + 0.30 * ny - 0.20 * nx, 0, 1) * alpha, 2.4, mode="wrap") / (nd.gaussian_filter(alpha, 2.4, mode="wrap") + 1e-3); lt = mc(lt); fade = np.clip((H - 8 - yy) / 66, 0, 1); al = al * fade
    save(np.stack([cover, lit, wisp], -1), "clouds"); save(np.stack([lt, al, lt * 0], -1), "cloud_band")
