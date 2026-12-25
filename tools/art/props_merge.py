import json, sys
o = {"props": {}}
for p in "abc": d = json.load(open(f"{sys.argv[1]}/props_{p}.json")); o["layers"] = d["layers"]; o["props"].update(d["props"])
cells = [n for n in o["props"] if n.split("_")[0] in ("tree", "giant", "pine", "dead", "palm")]; o["billboards"] = {n: [i % 8, i // 8] for i, n in enumerate(cells)}
json.dump(o, open(sys.argv[1] + "/props.json", "w"), separators=(",", ":")); print(len(o["props"]), "props,", len(cells), "billboards")
