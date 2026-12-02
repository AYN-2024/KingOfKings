# Dropping in the owner's models

Direction: the owner's "King of Kings unit design" sheet (2 Dec 2026). Chunky, textured low-poly models, blue with yellow accents, a dirt-and-grass ground, dashed glowing selection rings.

Put each GLB in `assets/units/` with the unit kind's name from `data/units.json`:

| File | Notes |
|---|---|
| `rifleman.glb` | A-pose, rigged; animations named idle, walk, run, crouch_walk, shoot, reload when available |
| `missile_soldier.glb` | same as rifleman |
| `tank_hull.glb` + `tank_turret.glb` | hull without turret, turret alone, exported in the same space; `tank.glb` also works (turret won't turn) |
| `helicopter.glb` | no main blades (code spins them) |
| `humvee.glb`, `long_range_tank.glb`, `drone.glb`, `sniper.glb`, `base.glb` | later batches |

Rules the game applies by itself:
- Any export scale works: the model is fitted so its footprint is the unit sheet size (`size_pt`).
- Forward is -Z in Godot (Blender: +Y). If a model faces the wrong way, say so and it gets a fixed turn.
- Paint the player's colour in blue. The enemy gets the same model with the blue turned red by a shader. Yellow and other colours stay.
- A kind with no file keeps the code-made placeholder.
