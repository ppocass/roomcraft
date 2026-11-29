#!/usr/bin/env python3
"""compare-summaries.py A.json B.json : exit 0 if two summaries (oracle vs roomcraft) describe the same home.
Compares counts, name, wallsDetail, roomsDetail, furnitureDetail; numbers within 1e-3 (angles 1e-5)."""
import json, sys

KEYS = ["name", "levels", "walls", "rooms", "furniture", "doorsOrWindows", "labels", "dimensionLines", "polylines"]

def close(a, b, path):
    if isinstance(a, bool) or isinstance(b, bool):
        return a == b or fail(path, a, b)
    if isinstance(a, (int, float)) and isinstance(b, (int, float)):
        tol = 1e-5 if path.endswith("angle") else 1e-3
        return abs(a - b) <= tol or fail(path, a, b)
    if isinstance(a, list) and isinstance(b, list):
        if len(a) != len(b):
            return fail(path + ".len", len(a), len(b))
        return all(close(x, y, f"{path}[{i}]") for i, (x, y) in enumerate(zip(a, b)))
    if isinstance(a, dict) and isinstance(b, dict):
        return all(close(a.get(k), b.get(k), f"{path}.{k}") for k in a)
    return a == b or fail(path, a, b)

def fail(path, a, b):
    print(f"DIFF {path}: {a!r} != {b!r}")
    return False

a, b = (json.load(open(f)) for f in sys.argv[1:3])
ok = a.get("ok") is True and b.get("ok") is True
ok = all([close(a.get(k), b.get(k), k) for k in KEYS]) and ok
for k in ["wallsDetail", "roomsDetail", "furnitureDetail"]:
    ok = close(a.get(k), b.get(k), k) and ok
print("SAME" if ok else "DIFFERENT")
sys.exit(0 if ok else 1)
