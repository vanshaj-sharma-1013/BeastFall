"""Are all separate pieces closed, turned outwards and free of folds? pieces_check.py <libs> <x_pieces.npz> ..."""
import sys; sys.path.insert(0, sys.argv[1]); import numpy as np
for file in sys.argv[2:]:
    d = np.load(file); V, F, I, N = d["v"].astype(float) * 1000, d["f"], d["id"], d["n"].astype(float); bad = []
    for k in range(I.max() + 1 if len(I) else 0):
        f = F[I == k]; w = np.cross(V[f[:, 1]] - V[f[:, 0]], V[f[:, 2]] - V[f[:, 0]]); e = np.r_[f[:, [0, 1]], f[:, [1, 2]], f[:, [2, 0]]]; key = {}; [key.__setitem__((a, b), key.get((a, b), 0) + 1) for a, b in e.tolist()]
        turned = sum(1 for (a, b), c in key.items() if c > 1); loose = sum(1 for (a, b) in key if (b, a) not in key); vol = (V[f[:, 0]] * w).sum() / 6; back = ((w * N[f].mean(1)).sum(1) < 0).sum()
        if turned or loose or vol <= 0 or back: bad.append((k, "soft" if d["soft"][I == k][0] else "firm", "used twice %d" % turned, "open %d" % loose, "cm3 %.2f" % (vol / 1000), "against its light %d" % back))
    print(file, "pieces", I.max() + 1 if len(I) else 0, "fine" if not bad else bad)
