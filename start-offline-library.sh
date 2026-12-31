#!/bin/bash
# Serve every finished ZIM in the offline library on localhost only.
# Not a persistent service: run it when you want the library, stop it with stop-offline-library.sh.
set -u
SCRIPT_DIR=$(cd "$(dirname "$0")" && pwd)
if [ ! -r "$SCRIPT_DIR/common.sh" ]; then
  echo "ERROR: $SCRIPT_DIR/common.sh is missing" >&2
  exit 1
fi
. "$SCRIPT_DIR/common.sh"
export OFFLINE_BASE="$BASE"
PORT="${KIWIX_PORT:-8088}"
BIN="$BASE/tools/kiwix-tools/kiwix-serve"
LIB="$BASE/tools/library.xml"
PIDF="$BASE/logs/kiwix-serve.pid"
LOG="$BASE/logs/kiwix-serve.log"

if [ ! -x "$BIN" ]; then
  echo "kiwix-serve is not installed at $BIN" >&2
  exit 1
fi

if [ -f "$PIDF" ] && kill -0 "$(cat "$PIDF")" 2>/dev/null; then
  echo "already running on http://127.0.0.1:$PORT/ (pid $(cat "$PIDF"))"
  exit 0
fi

# Pick a free port starting at PORT.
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

python3 "$BASE/tools/build_library.py" "$BASE" || exit 1

# Kiwix 4 writes OPDS <entry> elements; older libraries use <book> elements.
count=0
if [ -r "$LIB" ]; then
  count=$(python3 - "$LIB" << 'PY'
import sys
import xml.etree.ElementTree as ET

try:
    root = ET.parse(sys.argv[1]).getroot()
except (OSError, ET.ParseError) as e:
    print(f"Could not read library file: {e}", file=sys.stderr)
    print(0)
    sys.exit(0)

def local(tag):
    return tag.rsplit("}", 1)[-1]

kind = local(root.tag)
item = "entry" if kind == "feed" else "book" if kind == "library" else None
print(sum(1 for child in root if local(child.tag) == item) if item else 0)
PY
) || count=0
fi
case "$count" in
  ''|*[!0-9]*) count=0 ;;
esac
if [ "$count" -eq 0 ]; then
  echo "no finished ZIM files yet" >&2
  exit 1
fi

nohup "$BIN" --library "$LIB" --address=127.0.0.1 --port="$PORT" >> "$LOG" 2>&1 < /dev/null &
echo $! > "$PIDF"
sleep 1
if kill -0 "$(cat "$PIDF")" 2>/dev/null; then
  echo "$PORT" > "$BASE/logs/kiwix-serve.port"
  echo "serving $count ZIM files at http://127.0.0.1:$PORT/ (pid $(cat "$PIDF"))"
else
  echo "kiwix-serve failed to start; see $LOG" >&2
  tail -n 20 "$LOG" >&2
  exit 1
fi
