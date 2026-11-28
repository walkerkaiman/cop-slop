#!/usr/bin/env bash
# Run a pipeline script in headless Blender with a scrubbed env (an inherited
# PYTHONHOME/PYTHONPATH from the calling agent breaks Blender's bundled python).
# blender -b exits 0 even when the script raises: gate on artifacts, not rc.
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCRIPT="$1"; shift
exec env -i HOME="$HOME" PATH="/usr/local/bin:/usr/bin:/bin" \
  "${BLENDER_BIN:-blender}" -b --factory-startup --python-use-system-env --python "$HERE/$SCRIPT" -- "$@"
