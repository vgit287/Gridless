#!/bin/bash
# Show offline-library download progress.
set -u
SCRIPT_DIR=$(cd "$(dirname "$0")" && pwd)
if [ ! -r "$SCRIPT_DIR/common.sh" ]; then
  echo "ERROR: $SCRIPT_DIR/common.sh is missing" >&2
  exit 1
fi
. "$SCRIPT_DIR/common.sh"
export OFFLINE_BASE="$BASE"
echo "== process =="
if [ -f "$BASE/logs/download.lock/pid" ]; then
  pid=$(cat "$BASE/logs/download.lock/pid")
  if kill -0 "$pid" 2>/dev/null; then echo "running pid $pid"; else echo "not running (stale pid $pid)"; fi
else
  echo "not running"
fi
echo "== status =="
if [ -f "$BASE/logs/status.tsv" ]; then
  column -t -s "$(printf '\t')" "$BASE/logs/status.tsv" 2>/dev/null || cat "$BASE/logs/status.tsv"
else
  echo "no status yet"
fi
echo "== partial files =="
find "$BASE/zim" "$BASE/maps" "$BASE/tools" -name '*.part' -exec ls -lh {} \; 2>/dev/null
echo "== disk =="
df -h "$BASE"
echo "== recent log =="
tail -n 15 "$BASE/logs/download.log" 2>/dev/null
