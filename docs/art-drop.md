# Dropping in the owner's models

Direction: the owner's "King of Kings unit design" sheet (2 Dec 2026). Chunky, textured low-poly models, blue with yellow accents, a dirt-and-grass ground, dashed glowing selection rings.

Put each GLB in `assets/units/` with the unit kind's name from `data/units.json`:

File names agreed with the art brief (/mnt/project-files/art/king-of-kings-art-brief.md, 2 Dec 2026):

| File | Notes |
|---|---|
| `rifleman.glb` + `rifleman_rifle.glb` | soldier empty-handed in A-pose, rigged; the rifle goes into the right hand bone. Animations named idle, walk, run, crouch_walk, shoot, reload when available |
| `missile_soldier.glb` + `missile_soldier_launcher.glb` | same as rifleman |
| `tank_hull.glb` + `tank_turret.glb` | hull without turret, turret alone, exported in the same space; the turret turns |
| `long_range_tank_hull.glb` + `long_range_tank_turret.glb` | same as tank |
| `humvee_body.glb` + `humvee_gun.glb` | same idea; the gun turns |
| `helicopter.glb`, `drone.glb` | no main blades or propellers (code spins them) |
| `sniper.glb`, `base.glb`, `gold_mine.glb` | mine and base carry a team-blue flag or roof so the owner shows |

Laptop drop folder suggested by the brief: Documents\KingOfKings-art\ (gpt\..., glb\).

Rules the game applies by itself:
- Any export scale works: the model is fitted so its footprint is the unit sheet size (`size_pt`).
- Forward is -Z in Godot (Blender: +Y). If a model faces the wrong way, say so and it gets a fixed turn.
- Paint the player's colour in blue, and use blue only for team paint (yellow lights, no blue glass, no red on units). The enemy gets the same model with the blue turned red by a shader; a mine nobody holds shows grey.
- A kind with no file keeps the code-made placeholder.

## First drop (2 Dec 2026)

- `kok-rifleman-001.glb` -> `assets/units/rifleman.glb`, `kok-rifleman-rifle-001.glb` -> `assets/units/rifleman_rifle.glb`.
- Both are Tripo exports with shape only: no texture, no colours, no UVs, no rig, no animations
  (about 4.6k and 4.2k triangles, front at +Z). The game turns them to face forward,
  paints the body team blue and the rifle dark, and holds the rifle at the chest.
  Walking is code motion (bob, sway, lean, kick on fire) until a rigged export arrives.
- Wanted next from Tripo: the same model exported WITH its texture, and rigged with
  idle / walk / run / shoot if the plan allows.
- Owner (2 Dec 2026): no Tripo texture (they don't like it) and no auto-rig on their plan, so we
  paint and rig. `tools/rig/build_rifleman.py` (pure Python + numpy) builds `assets/units/rifleman.glb`
  from the two source files in `tools/rig/src/`: colours by body region after the design sheet
  (`tools/rig/paint.py`), a 17-bone skeleton, the rifle held in both hands on a rifle bone, and
  animations idle, walk, run, crouch_walk, shoot, reload. The goggles are fused to the face in the
  Tripo mesh (one closed piece), so they are painted, not separate.
- Update (2 Dec 2026, later): the rifleman is now painted FROM THE OWNER'S FOUR TURNAROUND PNGs
  (`tools/rig/project.py` projects front/left/back/right onto the mesh with a depth test, baked
  into a 2048 texture with its own UV layout by `tools/rig/bake.py`). Motion for idle, walk, run
  and crouch walk is recorded human motion from the CC0 Quaternius Universal Animation Library
  (`tools/rig/retarget.py`; licence in `tools/rig/src/anim/License.txt`), with the arms kept on the
  rifle. Shoot and reload are still our own keys.
