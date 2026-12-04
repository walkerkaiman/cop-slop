# Shared asset pipeline — stage contract (Cop Slop + Telescope)

One pipeline, two consumers. The stage names, entry format, and gate below are
the contract both repos follow; each repo keeps only thin repo-local wrappers
around the stages. Canonical runner code lives here in `art/`;
Telescope's wrapper is `tools/gen_local_models.py` + `tools/assets.json`.

Mesh Studio (`~/Documents/Software-Repos/blender-image-sculpt`) implements the
same chain interactively (concept → mesh → quad retopo → bake → rig → export
with quality gates); its `studio/quality.py` is the reference for the gate.
Game-asset batch runs stay in this repo's scripts.

## Stages

| # | stage | input -> output | where | GPU? |
|---|---|---|---|---|
| 1 | concept | prompt+framing -> concept PNG (purely-affirmative prompt; framing line) | Krea2 via farm (`gen/payload.sh --stage concept`, `tools/gen_local_models.py`) | farm GPU |
| 2 | cutout | concept PNG -> alpha cutout | rembg inside the farm stage | farm GPU |
| 3 | shape | cutout -> raw GLB (material-less, ~300-550k tris) | Hunyuan3D image-to-mesh (farm) | farm GPU |
| 4 | lod | raw GLB + `faces` budget -> lod GLB | `blender/run.sh prep_lod.py` (voxel-manifold, smooth, decimate) — or the `retopo` stage below for quad topology | CPU |
| 4b | retopo | raw GLB + `faces` target -> clean quad GLB + UVs | `blender/run.sh retopo.py` (voxel-manifold first — mandatory, quadriflow stalls on raw input — then quadriflow to target, Smart UV) | CPU |
| 5 | paint | lod GLB + cutout -> textured (PBR) | Hunyuan3D-Paint (`payload.sh --stage paint`) | one free GPU (~21 GB) |
| 6 | refine/bake | raw+lod -> normal-baked final, metres, Godot frame, parts segmentation | `blender/run.sh refine.py`; Mesh Studio bake lane = same idea headless | CPU |
| 7 | rig / animate | pawn GLB -> rigged + clips | `payload.sh --stage rig` + `animate.py` (`cs_rig.py`, UAL skeleton) | rig GPU |
| 8 | gate | final GLB(s) -> PASS/FAIL per asset | `gen/gate.py` (stdlib glTF checks: parses, has_mesh, poly count vs budget, texture maps when textured) | CPU |
| 9 | verify | manifest vs engine | `art/verify_models.gd` (Godot headless) / Telescope `seed_glb_imports.py` + lit lineup | CPU |
| — | procedural | flat/thin props bypass stages 1-6 | `blender/run.sh procedural.py` | CPU |

Gate order is law: stage 8 PASSes before the human/vision lineup judge ever
looks at the asset. Lineup renders remain the final judge (one 2x2 sheet per
call — vision is unreliable on composite multi-asset sheets).

## Entry format (`gen/assets.json` here, `tools/assets.json` in Telescope)

Per asset: `id`, `group`, `prompt` (purely affirmative), optional `framing`
(camera line for the concept render), `faces` (game triangle budget, applied
BEFORE paint so painted mesh = final topology), `fit` (`axis`+`m`, optional
`height` stretch, or `dims`), optional `parts`, `clips`, `hero`, `wide`.
Repo defaults live in `_defaults`, never inline in scripts.

## Per-game conventions (encoded as `_defaults`, this is the whole diff)

| | Cop Slop | Telescope |
|---|---|---|
| texture | PBR painted (stage 5) | untextured sculpts; engine-side ShaderMaterials |
| budgets | buildings 4k tris; hero vehicles 12-24k | raw -> 16k tris; `lite/` scatter copies |
| sizing | real metres; `fit` per asset; length stretch (Hunyuan foreshortens vehicles 10-20%) | 1.96-unit centred convention: scale = wanted/1.96, `seat 0.982` |
| frame | metres, Godot -Z forward +Y up, ground origin; yaw 180 on glTF +Z exports | same, plus `.glb.import` sidecar (GDGS hijack) seeded before Godot sees the file |
| scene budget | ~140k prims/frame; distance-cull props when count >100 | one Godot process at a time; `_mesh_census.gd` prims/frame after swaps |

## Stage 4b A/B verdict (2026-12-03, `gen/ab_sheets/`)

Decimate (stage 4) vs quad retopo (stage 4b) at equal budgets, judged on clay
contact sheets — `retopo` flag per entry encodes the winner:

| asset class | winner | why |
|---|---|---|
| creatures / organic (whale, manta, raven) | **4b quads** | edge loops follow anatomy; thin features (flukes, wings, beak) keep their curve; rig-ready deformation |
| curvy hard-surface (cop_interceptor) | **4b quads** | cleaner silhouette, wheels/windshield read; needed the coarse-voxel retry (genus collapse) |
| boxy architecture (diner) | **4 decimate** | quad smoothing rounds roof corners and bulges wall planes — shreds the iso silhouette |
| hard-surface small props (traffic_cone) | **4 decimate** | square base goes blobby; quads buy nothing on a non-deforming prop |
| multi-shell organic (palm_tree) | **4 decimate** | QuadriFlow CANCELs/raises at any voxel res (genus ~60 frond shells); stage 4b degrades with `RETOPO_DEGRADED`, never corrupts output |

Blender 5.0.1 facts baked into `retopo.py`: QuadriFlow is the *operator* (the
REMESH modifier lost QUADRIFLOW); it silently CANCELs (or raises) on high-genus
input and always runs on the *voxel* mesh; the retry ladder is
whole@420 -> whole@200 -> per-island; triangle budget = `faces`, quad target =
`faces // 2` (glTF triangulates on export).

## GPU rules (binding, both repos)

- Farm owns GPU1 at rest; stages 1/3/5/7-rig need a farm window: start the farm
  only when the GPU is free (util <=15% and mem <=2 GiB) and stop it in
  `finally`. Cop Slop GPU stages go through `gen/launch_dive.sh` (gpu-spacewalk)
  when the LLM holds both cards; `payload.sh` trap: never run during a live
  farm job without `GEN_SKIP_GPU=1`.
- TRELLIS.2 (hero-shape A/B backend) needs a FULLY free card — spacewalk only.
- Stages 4/4b/6/8/9 are CPU: run them any time, farm untouched.

## Resumability

Every stage skips finished outputs and takes asset ids to redo a subset
(`--only a,b` for payload.sh / gen_local_models.py, trailing ids for the
Blender scripts). Blender `-b` exits 0 even on script errors — every stage
gates on its own artifacts, never on rc.
