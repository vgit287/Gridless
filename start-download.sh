#!/bin/bash
# Start or resume the offline-library download, detached, under caffeinate.
set -u
SCRIPT_DIR=$(cd "$(dirname "$0")" && pwd)
if [ ! -r "$SCRIPT_DIR/common.sh" ]; then
  echo "ERROR: $SCRIPT_DIR/common.sh is missing" >&2
  exit 1
fi
. "$SCRIPT_DIR/common.sh"
export OFFLINE_BASE="$BASE"
check_offline_mount || exit 1
mkdir -p "$BASE/logs"
if [ -f "$BASE/logs/download.lock/pid" ]; then
  pid=$(cat "$BASE/logs/download.lock/pid")
  if kill -0 "$pid" 2>/dev/null; then
    echo "already running, pid $pid"
    exit 0
  fi
fi
if command -v caffeinate >/dev/null 2>&1; then
  nohup caffeinate -i bash "$BASE/tools/download.sh" >> "$BASE/logs/download.log" 2>&1 < /dev/null &
else
  nohup bash "$BASE/tools/download.sh" >> "$BASE/logs/download.log" 2>&1 < /dev/null &
fi
echo "started pid $!"
