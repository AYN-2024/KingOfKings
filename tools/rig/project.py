"""Paints a mesh from the owner's four turnaround pictures (front, left, back, right):
each point takes its colour from the views that see it best (by surface direction), with a
depth test so a view only paints what it can actually see. Model space: glTF, Y up, front +Z.
View conventions (the art brief): LEFT = nose to the viewer's left (camera at +X),
RIGHT = nose to the viewer's right (camera at -X), BACK = camera at -Z."""
import numpy as np
from PIL import Image

# view: (camera direction it looks FROM, image-x axis, image-up axis, in model space)
_UP = np.array([0, 1.0, 0])
VIEWS = {
    "front": (np.array([0, 0, 1.0]), np.array([1.0, 0, 0]), _UP),
    "back": (np.array([0, 0, -1.0]), np.array([-1.0, 0, 0]), _UP),
    "left": (np.array([1.0, 0, 0]), np.array([0, 0, -1.0]), _UP),
    "right": (np.array([-1.0, 0, 0]), np.array([0, 0, 1.0]), _UP),
    # overhead (vehicle roofs): camera above, nose (+Z) at the top of the picture
    "top": (np.array([0, 1.0, 0]), np.array([-1.0, 0, 0]), np.array([0, 0, 1.0])),
}
DEPTH_RES = 512


def _bbox(img):
    a = np.asarray(img.convert("RGB")).astype(np.int32)
    fg = (a.min(2) < 235)
    ys, xs = np.nonzero(fg)
    return xs.min(), xs.max(), ys.min(), ys.max(), a, fg


class View:
    def __init__(self, name, path, V, F):
        self.cam, self.ax, self.up = VIEWS[name]
        x0, x1, y0, y1, self.img, self.fg = _bbox(Image.open(path))
        self.H, self.W = self.img.shape[:2]
        # model -> image: height fits the figure's height; centred on the figure's centre
        s = V @ self.ax
        u = V @ self.up
        self.k = (y1 - y0) / (u.max() - u.min())
        self.cx = (x0 + x1) / 2 - self.k * (s.min() + s.max()) / 2
        self.cy = y1 + self.k * u.min()
        self._depth(V, F)

    def to_img(self, P):
        s = P @ self.ax
        return self.cx + self.k * s, self.cy - self.k * (P @ self.up)

    def depth_of(self, P):
        return P @ self.cam  # bigger = closer to the camera

    def _depth(self, V, F):
        r = DEPTH_RES / max(self.W, self.H)
        x, y = self.to_img(V)
        x, y = x * r, y * r
        d = self.depth_of(V)
        D = np.full((DEPTH_RES, DEPTH_RES), -1e9)
        for a, b, c in F:
            xs, ys = x[[a, b, c]], y[[a, b, c]]
            mnx, mxx = int(max(0, np.floor(xs.min()))), int(min(DEPTH_RES - 1, np.ceil(xs.max())))
            mny, mxy = int(max(0, np.floor(ys.min()))), int(min(DEPTH_RES - 1, np.ceil(ys.max())))
            if mnx > mxx or mny > mxy:
                continue
            gx, gy = np.meshgrid(np.arange(mnx, mxx + 1) + 0.5, np.arange(mny, mxy + 1) + 0.5)
            den = (ys[1] - ys[2]) * (xs[0] - xs[2]) + (xs[2] - xs[1]) * (ys[0] - ys[2])
            if abs(den) < 1e-12:
                continue
            l1 = ((ys[1] - ys[2]) * (gx - xs[2]) + (xs[2] - xs[1]) * (gy - ys[2])) / den
            l2 = ((ys[2] - ys[0]) * (gx - xs[2]) + (xs[0] - xs[2]) * (gy - ys[2])) / den
            l3 = 1 - l1 - l2
            inside = (l1 >= -1e-6) & (l2 >= -1e-6) & (l3 >= -1e-6)
            if not inside.any():
                continue
            z = l1 * d[a] + l2 * d[b] + l3 * d[c]
            sub = D[mny:mxy + 1, mnx:mxx + 1]
            np.maximum(sub, np.where(inside, z, -1e9), out=sub)
        self.D = D
        self.r = r

    def sample(self, P, N):
        """colour (n,3) in 0..1 and weight (n,)"""
        x, y = self.to_img(P)
        xi = np.clip(np.round(x).astype(int), 0, self.W - 1)
        yi = np.clip(np.round(y).astype(int), 0, self.H - 1)
        col = self.img[yi, xi] / 255.0
        facing = np.clip(N @ self.cam, 0, 1)
        w = facing ** 3
        # depth test: only paint what this view sees
        dx = np.clip((x * self.r).astype(int), 0, DEPTH_RES - 1)
        dy = np.clip((y * self.r).astype(int), 0, DEPTH_RES - 1)
        visible = self.depth_of(P) >= self.D[dy, dx] - 0.02
        w = w * visible * self.fg[yi, xi]
        return col, w


class Projector:
    def __init__(self, paths, V, F):
        self.views = [View(n, p, V, F) for n, p in paths.items()]

    def color_at(self, P, N):
        N = N / (np.linalg.norm(N, axis=1, keepdims=True) + 1e-9)
        acc = np.zeros((len(P), 3))
        wsum = np.zeros(len(P))
        for v in self.views:
            c, w = v.sample(P, N)
            acc += c * w[:, None]
            wsum += w
        out = acc / np.maximum(wsum, 1e-6)[:, None]
        # nothing saw it (top of the helmet, under the chin): nearest guess from the front view
        miss = wsum < 1e-4
        if miss.any():
            best = np.zeros(miss.sum())
            for v in self.views:
                c, _ = v.sample(P[miss], N[miss])
                fg = v.fg[np.clip(np.round(v.to_img(P[miss])[1]).astype(int), 0, v.H - 1),
                          np.clip(np.round(v.to_img(P[miss])[0]).astype(int), 0, v.W - 1)]
                take = fg & (best == 0)
                out[np.nonzero(miss)[0][take]] = c[take]
                best[take] = 1
        return out
