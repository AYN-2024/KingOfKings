"""Retargets recorded motion from the CC0 Quaternius Universal Animation Library
(tools/rig/src/anim/AnimationLibrary_Godot_Standard.glb) onto our rifleman skeleton.
Legs, hips, spine and head follow the recording; the arms keep the rifle grip from
build_rifleman.hold() (an upper-body layer), as shooters do in games.
Method: each mapped bone copies the source bone's world rotation change from its rest pose."""
import json
import math
import struct

import numpy as np

## How much of the recorded rotation each bone takes: our chunky soldier holds a rifle,
## so the torso and head move less than the recorded free-armed person.
AMOUNT = {"hips": 0.8, "spine": 0.3, "head": 0.5}

MAP = {  # ours: theirs
    "hips": "DEF-hips", "spine": "DEF-spine.003", "head": "DEF-head",
    "thigh.L": "DEF-thigh.L", "shin.L": "DEF-shin.L", "foot.L": "DEF-foot.L",
    "thigh.R": "DEF-thigh.R", "shin.R": "DEF-shin.R", "foot.R": "DEF-foot.R",
}


def _qmat(q):
    x, y, z, w = q
    return np.array([[1 - 2 * (y * y + z * z), 2 * (x * y - z * w), 2 * (x * z + y * w)],
                     [2 * (x * y + z * w), 1 - 2 * (x * x + z * z), 2 * (y * z - x * w)],
                     [2 * (x * z - y * w), 2 * (y * z + x * w), 1 - 2 * (x * x + y * y)]])


def _matq(m):
    t = np.trace(m)
    if t > 0:
        s = math.sqrt(t + 1.0) * 2
        return np.array([(m[2, 1] - m[1, 2]) / s, (m[0, 2] - m[2, 0]) / s, (m[1, 0] - m[0, 1]) / s, 0.25 * s])
    i = int(np.argmax(np.diag(m)))
    j, k = (i + 1) % 3, (i + 2) % 3
    s = math.sqrt(1.0 + m[i, i] - m[j, j] - m[k, k]) * 2
    q = np.zeros(4)
    q[i] = 0.25 * s
    q[j] = (m[j, i] + m[i, j]) / s
    q[k] = (m[k, i] + m[i, k]) / s
    q[3] = (m[k, j] - m[j, k]) / s
    return q / np.linalg.norm(q)


def _slerp(a, b, t):
    d = float(np.dot(a, b))
    if d < 0:
        b, d = -b, -d
    if d > 0.9995:
        r = a + t * (b - a)
        return r / np.linalg.norm(r)
    th = math.acos(d)
    return (math.sin((1 - t) * th) * a + math.sin(t * th) * b) / math.sin(th)


class Library:
    def __init__(self, path):
        b = open(path, "rb").read()
        cl = struct.unpack("<I", b[12:16])[0]
        self.j = json.loads(b[20:20 + cl])
        self.bin = b[20 + cl + 8:]
        n = self.j["nodes"]
        self.names = [x.get("name", "") for x in n]
        self.idx = {nm: i for i, nm in enumerate(self.names)}
        self.parent = [-1] * len(n)
        for i, x in enumerate(n):
            for c in x.get("children", []):
                self.parent[c] = i
        self.T0 = [np.array(x.get("translation", [0, 0, 0]), float) for x in n]
        self.R0 = [np.array(x.get("rotation", [0, 0, 0, 1]), float) for x in n]
        self.S0 = [np.array(x.get("scale", [1, 1, 1]), float) for x in n]
        self.anims = {a["name"]: a for a in self.j["animations"]}
        self.rest = self._fk(self.T0, self.R0)

    def _acc(self, i):
        a = self.j["accessors"][i]
        bv = self.j["bufferViews"][a["bufferView"]]
        n = {"SCALAR": 1, "VEC3": 3, "VEC4": 4}[a["type"]]
        off = bv.get("byteOffset", 0) + a.get("byteOffset", 0)
        r = np.frombuffer(self.bin, dtype=np.float32, count=a["count"] * n, offset=off)
        return r.reshape(-1, n) if n > 1 else r

    def _fk(self, T, R):
        W = [None] * len(T)

        def get(i):
            if W[i] is None:
                M = np.eye(4)
                M[:3, :3] = _qmat(R[i]) * self.S0[i]
                M[:3, 3] = T[i]
                W[i] = M if self.parent[i] < 0 else get(self.parent[i]) @ M
            return W[i]
        for i in range(len(T)):
            get(i)
        return W

    def duration(self, name):
        a = self.anims[name]
        return max(float(self._acc(a["samplers"][c["sampler"]]["input"]).max()) for c in a["channels"])

    def pose(self, name, t):
        a = self.anims[name]
        T = [x.copy() for x in self.T0]
        R = [x.copy() for x in self.R0]
        for c in a["channels"]:
            node = c["target"]["node"]
            path = c["target"]["path"]
            s = a["samplers"][c["sampler"]]
            ti = self._acc(s["input"])
            vo = self._acc(s["output"])
            k = int(np.searchsorted(ti, t, side="right")) - 1
            k = max(0, min(k, len(ti) - 1))
            k2 = min(k + 1, len(ti) - 1)
            f = 0.0 if k2 == k else (t - ti[k]) / (ti[k2] - ti[k])
            f = min(max(f, 0.0), 1.0)
            if path == "rotation":
                R[node] = _slerp(np.array(vo[k], float), np.array(vo[k2], float), f)
            elif path == "translation":
                T[node] = vo[k] * (1 - f) + vo[k2] * f
        return self._fk(T, R)

    def facing(self):
        """+1 if the library character faces +Z in world space."""
        w = self.rest
        toe = w[self.idx["DEF-toe.L"]][:3, 3]
        foot = w[self.idx["DEF-foot.L"]][:3, 3]
        return 1 if toe[2] > foot[2] else -1


def _rot_only(M):
    m = M[:3, :3]
    u, _, vt = np.linalg.svd(m)
    return u @ vt


def clip(lib, name, B, fps=30, hold=None, flip=None, hips_scale=None):
    """Keys for our skeleton (list of (t, {bone: quat}, hips offset)) from a library clip."""
    flip = lib.facing() if flip is None else flip
    F = np.diag([flip, 1, flip])  # turn their world to ours if they face -Z
    rest = {o: _rot_only(lib.rest[lib.idx[s]]) for o, s in MAP.items()}
    hips_rest = lib.rest[lib.idx[MAP["hips"]]][:3, 3]
    if hips_scale is None:
        hips_scale = B.REST[B.IDX["hips"]][1] / max(hips_rest[1], 1e-6)
    dur = lib.duration(name)
    n = max(2, int(round(dur * fps)))
    keys = []
    raw_t = []
    for i in range(n + 1):
        t = dur * i / n
        W = lib.pose(name, t)
        world = {}
        for o, s in MAP.items():
            D = _rot_only(W[lib.idx[s]]) @ rest[o].T  # change from rest, in their world
            if o in AMOUNT:
                D = _qmat(_slerp(np.array([0, 0, 0, 1.0]), _matq(D), AMOUNT[o]))
            world[o] = F @ D @ F
        p = dict(hold or {})
        # local = parent_world^-1 * world (our rest rotations are identity)
        for o in MAP:
            par = B.PARENT[B.IDX[o]]
            pw = np.eye(3)
            while par >= 0:
                pn = B.NAMES[par]
                if pn in world:
                    pw = world[pn]
                    break
                par = B.PARENT[par]
            p[o] = _matq(pw.T @ world[o])
        hp = (W[lib.idx[MAP["hips"]]][:3, 3] - hips_rest) * hips_scale
        hp = F @ hp
        raw_t.append(hp)
        keys.append([t, p, hp])
    # in place: no drift forward or sideways
    rt = np.array(raw_t)
    for k in keys:
        k[2] = (0.0, float(k[2][1]), 0.0)
    return [tuple(k) for k in keys]
