#!/usr/bin/env python3
"""rc-scene-check.py <out.obj> : checks the OBJ exported from f2-furniture.sh3d."""
import re, sys, collections
V = []; groups = collections.defaultdict(list); g = None
for line in open(sys.argv[1]):
    t = line.split()
    if not t: continue
    if t[0] == "v": V.append(tuple(map(float, t[1:4])))
    elif t[0] == "g": g = t[1]
    elif t[0] == "f":
        idx = [int(x.split("/")[0]) for x in t[1:]]
        idx = [i - 1 if i > 0 else len(V) + i for i in idx]
        groups[g].append(idx)
kinds = collections.Counter(k.split("_")[0] for k in groups)
print(dict(kinds))
wall_ids = {k.split("_")[1] for k in groups if k.startswith("wall")}
assert len(wall_ids) == 4, wall_ids
assert kinds["floor"] >= 1 and kinds["ceiling"] >= 1, kinds
fur_ids = {k.split("_")[1] for k in groups if k.startswith("furniture")}
assert len(fur_ids) == 3, fur_ids
tri = sum(len(f) - 2 for fs in groups.values() for f in fs); assert tri > 50, tri
# door 'Porte' at x=200, plan y=300, width 90, height 210, in the bottom wall (y=300, thickness 10): must be a hole
for k, fs in groups.items():
    if not k.startswith("wall"): continue
    for f in fs:
        c = [sum(V[i][a] for i in f) / len(f) for a in range(3)]
        assert not (160 < c[0] < 240 and 5 < c[1] < 205 and 290 < c[2] < 310), ("wall face inside door opening", k, c)
xs = [v[0] for v in V]; ys = [v[1] for v in V]; zs = [v[2] for v in V]
assert -10 <= min(xs) and max(xs) <= 410 and -1e-6 <= min(ys) and max(ys) <= 250.01 and -10 <= min(zs) and max(zs) <= 310, (min(xs), max(xs), min(ys), max(ys), min(zs), max(zs))
print("SCENE OK")
