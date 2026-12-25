# Writes Godot .import files with phone-friendly settings.
import os, sys
root = sys.argv[1]
def w(path, importer, typ, params):
    open(os.path.join(root, path + ".import"), "w", newline="\n").write(f'[remap]\n\nimporter="{importer}"\ntype="{typ}"\n\n[deps]\n\nsource_file="res://{path}"\n\n[params]\n\n' + "".join(f"{k}={v}\n" for k, v in params.items()))
def tex(path, vram, mip=True): w(path, "texture", "CompressedTexture2D", {"compress/mode": 2 if vram else 0, "compress/high_quality": "false", "compress/normal_map": 2, "mipmaps/generate": str(mip).lower(), "process/fix_alpha_border": "false", "detect_3d/compress_to": 0})
for n in ("heightmap_30km", "biome_mask_30km", "ground_weights_30km", "plants_30km"): w(f"world/{n}.png", "image", "Image", {})
tex("world/ground_color_30km.png", True)
for n, v in (("billboards", 1), ("rock", 1), ("lava", 1), ("ground_detail", 0), ("noise", 0), ("clouds", 0), ("cloud_band", 0)): tex(f"world/art/{n}.png", bool(v))
w("world/art/leaf_layers.png", "2d_array_texture", "CompressedTexture2DArray", {"compress/mode": 2, "compress/high_quality": "false", "mipmaps/generate": "true", "slices/horizontal": 3, "slices/vertical": 3})
