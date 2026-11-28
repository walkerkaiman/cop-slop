#!/usr/bin/env bash
# Detached gpu-spacewalk launcher: stops the local LLM, runs payload.sh with the
# given args, relaunches the LLM. Exits at once; follow the printed log.
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
STATE="$HOME/.local/state/gpu-spacewalk"
LOG="$STATE/run-$(date +%s).log"
mkdir -p "$STATE"
ln -sf "$LOG" "$STATE/latest.log"
setsid nohup "$HOME/bin/gpu-spacewalk.sh" \
  --payload "bash '$HERE/payload.sh' $*" \
  --payload-timeout "${DIVE_TIMEOUT:-2400}" --land-timeout 900 --log "$LOG" \
  >/dev/null 2>&1 < /dev/null &
echo "detached spacewalk launched; log: $LOG"
