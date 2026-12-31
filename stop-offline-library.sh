#!/bin/bash
set -u
SCRIPT_DIR=$(cd "$(dirname "$0")" && pwd)
if [ ! -r "$SCRIPT_DIR/common.sh" ]; then
  echo "ERROR: $SCRIPT_DIR/common.sh is missing" >&2
  exit 1
fi
. "$SCRIPT_DIR/common.sh"
export OFFLINE_BASE="$BASE"
PIDF="$BASE/logs/kiwix-serve.pid"
if [ -f "$PIDF" ] && kill -0 "$(cat "$PIDF")" 2>/dev/null; then
  kill "$(cat "$PIDF")"
  rm -f "$PIDF"
  echo "stopped kiwix-serve"
else
  echo "kiwix-serve is not running"
  rm -f "$PIDF"
fi
MPIDF="$BASE/logs/map-server.pid"
if [ -f "$MPIDF" ] && kill -0 "$(cat "$MPIDF")" 2>/dev/null; then
  kill "$(cat "$MPIDF")"
  rm -f "$MPIDF"
  echo "stopped map server"
fi
