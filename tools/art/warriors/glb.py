"""Reads the numbers out of a GLB."""
import json, struct, numpy as np
def load(p):
    b = open(p, "rb").read(); n = struct.unpack("<I", b[12:16])[0]; return json.loads(b[20:20 + n]), b[28 + n:]
def acc(j, b, i):
    a = j["accessors"][i]; v = j["bufferViews"][a["bufferView"]]; k = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4, "MAT4": 16}[a["type"]]; t = {5126: "f4", 5123: "u2", 5121: "u1", 5125: "u4"}[a["componentType"]]
    return np.frombuffer(b, t, a["count"] * k, v.get("byteOffset", 0) + a.get("byteOffset", 0)).reshape(-1, k)
def body(p):
    j, b = load(p); q = j["meshes"][0]["primitives"][0]; at = q["attributes"]; return dict(v=acc(j, b, at["POSITION"]), uv=acc(j, b, at["TEXCOORD_0"]), n=acc(j, b, at["NORMAL"]), f=acc(j, b, q["indices"]).reshape(-1, 3).astype(np.int64), j=acc(j, b, at["JOINTS_0"]), w=acc(j, b, at["WEIGHTS_0"]), names=[j["nodes"][i]["name"] for i in j["skins"][0]["joints"]], json=j)
