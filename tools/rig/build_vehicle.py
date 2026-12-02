"""Paints an unrigged vehicle part (the model maker's shape-only GLB) from its own
four-side + overhead pictures and writes a textured GLB for the game.
Keeps the part's empty marker nodes (for example the hull's TurretSocket) so the game
can put the next part exactly where the model maker placed it.

usage: build_vehicle.py part.glb views_prefix out.glb
  views_prefix: path prefix of the PNGs, e.g. .../tank/v001/tank_hull  ->  tank_hull_front.png,
  tank_hull_left.png, tank_hull_back.png, tank_hull_right.png, tank_hull_top.png (the ones present)
"""
import json
import os
import struct
import sys

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import bake as baker  # noqa: E402
import project  # noqa: E402
from build_rifleman import Glb, load  # noqa: E402


def markers(p):
    b = open(p, "rb").read()
    cl = struct.unpack("<I", b[12:16])[0]
    j = json.loads(b[20:20 + cl])
    return [n for n in j["nodes"] if "mesh" not in n and "children" not in n]


def main(part, prefix, out):
    V, N, F = load(part)
    views = {k: "%s_%s.png" % (prefix, k) for k in ("front", "back", "left", "right", "top")
             if os.path.exists("%s_%s.png" % (prefix, k))}
    uv, png = baker.bake(V, N, F, project.Projector(views, V, F).color_at)
    g = Glb()
    name = os.path.splitext(os.path.basename(out))[0]
    mesh = g.textured_mesh(name, V, N, F, uv, g.textured_material(name, g.texture(png)))
    kids = [g.node(name="Mesh", mesh=mesh)]
    for m in markers(part):
        kw = {k: v for k, v in m.items() if k in ("name", "translation", "rotation", "scale")}
        kids.append(g.node(**kw))
    top = g.node(name=name, children=kids)
    g.j["scenes"].append({"nodes": [top]})
    g.write(out)
    print("WROTE", out, "views", sorted(views), "tris", len(F))


if __name__ == "__main__":
    main(*sys.argv[1:4])
