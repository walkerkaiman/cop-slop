# Cop Slop asset pipeline

The asset list is `gen/assets.json` (derived from design-v1 decisions 8/10/12 and
build step 8). Output lands in `assets/models/` with `manifest.json`; preview of
everything: `gen/contact_sheet.jpg`.

Local tools make the start, Blender scripts refine it:

| step | command | what |
|---|---|---|
| concept + mesh | `bash gen/payload.sh --stage all` | Krea2 concept, rembg cutout, Hunyuan3D mesh (ComfyUI farm, GPU) |
| game LOD | `blender/run.sh prep_lod.py gen/out` | voxel-manifold, smooth, decimate to the `faces` budget |
| paint | `bash gen/payload.sh --stage paint` | Hunyuan3D-Paint on the LOD (one free GPU, ~21 GB, ~1 min each) |
| refine | `blender/run.sh refine.py gen/out ../assets/models` | normal-map bake from the raw mesh, face -Z, real metres, ground origin; player-car wheels cut off and replaced; pawns rigged + clips |
| procedural | `blender/run.sh procedural.py gen/out ../assets/models` | spike strip, wheel, chainlink panel, bumper, roof vent |
| verify | `tools/Godot* --headless --path . --script res://art/verify_models.gd` | every GLB loads in Godot and matches the manifest |

Every stage is resumable and takes asset ids to redo a subset (`--only a,b` for
`payload.sh`, trailing ids for the Blender scripts). `gen/out/` holds the
intermediates and is not tracked. If the local LLM holds both GPUs, run the GPU
stages through `gen/launch_dive.sh` (gpu-spacewalk).

Conventions: metres, Godot frame (-Z forward, +Y up), origin at ground centre.
`player_car.glb` = `body` + `underbody` + `wheel_fl/fr/rl/rr` nodes (positions
and radius in the manifest). Both pawns share one skeleton; clips are in the
manifest (`idle walk yank` / `idle dragged cuffed`).
