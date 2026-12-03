"""Builds assets/units/rifleman.glb from the owner's untextured, unrigged Tripo3D models:
paints it (paint.py), rigs it, puts the rifle in its hands and animates it.
Pure Python + numpy, no Blender needed.

Run: python3 tools/rig/build_rifleman.py tools/rig/src/kok-rifleman-001.glb \
         tools/rig/src/kok-rifleman-rifle-001.glb assets/units/rifleman.glb tools/rig/src/rifleman
Motion reference: the owner's top-down soldier clip (walk, run, crouch walk, fire, reload).
Model space: glTF, Y up, height 1, front +Z, the character's left is +X.
"""
import json
import math
import struct
import sys

import numpy as np

sys.path.insert(0, __file__.rsplit("/", 1)[0])
import paint  # noqa: E402
import bake as baker  # noqa: E402
import project  # noqa: E402

FPS = 30

# ---------------- glb in ----------------

def load(p):
    b = open(p, "rb").read()
    cl = struct.unpack("<I", b[12:16])[0]
    j = json.loads(b[20:20 + cl])
    bin_ = b[20 + cl + 8:]

    def acc(i, n):
        a = j["accessors"][i]
        bv = j["bufferViews"][a["bufferView"]]
        dt = {5126: np.float32, 5125: np.uint32, 5123: np.uint16}[a["componentType"]]
        off = bv.get("byteOffset", 0) + a.get("byteOffset", 0)
        r = np.frombuffer(bin_, dtype=dt, count=a["count"] * n, offset=off)
        return r.reshape(-1, n) if n > 1 else r

    pr = j["meshes"][0]["primitives"][0]
    return (acc(pr["attributes"]["POSITION"], 3).astype(np.float64),
            acc(pr["attributes"]["NORMAL"], 3).astype(np.float64),
            acc(pr["indices"], 1).reshape(-1, 3).astype(np.int64))


# ---------------- quaternions (x, y, z, w) ----------------

def q_axis(axis, deg):
    a = np.asarray(axis, float)
    a = a / np.linalg.norm(a)
    h = math.radians(deg) / 2
    return np.r_[a * math.sin(h), math.cos(h)]


def q_mul(a, b):
    ax, ay, az, aw = a
    bx, by, bz, bw = b
    return np.array([aw * bx + ax * bw + ay * bz - az * by,
                     aw * by - ax * bz + ay * bw + az * bx,
                     aw * bz + ax * by - ay * bx + az * bw,
                     aw * bw - ax * bx - ay * by - az * bz])


def q_inv(q):
    return np.r_[-q[:3], q[3]]


def q_rot(q, v):
    p = np.r_[v, 0.0]
    return q_mul(q_mul(q, p), q_inv(q))[:3]


def q_between(u, v):
    u = np.asarray(u, float) / np.linalg.norm(u)
    v = np.asarray(v, float) / np.linalg.norm(v)
    d = float(np.dot(u, v))
    if d > 0.999999:
        return np.array([0, 0, 0, 1.0])
    if d < -0.999999:
        ax = np.cross(u, [1, 0, 0])
        if np.linalg.norm(ax) < 1e-6:
            ax = np.cross(u, [0, 1, 0])
        return q_axis(ax, 180)
    c = np.cross(u, v)
    q = np.r_[c, 1 + d]
    return q / np.linalg.norm(q)


def q_euler(x=0.0, y=0.0, z=0.0):
    return q_mul(q_mul(q_axis([0, 0, 1], z), q_axis([0, 1, 0], y)), q_axis([1, 0, 0], x))


def q_mat(q):
    x, y, z, w = q
    return np.array([[1 - 2 * (y * y + z * z), 2 * (x * y - z * w), 2 * (x * z + y * w)],
                     [2 * (x * y + z * w), 1 - 2 * (x * x + z * z), 2 * (y * z - x * w)],
                     [2 * (x * z - y * w), 2 * (y * z + x * w), 1 - 2 * (x * x + y * y)]])


# ---------------- skeleton (rest = the Tripo A-pose) ----------------

J = [  # name, parent, rest position (world)
    ("root", None, (0, 0, 0)),
    ("hips", "root", (0, 0.44, 0)),
    ("spine", "hips", (0, 0.50, 0)),
    ("head", "spine", (0, 0.70, 0.0)),
    ("upper_arm.L", "spine", (0.21, 0.62, 0)),
    ("forearm.L", "upper_arm.L", (0.31, 0.47, 0)),
    ("hand.L", "forearm.L", (0.37, 0.34, 0)),
    ("upper_arm.R", "spine", (-0.21, 0.62, 0)),
    ("forearm.R", "upper_arm.R", (-0.31, 0.47, 0)),
    ("hand.R", "forearm.R", (-0.37, 0.34, 0)),
    ("thigh.L", "hips", (0.10, 0.43, 0)),
    ("shin.L", "thigh.L", (0.12, 0.24, 0)),
    ("foot.L", "shin.L", (0.13, 0.08, 0)),
    ("thigh.R", "hips", (-0.10, 0.43, 0)),
    ("shin.R", "thigh.R", (-0.12, 0.24, 0)),
    ("foot.R", "shin.R", (-0.13, 0.08, 0)),
    ("rifle", "spine", (-0.07, 0.45, 0.10)),
]
NAMES = [j[0] for j in J]
IDX = {n: i for i, n in enumerate(NAMES)}
PARENT = [IDX[p] if p else -1 for _, p, _ in J]
REST = np.array([p for _, _, p in J], float)
TIP = {  # bone end points, for weights
    "hips": (0, 0.50, 0), "spine": (0, 0.70, 0), "head": (0, 1.0, 0),
    "upper_arm.L": (0.31, 0.47, 0), "forearm.L": (0.37, 0.34, 0), "hand.L": (0.43, 0.18, 0),
    "thigh.L": (0.12, 0.24, 0), "shin.L": (0.13, 0.08, 0), "foot.L": (0.13, 0.0, 0.06),
}
for k in list(TIP):
    if k.endswith(".L"):
        x, y, z = TIP[k]
        TIP[k[:-2] + ".R"] = (-x, y, z)


def _seg_dist(P, a, b):
    a = np.asarray(a, float)
    b = np.asarray(b, float)
    ab = b - a
    t = np.clip(((P - a) @ ab) / max(ab @ ab, 1e-9), 0, 1)
    return np.linalg.norm(P - (a + t[:, None] * ab), axis=1)


def weights(P):
    """Up to 4 bone weights per vertex, by distance to bone segments, gated by body region."""
    x, y = P[:, 0], P[:, 1]
    ax = np.abs(x)
    D = np.full((len(P), len(NAMES)), 1e9)
    for name, tip in TIP.items():
        d = _seg_dist(P, REST[IDX[name]], tip)
        if name.endswith(".L"):
            d = np.where(x > -0.02, d, 1e9)
        if name.endswith(".R"):
            d = np.where(x < 0.02, d, 1e9)
        if name.startswith(("thigh", "shin", "foot")):
            d = np.where((y < 0.47) & (ax < 0.27), d, 1e9)
        if name.startswith(("upper_arm", "forearm", "hand")):
            d = np.where((ax > 0.17) & (y > 0.14), d, 1e9)
        if name == "head":
            d = np.where(y > 0.66, d, 1e9)
        D[:, IDX[name]] = d
    s = 0.03
    W = np.exp(-((D - D.min(1, keepdims=True)) / s) ** 2)
    top = np.argsort(-W, axis=1)[:, :4]
    Wt = np.take_along_axis(W, top, 1)
    Wt /= Wt.sum(1, keepdims=True)
    return top.astype(np.uint16), Wt.astype(np.float32)


# ---------------- poses ----------------

def ik_arm(side, hand_target, pole=(0, -1, -0.3)):
    """Rotations for upper arm and forearm (in the rest frame) that put the wrist at hand_target."""
    s = REST[IDX["upper_arm." + side]]
    e0 = REST[IDX["forearm." + side]]
    w0 = REST[IDX["hand." + side]]
    l1 = np.linalg.norm(e0 - s)
    l2 = np.linalg.norm(w0 - e0)
    t = np.asarray(hand_target, float) - s
    d = min(np.linalg.norm(t), (l1 + l2) * 0.999)
    tn = t / np.linalg.norm(t)
    pole = np.asarray(pole, float)
    if side == "R":
        pole = pole * np.array([-1, 1, 1])
    pole = np.asarray(pole) + np.array([0.6 if side == "L" else -0.6, 0, 0])
    pn = pole - tn * (pole @ tn)
    pn /= np.linalg.norm(pn)
    a = math.acos(np.clip((l1 * l1 + d * d - l2 * l2) / (2 * l1 * d), -1, 1))
    elbow = s + l1 * (tn * math.cos(a) + pn * math.sin(a))
    wrist = s + tn * d
    q1 = q_between(e0 - s, elbow - s)
    fore_rest = q_rot(q1, w0 - e0)
    q2w = q_between(fore_rest, wrist - elbow)
    # local rotation of the forearm in its parent's (rotated) frame
    q2 = q_mul(q_mul(q_inv(q1), q2w), q1)
    return {"upper_arm." + side: q1, "forearm." + side: q2}


def hold(rifle_back=0.0, left_hand=None, rifle_q=None):
    """Both hands on the rifle (targets in spine space at rest)."""
    p = {}
    grip = REST[IDX["rifle"]] + np.array([0.0, -0.01, -0.02 - rifle_back])
    fore = REST[IDX["rifle"]] + np.array([0.02, 0.02, 0.15 - rifle_back]) if left_hand is None else np.asarray(left_hand)
    p.update(ik_arm("R", grip))
    p.update(ik_arm("L", fore))
    p["hand.R"] = q_euler(x=-30)
    p["hand.L"] = q_euler(x=-30)
    if rifle_q is not None:
        p["rifle"] = rifle_q
    return p


def merge(*ds):
    out = {}
    for d in ds:
        out.update(d)
    return out


def gait(length, swing, knee, lean, bob, crouch=0.0, n=8):
    keys = []
    for i in range(n + 1):
        ph = i / n * 2 * math.pi
        s = math.sin(ph)
        c = math.cos(ph)
        p = hold()
        # negative X swings a leg forward; positive X bends the knee back
        p["thigh.L"] = q_euler(x=-swing * s - crouch * 55)
        p["thigh.R"] = q_euler(x=swing * s - crouch * 55)
        # the knee bends while that leg swings forward (recovery), the standing leg stays straight
        p["shin.L"] = q_euler(x=knee * max(0.0, c) + crouch * 80 + 4)
        p["shin.R"] = q_euler(x=knee * max(0.0, -c) + crouch * 80 + 4)
        p["foot.L"] = q_euler(x=-crouch * 25)
        p["foot.R"] = q_euler(x=-crouch * 25)
        p["spine"] = q_euler(x=lean + crouch * 15, y=4 * s)
        p["hips"] = q_euler(y=-6 * s, z=2 * c)
        p["head"] = q_euler(x=-lean * 0.6 - crouch * 10)
        t = (0, -abs(s) * bob - crouch * 0.13 + bob * 0.5, 0)  # lowest at foot contact
        keys.append((i / n * length, p, t))
    return keys


LIBRARY = __file__.rsplit("/", 1)[0] + "/src/anim/AnimationLibrary_Godot_Standard.glb"
RECORDED = {  # ours: the CC0 Quaternius clip whose legs, hips, spine and head we use
    "idle": "Idle_Loop", "walk": "Walk_Loop", "run": "Jog_Fwd_Loop", "crouch_walk": "Crouch_Fwd_Loop",
}


def anims():
    A = {}
    base = hold()
    A["idle"] = [(0.0, merge(base, {"spine": q_euler(x=0)}), (0, 0, 0)),
                 (1.0, merge(base, {"spine": q_euler(x=3), "head": q_euler(x=-2, y=6)}), (0, -0.006, 0)),
                 (2.0, merge(base, {"spine": q_euler(x=0)}), (0, 0, 0))]
    A["walk"] = gait(0.9, 24, 40, 5, 0.02)
    A["run"] = gait(0.56, 36, 75, 11, 0.035)
    A["crouch_walk"] = gait(1.1, 16, 24, 10, 0.012, crouch=1.0)
    kick = hold(rifle_back=0.03)
    A["shoot"] = [(0.0, base, (0, 0, 0)),
                  (0.05, merge(kick, {"spine": q_euler(x=-5), "head": q_euler(x=-3)}), (0, 0, -0.01)),
                  (0.22, base, (0, 0, 0))]
    belt = (0.12, 0.42, 0.10)
    tilt = q_euler(z=-35, x=10)
    A["reload"] = [(0.0, base, (0, 0, 0)),
                   (0.25, hold(rifle_q=tilt, left_hand=REST[IDX["rifle"]] + (0.0, -0.06, 0.02)), (0, 0, 0)),
                   (0.6, hold(rifle_q=tilt, left_hand=belt), (0, 0, 0)),
                   (0.95, hold(rifle_q=tilt, left_hand=REST[IDX["rifle"]] + (0.0, -0.06, 0.02)), (0, 0, 0)),
                   (1.2, hold(rifle_q=q_euler(z=-10)), (0, 0, 0)),
                   (1.45, base, (0, 0, 0))]
    try:
        import retarget
        lib = retarget.Library(LIBRARY)
        for ours, theirs in RECORDED.items():
            A[ours] = retarget.clip(lib, theirs, sys.modules[__name__], hold=base)
    except FileNotFoundError:
        pass  # scripted motion stays
    return A


def pose_globals(p, t=(0, 0, 0)):
    """World 4x4 per joint for pose p (local rotations) and hips offset t."""
    G = []
    for i, n in enumerate(NAMES):
        L = np.eye(4)
        L[:3, :3] = q_mat(p.get(n, np.array([0, 0, 0, 1.0])))
        off = REST[i] - (REST[PARENT[i]] if PARENT[i] >= 0 else 0)
        if n == "hips":
            off = off + np.asarray(t)
        L[:3, 3] = off
        G.append(L if PARENT[i] < 0 else G[PARENT[i]] @ L)
    return G


def skin(P, JI, W, G):
    out = np.zeros_like(P)
    for k in range(4):
        M = np.stack([G[j] for j in range(len(NAMES))])
        M[:, :3, 3] -= np.einsum("jab,jb->ja", M[:, :3, :3], REST)  # times inverse bind
        Mv = M[JI[:, k]]
        out += W[:, k:k + 1] * (np.einsum("vab,vb->va", Mv[:, :3, :3], P) + Mv[:, :3, 3])
    return out


# ---------------- rifle placement (in the rifle joint) ----------------

RIFLE_SCALE = 0.5
# rifle v002 (model maker, 2 Dec 2026): grip at the mesh origin; this offset keeps the
# held position of v001 (whose numbers were (0, -0.124, 0.10)).
RIFLE_T = (0.0, -0.010, -0.020)
MUZZLE = (0.0, 0.03, 0.36)


# ---------------- glb out ----------------

class Glb:
    def __init__(self):
        self.bin = bytearray()
        self.j = {"asset": {"version": "2.0", "generator": "King of Kings rig script"},
                  "buffers": [], "bufferViews": [], "accessors": [], "meshes": [],
                  "materials": [], "nodes": [], "skins": [], "animations": [], "scenes": [], "scene": 0}

    def acc(self, arr, ctype, typ, target=None, minmax=False):
        arr = np.ascontiguousarray(arr)
        while len(self.bin) % 4:
            self.bin += b"\0"
        bv = {"buffer": 0, "byteOffset": len(self.bin), "byteLength": arr.nbytes}
        if target:
            bv["target"] = target
        self.bin += arr.tobytes()
        self.j["bufferViews"].append(bv)
        a = {"bufferView": len(self.j["bufferViews"]) - 1, "componentType": ctype,
             "count": int(arr.shape[0]), "type": typ}
        if minmax:
            a["min"] = arr.min(0).tolist() if arr.ndim > 1 else [float(arr.min())]
            a["max"] = arr.max(0).tolist() if arr.ndim > 1 else [float(arr.max())]
        self.j["accessors"].append(a)
        return len(self.j["accessors"]) - 1

    def material(self, name, rgb):
        lin = [((c / 12.92) if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4) for c in rgb]
        self.j["materials"].append({"name": name, "pbrMetallicRoughness": {
            "baseColorFactor": lin + [1.0], "metallicFactor": 0.0, "roughnessFactor": 0.8}})
        return len(self.j["materials"]) - 1

    def mesh(self, name, V, N, F, R, mats, JI=None, W=None):
        # unweld: every face its own corners, so each face keeps its own colour
        Vu = V[F].reshape(-1, 3).astype(np.float32)
        Nu = N[F].reshape(-1, 3).astype(np.float32)
        attrs = {"POSITION": self.acc(Vu, 5126, "VEC3", 34962, True),
                 "NORMAL": self.acc(Nu, 5126, "VEC3", 34962)}
        if JI is not None:
            attrs["JOINTS_0"] = self.acc(JI[F].reshape(-1, 4), 5123, "VEC4", 34962)
            attrs["WEIGHTS_0"] = self.acc(W[F].reshape(-1, 4), 5126, "VEC4", 34962)
        prims = []
        for reg in sorted(set(R)):
            faces = np.nonzero(R == reg)[0]
            idx = (faces[:, None] * 3 + np.arange(3)).reshape(-1).astype(np.uint32)
            prims.append({"attributes": attrs, "indices": self.acc(idx, 5125, "SCALAR", 34963),
                          "material": mats[reg]})
        self.j["meshes"].append({"name": name, "primitives": prims})
        return len(self.j["meshes"]) - 1

    def painted_mesh(self, name, V, N, F, JI, W, mat):
        """Welded mesh whose UVs carry the rest position: UV = (x, y), UV2 = (z, normal z).
        The game paints it per pixel (assets/units/<kind>_paint.gdshader), so edges are clean."""
        attrs = {"POSITION": self.acc(V.astype(np.float32), 5126, "VEC3", 34962, True),
                 "NORMAL": self.acc(N.astype(np.float32), 5126, "VEC3", 34962),
                 "TEXCOORD_0": self.acc(V[:, :2].astype(np.float32), 5126, "VEC2", 34962),
                 "TEXCOORD_1": self.acc(np.c_[V[:, 2], N[:, 2]].astype(np.float32), 5126, "VEC2", 34962),
                 "JOINTS_0": self.acc(JI, 5123, "VEC4", 34962),
                 "WEIGHTS_0": self.acc(W, 5126, "VEC4", 34962)}
        idx = F.reshape(-1).astype(np.uint32)
        self.j["meshes"].append({"name": name, "primitives": [
            {"attributes": attrs, "indices": self.acc(idx, 5125, "SCALAR", 34963), "material": mat}]})
        return len(self.j["meshes"]) - 1

    def texture(self, png):
        import io
        buf = io.BytesIO()
        png.save(buf, "PNG")
        data = np.frombuffer(buf.getvalue(), np.uint8)
        while len(self.bin) % 4:
            self.bin += b"\0"
        self.j["bufferViews"].append({"buffer": 0, "byteOffset": len(self.bin), "byteLength": len(data)})
        self.bin += data.tobytes()
        self.j.setdefault("images", []).append({"bufferView": len(self.j["bufferViews"]) - 1, "mimeType": "image/png"})
        self.j.setdefault("samplers", []).append({"magFilter": 9729, "minFilter": 9987})
        self.j.setdefault("textures", []).append({"source": len(self.j["images"]) - 1, "sampler": len(self.j["samplers"]) - 1})
        return len(self.j["textures"]) - 1

    def textured_material(self, name, tex):
        self.j["materials"].append({"name": name, "pbrMetallicRoughness": {
            "baseColorTexture": {"index": tex}, "metallicFactor": 0.0, "roughnessFactor": 0.85}})
        return len(self.j["materials"]) - 1

    def textured_mesh(self, name, V, N, F, uv, mat, JI=None, W=None):
        """Unwelded mesh (each face its own corners) with atlas UVs (pixels / TEX)."""
        attrs = {"POSITION": self.acc(V[F].reshape(-1, 3).astype(np.float32), 5126, "VEC3", 34962, True),
                 "NORMAL": self.acc(N[F].reshape(-1, 3).astype(np.float32), 5126, "VEC3", 34962),
                 "TEXCOORD_0": self.acc((uv.reshape(-1, 2) / baker.TEX).astype(np.float32), 5126, "VEC2", 34962)}
        if JI is not None:
            attrs["JOINTS_0"] = self.acc(JI[F].reshape(-1, 4), 5123, "VEC4", 34962)
            attrs["WEIGHTS_0"] = self.acc(W[F].reshape(-1, 4), 5126, "VEC4", 34962)
        idx = np.arange(len(F) * 3, dtype=np.uint32)
        self.j["meshes"].append({"name": name, "primitives": [
            {"attributes": attrs, "indices": self.acc(idx, 5125, "SCALAR", 34963), "material": mat}]})
        return len(self.j["meshes"]) - 1

    def node(self, **kw):
        self.j["nodes"].append(kw)
        return len(self.j["nodes"]) - 1

    def write(self, path):
        self.j["buffers"] = [{"byteLength": len(self.bin)}]
        js = json.dumps(self.j, separators=(",", ":")).encode()
        while len(js) % 4:
            js += b" "
        while len(self.bin) % 4:
            self.bin += b"\0"
        total = 12 + 8 + len(js) + 8 + len(self.bin)
        with open(path, "wb") as f:
            f.write(struct.pack("<4sII", b"glTF", 2, total))
            f.write(struct.pack("<I4s", len(js), b"JSON") + js)
            f.write(struct.pack("<I4s", len(self.bin), b"BIN\0") + bytes(self.bin))


def build(body_path, rifle_path, out, refs=None):
    """refs: folder holding the owner's turnaround PNGs (rifleman_body_<view>.png and
    rifle/rifleman_rifle_<view>.png). The model is painted from them into a texture."""
    V, N, F = load(body_path)
    RV, RN, RF = load(rifle_path)
    JI, W = weights(V)
    g = Glb()
    body_views = {k: "%s/rifleman_body_%s.png" % (refs, k) for k in ("front", "back", "left", "right")}
    uv, png = baker.bake(V, N, F, project.Projector(body_views, V, F).color_at)
    body_mesh = g.textured_mesh("rifleman", V, N, F, uv, g.textured_material("body", g.texture(png)), JI, W)
    rifle_views = {k: "%s/rifle_v002/rifleman_rifle_%s.png" % (refs, k) for k in ("front", "back", "left", "right")}
    ruv, rpng = baker.bake(RV, RN, RF, project.Projector(rifle_views, RV, RF).color_at)
    rifle_mesh = g.textured_mesh("rifleman_rifle", RV, RN, RF, ruv, g.textured_material("rifle", g.texture(rpng)))
    # joints: nodes 0.. in J order
    for i, (n, p, pos) in enumerate(J):
        off = REST[i] - (REST[PARENT[i]] if PARENT[i] >= 0 else 0)
        g.node(name=n.replace(".", "_"), translation=off.tolist())
    for i in range(len(J)):
        kids = [k for k in range(len(J)) if PARENT[k] == i]
        if kids:
            g.j["nodes"][i]["children"] = kids
    rifle_node = g.node(name="Weapon", mesh=rifle_mesh, translation=list(RIFLE_T), scale=[RIFLE_SCALE] * 3)
    muzzle = g.node(name="Muzzle", translation=list(MUZZLE))
    g.j["nodes"][IDX["rifle"]]["children"] = [rifle_node, muzzle]
    ibm = np.stack([np.eye(4) for _ in J])
    ibm[:, :3, 3] = -REST
    ibm_acc = g.acc(ibm.transpose(0, 2, 1).reshape(-1, 16).astype(np.float32), 5126, "MAT4")
    g.j["skins"].append({"joints": list(range(len(J))), "inverseBindMatrices": ibm_acc, "skeleton": 0})
    body_node = g.node(name="RiflemanBody", mesh=body_mesh, skin=0)
    top = g.node(name="Rifleman", children=[0, body_node])
    g.j["scenes"].append({"nodes": [top]})
    # animations
    for name, keys in anims().items():
        times = np.array([k[0] for k in keys], np.float32)
        tin = g.acc(times, 5126, "SCALAR", minmax=True)
        samplers, channels = [], []
        for jn in NAMES:
            qs = np.array([k[1].get(jn, np.array([0, 0, 0, 1.0])) for k in keys], np.float32)
            for a in range(1, len(qs)):  # keep the shortest path
                if np.dot(qs[a], qs[a - 1]) < 0:
                    qs[a] = -qs[a]
            samplers.append({"input": tin, "output": g.acc(qs, 5126, "VEC4"), "interpolation": "LINEAR"})
            channels.append({"sampler": len(samplers) - 1, "target": {"node": IDX[jn], "path": "rotation"}})
        hp = np.array([REST[IDX["hips"]] + np.asarray(k[2]) for k in keys], np.float32)
        samplers.append({"input": tin, "output": g.acc(hp, 5126, "VEC3"), "interpolation": "LINEAR"})
        channels.append({"sampler": len(samplers) - 1, "target": {"node": IDX["hips"], "path": "translation"}})
        g.j["animations"].append({"name": name, "samplers": samplers, "channels": channels})
    g.write(out)
    return V, F, JI, W


if __name__ == "__main__":
    build(sys.argv[1], sys.argv[2], sys.argv[3], sys.argv[4])
    print("WROTE", sys.argv[3])
