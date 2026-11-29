#!/usr/bin/env python3
"""rc-session-check.py <roomcraft binary> <repo> : drives `roomcraft mcp` like an agent, then checks with the SH3D oracle."""
import json, shutil, subprocess, sys
B, REPO = sys.argv[1], sys.argv[2]
F = "/tmp/rc-sess.sh3d"
shutil.copy(f"{REPO}/Tests/RoomcraftCoreTests/Fixtures/sh3d/f2-furniture.sh3d", F)
p = subprocess.Popen([B, "mcp", F], stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True)
n = [0]
def rpc(method, params=None):
    n[0] += 1
    msg = {"jsonrpc": "2.0", "id": n[0], "method": method}
    if params is not None: msg["params"] = params
    p.stdin.write(json.dumps(msg) + "\n"); p.stdin.flush()
    while True:
        line = p.stdout.readline()
        assert line, "server closed stdout"
        r = json.loads(line)
        if r.get("id") == n[0]: return r
def call(name, args, expect_error=False):
    r = rpc("tools/call", {"name": name, "arguments": args})["result"]
    assert r.get("isError", False) == expect_error, (name, args, r)
    return r if expect_error else json.loads(r["content"][0]["text"])
assert rpc("initialize", {"protocolVersion": "2025-06-18", "capabilities": {}, "clientInfo": {"name": "t", "version": "1"}})["result"]["serverInfo"]["name"] == "roomcraft"
p.stdin.write(json.dumps({"jsonrpc": "2.0", "method": "notifications/initialized"}) + "\n"); p.stdin.flush()
names = {t["name"] for t in rpc("tools/list")["result"]["tools"]}
need = {"get_summary","list_levels","list_walls","list_rooms","list_furniture","get_element","move_furniture","rotate_furniture",
        "resize_furniture","move_wall","set_baseboard","rename_room","set_attribute","undo","redo","save"}
assert need <= names, need - names
s = call("get_summary", {}); assert s["walls"] == 4 and s["furniture"] == 3, s
fur = call("list_furniture", {})["furniture"]
table = [f for f in fur if f["name"] == "Table"][0]; assert abs(table["x"] - 200) < 1e-3, table
armoire = [f for f in fur if f["name"] == "Armoire"][0]; assert abs(armoire["angle"] - 90) < 1e-3, armoire  # degrees
r = call("move_furniture", {"id": table["id"], "dx": 10}); assert abs(r["x"] - 210) < 1e-3, r
assert call("get_element", {"id": table["id"]})["attributes"]["x"] == "210.0"
call("move_furniture", {"name": "Nimporte", "x": 1, "y": 1}, expect_error=True)
call("move_furniture", {"id": table["id"]}, expect_error=True)  # nothing to do = error
assert call("undo", {})["undone"] is True
assert call("get_element", {"id": table["id"]})["attributes"]["x"] == "200.0"
assert call("redo", {})["redone"] is True
r = call("rotate_furniture", {"name": "Table", "angle": 45}); assert abs(r["angle"] - 45) < 1e-3, r
walls = call("list_walls", {})["walls"]; assert len(walls) == 4 and "id" in walls[0] and "start" in walls[0], walls[0]
call("set_baseboard", {"wall_id": walls[0]["id"], "side": "left", "height": 10, "thickness": 1.5, "color": "#FF0000"})
rooms = call("list_rooms", {})["rooms"]; call("rename_room", {"id": rooms[0]["id"], "name": "Séjour"})
assert call("list_rooms", {})["rooms"][0]["name"] == "Séjour"
call("set_attribute", {"id": "nope", "name": "x", "value": "1"}, expect_error=True)
call("save", {})
p.stdin.close(); p.wait(timeout=20)
o = json.loads(subprocess.run([f"{REPO}/scripts/sh3d-oracle.sh", "summary", F], capture_output=True, text=True).stdout)
assert o["ok"] and not o["damaged"], o
t = [f for f in o["furnitureDetail"] if f["name"] == "Table"][0]
assert abs(t["x"] - 210) < 1e-3 and abs(t["angle"] - 0.7853982) < 1e-5, t
assert o["roomsDetail"][0]["name"] == "Séjour", o["roomsDetail"]
print("SESSION OK")
