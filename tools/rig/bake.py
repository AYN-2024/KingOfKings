"""Bakes the rifleman's paint into a real texture with its own UV layout, and writes:
  - a textured OBJ + MTL + PNG zipped for Mixamo upload (A-pose, no rifle, Y up, front +Z)
  - the texture and UVs that build_rifleman.py puts in the game model.
UV layout: every pair of triangles gets its own square in a 2048 atlas (no seams to hide
because each triangle is painted from its own rest-pose position). Colours: paint.color_at.
"""
import io
import sys
import zipfile

import numpy as np
from PIL import Image

sys.path.insert(0, __file__.rsplit("/", 1)[0])
import paint  # noqa: E402

TEX = 2048
CELL = 42
PAD = 2


def atlas(F):
    """Per face corner UVs in pixels (top-left origin), and the cell of each face."""
    nf = len(F)
    cols = TEX // CELL
    pair = np.arange(nf) // 2
    cx = (pair % cols) * CELL + PAD
    cy = (pair // cols) * CELL + PAD
    assert (pair.max() // cols + 1) * CELL <= TEX, "atlas too small"
    S = CELL - 2 * PAD
    upper = (np.arange(nf) % 2) == 0
    # triangle A corners (0,0),(1,0),(0,1); triangle B corners (1,1),(0,1),(1,0)
    ca = np.array([[0, 0], [1, 0], [0, 1]], float)
    cb = np.array([[1, 1], [0, 1], [1, 0]], float)
    corners = np.where(upper[:, None, None], ca[None], cb[None]) * S
    uv = corners + np.stack([cx, cy], 1)[:, None, :]
    return uv, cx, cy, upper, S


def bake(V, N, F, color_at=None):
    color_at = color_at or paint.color_at
    uv, cx, cy, upper, S = atlas(F)
    img = np.zeros((TEX, TEX, 3), np.float32)
    # texel template over the whole cell (padding included, clamped)
    g = (np.arange(CELL) - PAD + 0.5) / S
    U, Vv = np.meshgrid(g, g)  # U along x, Vv along y
    U = np.clip(U, 0, 1)
    Vv = np.clip(Vv, 0, 1)
    inA = (U + Vv) <= 1.0
    for half in (True, False):
        faces = np.nonzero(upper == half)[0]
        if half:
            m = inA
            b = np.stack([1 - U - Vv, U, Vv], -1)
        else:
            m = ~inA
            b = np.stack([U + Vv - 1, 1 - U, 1 - Vv], -1)
        b = np.clip(b, 0, 1)
        b = b / b.sum(-1, keepdims=True)
        bm = b[m]  # (K, 3)
        ys, xs = np.nonzero(m)
        for chunk in np.array_split(faces, max(1, len(faces) // 400)):
            P = np.einsum("kc,fcd->fkd", bm, V[F[chunk]])
            Nn = np.einsum("kc,fcd->fkd", bm, N[F[chunk]])
            col = color_at(P.reshape(-1, 3), Nn.reshape(-1, 3)).reshape(len(chunk), -1, 3)
            for i, f in enumerate(chunk):
                img[cy[f] - PAD + ys, cx[f] - PAD + xs] = col[i]
    # pair cells: when a cell has only one triangle (odd count), B half stays black but unused
    return uv, Image.fromarray((np.clip(img, 0, 1) * 255).astype(np.uint8))


def mixamo_zip(V, N, F, uv, png, out, height=1.8):
    k = height / (V[:, 1].max() - V[:, 1].min())
    P = V * k
    lines = ["# King of Kings rifleman for Mixamo: A-pose, Y up, front +Z, metres", "mtllib rifleman.mtl", "o rifleman"]
    lines += ["v %.6f %.6f %.6f" % tuple(p) for p in P]
    lines += ["vn %.6f %.6f %.6f" % tuple(n) for n in N]
    t = uv.reshape(-1, 2) / TEX
    lines += ["vt %.6f %.6f" % (a, 1 - b) for a, b in t]
    lines.append("usemtl body")
    for fi, (a, b, c) in enumerate(F):
        ta, tb, tc = fi * 3 + 1, fi * 3 + 2, fi * 3 + 3
        lines.append("f %d/%d/%d %d/%d/%d %d/%d/%d" % (a + 1, ta, a + 1, b + 1, tb, b + 1, c + 1, tc, c + 1))
    mtl = "newmtl body\nKd 1 1 1\nmap_Kd rifleman.png\n"
    buf = io.BytesIO()
    png.save(buf, "PNG")
    with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED) as z:
        z.writestr("rifleman.obj", "\n".join(lines) + "\n")
        z.writestr("rifleman.mtl", mtl)
        z.writestr("rifleman.png", buf.getvalue())
