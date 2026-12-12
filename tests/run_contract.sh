#!/usr/bin/env bash
# Runs headless contract tests with each test's required environment.
#   tests/run_contract.sh                    every tests/rogue*.gd
#   tests/run_contract.sh rogue_save_test    just these
# Godot comes from $GODOT, else tools/Godot*. Uses a throwaway save folder.
set -u
cd "$(dirname "$0")/.."
godot="${GODOT:-$(ls tools/Godot* 2>/dev/null | head -1)}"
[ -x "$godot" ] || { echo "No Godot binary: set GODOT or put one in tools/"; exit 2; }
base="$(mktemp -d)"
tests=("$@")
[ ${#tests[@]} -gt 0 ] || mapfile -t tests < <(for f in tests/rogue*.gd; do basename "$f" .gd; done)
export COPSLOP_NO_LLM=1
failed=0
for name in "${tests[@]}"; do
  export COPSLOP_QUIET=1 XDG_DATA_HOME="$base/$name"
  unset COPSLOP_CAPSTONE COPSLOP_ATTRACT_S
  case $name in
    rogue_bootattract_test|rogue_eggs_test|rogue_session_test) unset COPSLOP_QUIET ;;
    rogue_attract_test) export COPSLOP_ATTRACT_S=0.5 ;;
    rogue_capstones_test|rogue_flight_test) export COPSLOP_CAPSTONE=all ;;
  esac
  log="$base/$name.log"
  timeout 240 "$godot" --headless --path . --audio-driver Dummy -s "res://tests/$name.gd" > "$log" 2>&1
  rc=$?
  if [ $rc -eq 0 ] && ! grep -q "SCRIPT ERROR" "$log"; then
    echo "ok   $name"
  else
    echo "FAIL $name (rc=$rc)"; grep -E "FAIL|SCRIPT ERROR" "$log" | head -10; failed=1
  fi
done
exit $failed
