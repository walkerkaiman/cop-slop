#!/usr/bin/env bash
# Capture the visual-review set through Xvfb on the real GPU (~3 min):
#   bash art/shots.sh <out_dir>
# chase_early / chase_late (AUTO driving), bust (setpiece + card), shop, pause.
set -u
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT="${1:?out dir}"
GODOT="${GODOT:-$(ls "$REPO"/tools/Godot* | head -1)}"   # set GODOT when shooting from a worktree (tools/ is untracked)
mkdir -p "$OUT"
# run <timeout_s> ENV=...: the shop and pause hooks save a frame but never quit, so they get a short leash
run() { local t="$1"; shift; ( cd "$REPO" && env COPSLOP_QUIET=1 COPSLOP_NO_LLM=1 "$@" timeout "$t" xvfb-run -a -s "-screen 0 1600x900x24" "$GODOT" --path . -- --shot >"$OUT/last.log" 2>&1 ); grep -m3 "SCRIPT ERROR" "$OUT/last.log"; }
grab() { [ -f "$1" ] && mv "$1" "$OUT/$2" || echo "MISSING $2 (see $OUT/last.log)"; }
rm -f /tmp/cop_slop_shot*.png /tmp/cop_slop_shop.png /tmp/cop_slop_pause.png
run 120 COPSLOP_AUTO=1 COPSLOP_SHOT_FRAMES=400,1300
grab /tmp/cop_slop_shot_400.png chase_early.png
grab /tmp/cop_slop_shot_1300.png chase_late.png
run 120 COPSLOP_AUTO=1 COPSLOP_DEBUG=1 COPSLOP_BUST_AT=6 COPSLOP_SHOT_FRAME=99999 COPSLOP_SHOT_BUST_FRAME=520
grab /tmp/cop_slop_shot.png bust.png
run 45 COPSLOP_AUTO=1 COPSLOP_DEBUG=1 COPSLOP_BUST_AT=4 COPSLOP_SHOT_FRAME=99999 COPSLOP_SHOT_BUST_FRAME=99999 COPSLOP_SHOT_SHOP=1
grab /tmp/cop_slop_shop.png shop.png
run 30 COPSLOP_AUTO=1 COPSLOP_SHOT_PAUSE=1 COPSLOP_SHOT_FRAME=99999
grab /tmp/cop_slop_pause.png pause.png
rm -f /tmp/cop_slop_shot*.png
ls "$OUT"
