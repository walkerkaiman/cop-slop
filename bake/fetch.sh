#!/usr/bin/env bash
# Try mirrors sequentially until one returns valid non-empty JSON.
set -u
cd "$(dirname "$0")/.."
BBOX="27.915,-82.535,27.970,-82.425"
MIRRORS=(
  "https://maps.mail.ru/osm/tools/overpass/api/interpreter"
  "https://overpass.kumi.systems/api/interpreter"
  "https://overpass.openstreetmap.fr/api/interpreter"
  "https://overpass.private.coffee/api/interpreter"
)
fetch(){ # $1 name, $2 selector
  local out="bake/raw/$1.json"
  for EP in "${MIRRORS[@]}"; do
    echo "[$1] trying $EP"
    curl -4 -sS --max-time 200 --data-urlencode "data=[out:json][timeout:180];$2;out geom;" -o "$out" "$EP"
    if [ -s "$out" ] && python3 -c "import json;json.load(open('$out'))" 2>/dev/null; then
      echo "[$1] OK from $EP ($(stat -c%s "$out") bytes)"
      return 0
    fi
    echo "[$1] failed at $EP"
    sleep 15
  done
  echo "[$1] ALL MIRRORS FAILED"
  return 1
}
fetch tampa_roads "way[\"highway\"]($BBOX)" && sleep 20 && fetch tampa_buildings "way[\"building\"]($BBOX)" && echo BAKE_FETCH_DONE
