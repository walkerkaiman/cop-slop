#!/usr/bin/env bash
# Convert a video into a Cop Slop intro clip and refresh the manifest.
#
#   bash bake/convert_intro.sh yourclip.mp4 [another.mov ...]
#
# Output: assets/video/intros/<name>.ogv (validated) + updated intros.json.
# Run this BEFORE packaging; the game itself never runs ffmpeg.
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
OUT="$HERE/../assets/video/intros"
mkdir -p "$OUT"

if [ $# -eq 0 ]; then
    echo "usage: bash bake/convert_intro.sh <video> [more videos...]"
    echo "  converts each to $OUT/<name>.ogv and refreshes intros.json"
    exit 1
fi

fail=0
for f in "$@"; do
    [ -f "$f" ] || { echo "SKIP (not found): $f"; fail=1; continue; }
    stem="$(basename "${f%.*}")"
    dst="$OUT/$stem.ogv"
    echo "converting $f -> $dst"
    # 2 s fade-in from black (and audio ramp) so clips open cinematically;
    # -c:v libtheora pinned: the .ogv muxer occasionally auto-picks vp8
    ffmpeg -y -loglevel error -i "$f" \
        -c:v libtheora \
        -vf "scale=1280:-2,fps=30,fade=t=in:st=0:d=2" \
        -af "afade=t=in:st=0:d=2" \
        -q:v 7 -q:a 4 "$dst"
    codec="$(ffprobe -v error -select_streams v -show_entries stream=codec_name -of csv=p=0 "$dst" | head -1)"
    if [ "$codec" = "theora" ]; then
        dur="$(ffprobe -v error -show_entries format=duration -of csv=p=0 "$dst")"
        echo "  OK: theora, ${dur%.*}s"
    else
        echo "  FAILED: no theora stream (codec='$codec') — removing bad output"
        rm -f "$dst"
        fail=1
    fi
done

python3 "$HERE/update_intros.py"
[ $fail -eq 0 ] || { echo "some conversions failed"; exit 1; }
echo "done. delete the source files from assets/video/intros if you copied them there."
