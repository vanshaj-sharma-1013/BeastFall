# For each camp, the landmark to face on arrival: the most striking high ground 250-1500 m away.
import sys, json; sys.path.insert(0, sys.argv[1]); import numpy as np
Z = np.load(sys.argv[2] + "/height.npz"); h = Z["h"]; N = h.shape[0]; PX = 6000 / N; hubs = json.load(open(sys.argv[2] + "/hubs.json"))["hubs"]; Y, X = np.mgrid[0:N, 0:N]; out = {}
for n, (u, v) in hubs.items():
    d = np.hypot(X - u * N, Y - v * N) * PX; base = h[int(v * N), int(u * N)]; s = (h - base) / np.maximum(d, 1) * 1000 - d * 0.004; s[(d < 250) | (d > 1500)] = -1e9; y, x = np.unravel_index(s.argmax(), s.shape)
    out[n] = [round(x / N, 4), round(y / N, 4)]; print(n, "faces", out[n], "%.0f m away, %.0f m higher" % (d[y, x], h[y, x] - base))
w = json.load(open(sys.argv[3], encoding="utf-8")); t = open(sys.argv[3], encoding="utf-8").read()
import re
for n, uv in out.items():
    deg = w["regions"][n]["arrival_view_deg"]; t = t.replace('"arrival_view_deg": %s,' % deg, '"arrival_view": [%s, %s],' % tuple(uv), 1)
assert "arrival_view_deg" not in t; json.loads(t); open(sys.argv[3], "w", encoding="utf-8", newline="\n").write(t)
