#!/usr/bin/env bash
# Fetch Quaternius' Universal Animation Library 1 + 2, free Standard editions
# (CC0), into out/ual/. itch.io hands out a 60 s signed URL per upload, so this
# walks the same "no thanks, take me to the downloads" flow a browser does.
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DEST="$HERE/out/ual"
UA="Mozilla/5.0"
mkdir -p "$DEST"
field() { python3 -c "import json,sys; print(json.load(open(sys.argv[1]))[sys.argv[2]])" "$1" "$2"; }
for pack in universal-animation-library universal-animation-library-2; do
  [ -n "$(find "$DEST/$pack" -name '*.glb' 2>/dev/null | head -1)" ] && { echo "$pack: present"; continue; }
  base="https://quaternius.itch.io/$pack"
  tmp="$(mktemp -d)"
  curl -fsS -c "$tmp/jar" -b "$tmp/jar" -A "$UA" "$base/purchase" -o "$tmp/purchase.html"
  csrf="$(grep -o 'name="csrf_token" value="[^"]*"' "$tmp/purchase.html" | head -1 | sed 's/.*value="//;s/"$//')"
  curl -fsS -c "$tmp/jar" -b "$tmp/jar" -A "$UA" -X POST "$base/download_url" --data-urlencode "csrf_token=$csrf" -o "$tmp/page.json"
  curl -fsS -c "$tmp/jar" -b "$tmp/jar" -A "$UA" "$(field "$tmp/page.json" url)" -o "$tmp/page.html"
  upload="$(grep -o 'data-upload_id="[0-9]*"' "$tmp/page.html" | head -1 | grep -o '[0-9]*')"
  curl -fsS -c "$tmp/jar" -b "$tmp/jar" -A "$UA" -X POST "$base/file/$upload?source=game_download" --data-urlencode "csrf_token=$csrf" -o "$tmp/file.json"
  curl -fsSL -A "$UA" "$(field "$tmp/file.json" url)" -o "$tmp/pack.zip"
  mkdir -p "$DEST/$pack"
  unzip -o -q "$tmp/pack.zip" -d "$DEST/$pack"
  rm -rf "$tmp"
  echo "$pack: $(find "$DEST/$pack" -name '*.glb' | wc -l) glb"
done
