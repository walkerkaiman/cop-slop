#!/usr/bin/env bash
# GPU payload for gpu-spacewalk: bring the ComfyUI farm up, run gen_assets.py,
# always stop the farm on exit so the LLM can land. Args pass through.
set -u
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
STUDIO="${SCULPT_STUDIO_ROOT:-$HOME/Documents/Software-Repos/blender-image-sculpt}"
UNIT="${SCULPT_FARM_UNIT:-comfy-llm3d-8188.service}"
# a CPU smoke (GEN_SKIP_GPU=1) never touches the farm, so it must not stop one
# that another run is using
[ "${GEN_SKIP_GPU:-0}" = 1 ] || trap 'systemctl --user stop "$UNIT"' EXIT
cd "$HERE" || exit 1
env -i HOME="$HOME" PATH="/usr/local/bin:/usr/bin:/bin" \
  XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}" \
  DBUS_SESSION_BUS_ADDRESS="${DBUS_SESSION_BUS_ADDRESS:-unix:path=/run/user/$(id -u)/bus}" \
  PYTHONPATH="$STUDIO" GEN_SKIP_GPU="${GEN_SKIP_GPU:-0}" SCULPT_FARM_UNIT="$UNIT" \
  "$STUDIO/.venv/bin/python" "$HERE/gen_assets.py" "$@"
