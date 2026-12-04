"""Render the standard lit contact sheet for any GLB — no pipeline side effects.

  run.sh previews.py <file.glb> [file.glb ...]

Each input writes <stem>_preview.png beside it (existing previews overwritten).
Prints PREVIEW <path> per file. Gate on artifacts, not the exit code.
"""
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import cs_common as cs  # noqa: E402

for arg in cs.script_args():
    f = Path(arg)
    if not f.exists():
        print(f"PREVIEW MISSING {f}")
        continue
    cs.reset_scene()
    objs = cs.import_glb(f)
    cs.render_views([o for o in objs if o.type == "MESH"], str(f.with_name(f.stem + "_preview.png")))
    print(f"PREVIEW {f.with_name(f.stem + '_preview.png')}")
