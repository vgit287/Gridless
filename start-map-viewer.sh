#!/bin/bash
# Serve the offline map viewer on localhost.
set -u
SCRIPT_DIR=$(cd "$(dirname "$0")" && pwd)
if [ ! -r "$SCRIPT_DIR/common.sh" ]; then
  echo "ERROR: $SCRIPT_DIR/common.sh is missing" >&2
  exit 1
fi
. "$SCRIPT_DIR/common.sh"
export OFFLINE_BASE="$BASE"
PORT="${MAP_PORT:-8090}"
PIDF="$BASE/logs/map-server.pid"
if [ -f "$PIDF" ] && kill -0 "$(cat "$PIDF")" 2>/dev/null; then
  echo "map server already running at http://127.0.0.1:$PORT/viewer/"
  exit 0
fi
port_in_use() {
  python3 - "$1" << 'PY'
import socket, sys
s = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
s.settimeout(0.3)
rc = s.connect_ex(("127.0.0.1", int(sys.argv[1])))
s.close()
sys.exit(0 if rc == 0 else 1)
PY
}
while port_in_use "$PORT"; do
  PORT=$((PORT+1))
done
nohup python3 "$BASE/tools/map_server.py" --root "$BASE/maps" --port "$PORT" >> "$BASE/logs/map-server.log" 2>&1 < /dev/null &
echo $! > "$PIDF"
sleep 1
echo "$PORT" > "$BASE/logs/map-server.port"
echo "map viewer: http://127.0.0.1:$PORT/viewer/"
