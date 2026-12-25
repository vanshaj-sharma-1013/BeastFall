import sys; from PIL import Image, ImageDraw
b = sys.argv[1]; ref = Image.open(b + "_ref.png").convert("RGB"); W, H = ref.size
o = Image.new("RGB", (W + 420, H * 2), (20, 20, 22)); o.paste(ref, (0, 0))
for i in range(4): o.paste(Image.open(f"{b}_view_{i}.png").convert("RGB"), (i * 420, H))
o.paste(Image.open(f"{b}_view_4.png").convert("RGB"), (W, H)); d = ImageDraw.Draw(o)
d.text((8, 8), "YOUR SPLAT FILE (as a splat viewer shows it)", fill=(255, 230, 90)); d.text((8, H + 8), "GAME MODEL (20,000 triangles, 2048 texture)", fill=(120, 230, 255)); d.text((W + 8, H + 8), "game model, bent by the skeleton", fill=(120, 230, 255))
o.save(b + "_compare.png")
