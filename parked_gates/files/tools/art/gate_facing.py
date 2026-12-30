"""Step 7b: turns every gate towards the trail that leads to it from the camp. 7_fit_30km.py runs it at the end.

    python gate_facing.py <project folder>

Adds "yaw" to data/gates.json: degrees, 0 looks south (+z), 90 looks east (+x).
"""
import json
import sys

import numpy as np

AWAY_M = 26.0


def turn(project):
    read = lambda name: json.load(open(f"{project}/data/{name}.json", encoding="utf8"))
    gates, trails, world = read("gates"), read("trails")["trails"], read("world_rules")
    size = world["streaming"]["full_world_size_km"] * 1000.0
    lines = [np.array(t) * size for t in trails]
    points = np.concatenate([a + (b - a) * np.linspace(0, 1, 40)[:, None] for t in lines for a, b in zip(t[:-1], t[1:])])
    for gate in gates["gates"]:
        at = np.array(gate["at"]) * size
        off = points - at
        far = np.linalg.norm(off, axis=1)
        ring = off[np.abs(far - AWAY_M) < 2.5]          # Every way out of the clearing.
        ways = ring / np.linalg.norm(ring, axis=1)[:, None]
        home = np.array(world["regions"][gate["region"]]["center"]) * size - at
        way = ways[np.argmax(ways @ (home / np.linalg.norm(home)))]
        gate["yaw"] = round(float(np.degrees(np.arctan2(way[0], way[1]))), 1)
    rows = ",\n".join("\t\t" + json.dumps(x) for x in gates["gates"])
    with open(f"{project}/data/gates.json", "w", encoding="utf8", newline="\n") as file:
        file.write('{\n\t"_about": %s,\n\t"gates": [\n%s\n\t]\n}\n' % (json.dumps(gates["_about"]), rows))


if __name__ == "__main__":
    turn(sys.argv[1])
