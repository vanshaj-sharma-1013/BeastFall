import sys; sys.path.insert(0, sys.argv[1]); import numpy as np; from PIL import Image; from scipy import ndimage as nd
a = np.asarray(Image.open(sys.argv[2])).astype(np.float32) / 255; al = a[..., 3]; ix = nd.distance_transform_edt(al < 0.35, return_distances=False, return_indices=True); rgb = a[ix[0], ix[1], :3]; Image.fromarray((np.dstack([rgb, np.clip(al * 1.25, 0, 1)]) * 255).astype(np.uint8)).save(sys.argv[3], optimize=True)
bg = np.array([0.55, 0.72, 0.9]); Image.fromarray(((rgb * al[..., None] + bg * (1 - al[..., None])) * 255).astype(np.uint8)).save(sys.argv[4])
