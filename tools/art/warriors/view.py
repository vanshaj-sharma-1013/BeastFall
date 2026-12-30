"""Your original files seen from any side, with a grid in mm: view.py <libs> <out.png> <pixels> then <id>|x,y,z (m)|yaw|pitch|metres|grid mm ..."""
import os, sys; sys.path[:0] = [sys.argv[1], os.path.dirname(os.path.abspath(__file__))]
import numpy as np, texel; from PIL import Image, ImageDraw, ImageFont
out, px = sys.argv[2], int(sys.argv[3]); ims = []; last = None; font = ImageFont.load_default(13)
for spec in sys.argv[4:]:
    id, c, y, p, m, g = spec.split("|"); c = np.array([float(v) for v in c.split(",")]); y, p = np.radians(float(y)), np.radians(float(p)); m = float(m); g = float(g)
    if id != last: S = texel.Splats(id + "_splats.npz"); last = id
    d = np.array([np.sin(y) * np.cos(p), np.sin(p), np.cos(y) * np.cos(p)]); r = np.array([np.cos(y), 0, -np.sin(y)]); u = np.cross(d, r)
    q = (np.arange(px) + .5) / px * m - m / 2; X = c + q[None, :, None] * r + (-q)[:, None, None] * u
    col, cov, _ = S.look(X.reshape(-1, 3), np.broadcast_to(d, (px * px, 3)), float(os.environ.get("FRONT", .5)), .5); im = col * cov[:, None] + (1 - cov[:, None]) * np.array([.235, .247, .27]); im = Image.fromarray((im.reshape(px, px, 3).clip(0, 1) * 255 + .5).astype(np.uint8))
    if g:
        dr = ImageDraw.Draw(im, "RGBA"); a0 = c @ r * 1000; b0 = c @ u * 1000; k = px / (m * 1000)
        for v in np.arange(np.ceil((a0 - m * 500) / g) * g, a0 + m * 500, g): x = (v - a0) * k + px / 2; dr.line((x, 0, x, px), fill=(255, 255, 255, 70 if round(v / g) % 5 else 150)); dr.text((x + 2, 2), "%d" % v, font=font, fill=(255, 255, 0))
        for v in np.arange(np.ceil((b0 - m * 500) / g) * g, b0 + m * 500, g): x = px / 2 - (v - b0) * k; dr.line((0, x, px, x), fill=(255, 255, 255, 70 if round(v / g) % 5 else 150)); dr.text((2, x + 1), "%d" % v, font=font, fill=(0, 255, 255))
    ims.append(im)
n = len(ims); cols = min(n, 3); o = Image.new("RGB", (cols * px, (n + cols - 1) // cols * px)); [o.paste(i, (k % cols * px, k // cols * px)) for k, i in enumerate(ims)]; o.save(out); print(o.size)
