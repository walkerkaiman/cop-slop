# Cop Slop asset pipeline

## Active 30A buildings

Run `uv run art/gen/coastal.py` from the repository root (CPU; needs fontconfig
and DejaVu Serif Bold). The `30a` manifest entries define the target dimensions,
weights and paths; the builder authors three levels per house and records the
solid occluder cores. Do not decimate the kit or rebuild it via the image lane.

- `coastal.py`: house plans, porch and window assemblies, signed bar and landscaping.
  Street is local -Z. Coordinates are in metres, X to the viewer’s right before
  export. Each house returns its solid core as `(x0,z0,y0,x1,z1,y1)`; for the
  stilt house this starts above the open pilings.
- `coast_mesh.py`: UVs, triangle winding, linear paint colors and ray-baked
  contact shadows. Ship the three adjacent `coast_*.png` maps with every GLB;
  `coast_maps.py` controls texture repeats and surface response. The import
  sidecars run `art/coast_import.gd` to enable vertex tint and anisotropy.
- `tools/Godot* --headless --path . --import`, then `tools/Godot* --headless
  --path . -s res://art/probes/check_coast.gd`. For the five camera views per
  building, set `BLDG_SHOT_DIR` to an existing directory and run the same binary
  without `--headless` using `-s res://art/probes/coast.gd`. Optional `COAST_TIER`
  selects `far` or `far2`. Use `COPSLOP_QUIET=1` for all probes.

## Other assets

The asset list is `gen/assets.json` (derived from design-v1 decisions 8/10/12 and
build step 8). Output lands in `assets/models/` with `manifest.json`; preview of
everything: `gen/contact_sheet.jpg`.

Local tools make the start, Blender scripts refine it:

| step | command | what |
|---|---|---|
| concept + mesh | `bash gen/payload.sh --stage all` | Krea2 concept, rembg cutout, Hunyuan3D mesh (ComfyUI farm, GPU) |
| game LOD | `blender/run.sh prep_lod.py gen/out` | voxel-manifold, smooth, decimate to the `faces` budget |
| paint | `bash gen/payload.sh --stage paint` | Hunyuan3D-Paint on the LOD (one free GPU, ~21 GB, ~1 min each) |
| refine | `blender/run.sh refine.py gen/out ../assets/models` | normal-map bake from the raw mesh, face -Z, real metres, ground origin; vehicles segmented into parts (`blender/cs_parts.py`); pawns leave as `rig_input.glb` |
| rig | `bash gen/payload.sh --stage rig` | UniRig on the pawns (one free GPU, ~45 s each): joint positions + skin weights |
| free clips | `bash gen/fetch_ual.sh` | Quaternius Universal Animation Library 1 + 2, Standard editions (CC0), into `gen/out/ual/` |
| animate | `blender/run.sh animate.py gen/out ../assets/models` | pawns onto the library skeleton (`blender/cs_rig.py`), clips loaded, exported |
| procedural | `blender/run.sh procedural.py gen/out ../assets/models` | spike strip, wheel, chainlink panel, bumper, roof vent |
| verify | `tools/Godot* --headless --path . --script res://art/verify_models.gd` | every GLB loads in Godot and matches the manifest |

Every stage is resumable and takes asset ids to redo a subset (`--only a,b` for
`payload.sh`, trailing ids for the Blender scripts). `gen/out/` holds the
intermediates and is not tracked. If the local LLM holds both GPUs, run the GPU
stages through `gen/launch_dive.sh` (gpu-spacewalk).

Conventions: metres, Godot frame (-Z forward, +Y up), origin at ground centre.
`manifest.json` is the contract for whoever wires these in; `gen/rig_sheet.jpg`
shows the doors open and one frame of every clip.

**Vehicles** are one root with part nodes (listed per vehicle under `nodes`):

| node | on | use |
|---|---|---|
| `wheel_fl/fr/rl/rr` | all six road vehicles | spin about local X; positions + radius in `wheels` |
| `door_fl` | player car, both cop cars | driver door, origin on the hinge; rotate about Y to `door.open_deg` |
| `bumper_front/rear` | all six | detach or hide for condition damage; `*_backing` plates stay |
| `lamp_l`, `lamp_r` | both cop cars | self-lit red/blue; flash by toggling visibility |
| `rotor_main` | helicopter | spin about Y at `rotor_main.pivot` |
| `body`, `underbody`, `cabin` | | shell and the dark fill behind openings |

**Pawns** share one skeleton, the Universal Animation Library humanoid (65
bones, UE-style names), so any clip from that library drops in: add a line to
the pawn's `clips` in `gen/assets.json` (`"game_name": "Library_Clip"`) and
rerun `animate.py`. `"@name"` picks a procedural clip from `cs_rig.py`, used for
the events the library has nothing for (yank, dragged, cuffed). Current clips
and their sources are in the manifest.
