"""Paints the owner's untextured Tripo3D rifleman by body region, after their design sheet:
blue helmet with a white chevron, yellow goggles, short beard, blue armour plates over a dark
uniform, khaki pouches and belt, dark boots. Model space: glTF, Y up, height 1, front +Z."""
import numpy as np

COLORS = {
    # name: sRGB as seen on the sheet
    "team": (0.24, 0.44, 0.84),      # the one flat team blue (engine swaps it to red)
    "uniform": (0.22, 0.22, 0.23),
    "khaki": (0.74, 0.64, 0.42),
    "skin": (0.91, 0.72, 0.56),
    "beard": (0.42, 0.28, 0.18),
    "boots": (0.17, 0.13, 0.10),
    "goggles": (0.98, 0.78, 0.22),
    "chevron": (0.96, 0.96, 0.94),
    "glove": (0.30, 0.26, 0.22),
    "metal": (0.22, 0.22, 0.22),
    "accent": (0.98, 0.80, 0.16),
}


def regions(V, F, N):
    """One region name per face."""
    c = V[F].mean(1)
    n = N[F].mean(1)
    n /= np.linalg.norm(n, axis=1)[:, None] + 1e-9
    x, y, z = c[:, 0], c[:, 1], c[:, 2]
    ax = np.abs(x)
    out = np.full(len(F), "uniform", dtype=object)
    # legs and boots
    out[(y < 0.42)] = "uniform"
    knee = (y > 0.2) & (y < 0.3) & (z > 0.04) & (ax < 0.22)
    out[knee] = "team"  # knee pads
    out[y < 0.11] = "boots"
    # belt and pouches
    belt = (y >= 0.40) & (y < 0.48) & (ax < 0.30)
    out[belt] = "khaki"
    # torso armour (front and back plates), khaki side pouches
    torso = (y >= 0.48) & (y < 0.70) & (ax < 0.22)
    out[torso] = "team"
    out[torso & (ax > 0.15) & (np.abs(z) < 0.08)] = "uniform"
    pouch = (y >= 0.48) & (y < 0.56) & (ax < 0.14) & (z > 0.06)
    out[pouch] = "khaki"
    # arms: shoulder pads blue, sleeves dark, hands gloved
    arm = (ax >= 0.22) & (y >= 0.15)
    out[arm] = "uniform"
    out[arm & (y > 0.55)] = "team"
    out[(ax >= 0.30) & (y < 0.36) & (y >= 0.15)] = "glove"
    # head
    head = y >= 0.70
    out[head] = "team"  # helmet
    face = head & (y < 0.86) & (z > 0.02) & (n[:, 2] > 0.25) & (ax < 0.13)
    out[face] = "skin"
    out[face & (y < 0.77)] = "beard"
    out[head & (y >= 0.80) & (y < 0.86) & (z > 0.06) & (ax < 0.12) & (n[:, 2] > 0.3)] = "goggles"
    out[head & (ax >= 0.13) & (y < 0.88) & (y > 0.74)] = "uniform"  # ear muffs
    # white chevron on the helmet front: a V above the goggles
    u = x / 0.12
    vv = (y - 0.885) / 0.06
    chev = head & (z > 0.05) & (n[:, 2] > 0.2) & (np.abs(vv - (np.abs(u) * 0.9 - 0.2)) < 0.28) & (np.abs(u) < 0.8)
    out[chev] = "chevron"
    return out


def rifle_regions(V, F, N):
    c = V[F].mean(1)
    out = np.full(len(F), "metal", dtype=object)
    # yellow details: a band near the muzzle and the magazine base
    out[(c[:, 2] > 0.28) & (c[:, 2] < 0.34)] = "accent"
    return out


# ---- per point colours (texture bake), same design as assets/units/rifleman_paint.gdshader ----
def color_at(P, N):
    x, y, z = P[:, 0], P[:, 1], P[:, 2]
    nz = N[:, 2] / (np.linalg.norm(N, axis=1) + 1e-9)
    ax = np.abs(x)
    C = {k: np.array(v) for k, v in COLORS.items()}
    out = np.tile(C["uniform"], (len(P), 1))

    def put(mask, name):
        out[mask] = C[name]

    put(y < 0.105, "boots")
    belt = (y >= 0.405) & (y < 0.475) & (ax < 0.30)
    put(belt, "khaki")
    torso = (y >= 0.475) & (y < 0.70)
    plate = (ax < 0.165) & (np.abs(z) > 0.035)
    shoulder = (ax > 0.19) & (y > 0.565)
    put(torso & (plate | shoulder), "team")
    put(torso & (y > 0.49) & (y < 0.56) & (z > 0.07) & (ax > 0.03) & (ax < 0.13), "khaki")
    put((ax > 0.215) & (y > 0.14) & (y < 0.565), "uniform")
    put((ax > 0.31) & (y > 0.14) & (y < 0.36), "glove")
    head = y >= 0.70
    put(head, "team")
    front = head & (z > 0.03) & (nz > 0.2) & (ax < 0.135) & (y < 0.865)
    put(front, "skin")
    put(front & (y < 0.775), "beard")
    put(front & (y > 0.80), "goggles")
    put(head & (ax > 0.13) & (y > 0.74) & (y < 0.88), "uniform")
    v = y - (0.885 + ax * 0.55)
    put(head & (z > 0.04) & (nz > 0.15) & (ax < 0.075) & (v > -0.014) & (v < 0.014), "chevron")
    return out
