#!/usr/bin/env bash
# Whole pipeline for one assets.json group, start to finish (resumable):
#   bash build_group.sh building
# GPU stages need the ComfyUI farm's card and one free card for paint.
set -u
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
GROUP="$1"
IDS="$(python3 -c "import json,sys; print(' '.join(a['id'] for a in json.load(open(sys.argv[1]))['generated'] if a['group']==sys.argv[2]))" "$HERE/assets.json" "$GROUP")"
[ -n "$IDS" ] || { echo "no assets in group $GROUP"; exit 2; }
bash "$HERE/payload.sh" --stage all --group "$GROUP"
"$HERE/../blender/run.sh" prep_lod.py "$HERE/out" $IDS 2>&1 | grep -E "^LOD|Error|Traceback"
bash "$HERE/payload.sh" --stage paint --group "$GROUP"
"$HERE/../blender/run.sh" refine.py "$HERE/out" "$HERE/../../assets/models" $IDS 2>&1 | grep -E "^REFINE|Error|Traceback"
