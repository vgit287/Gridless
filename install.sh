#!/bin/bash
# Create the offline library layout and install these scripts into it.
# Usage: ./install.sh [directory]
set -u

if ! command -v python3 >/dev/null 2>&1; then
  echo "ERROR: python3 is required (Python 3.6 or later)." >&2
  exit 1
fi
if ! python3 -c 'import sys; sys.exit(0 if sys.version_info >= (3, 6) else 1)' 2>/dev/null; then
  echo "ERROR: python3 is not working or is older than Python 3.6." >&2
  echo "On macOS, install Xcode Command Line Tools with: xcode-select --install" >&2
  exit 1
fi

missing=0
for cmd in curl tar unzip awk; do
  if ! command -v "$cmd" >/dev/null 2>&1; then
    echo "ERROR: $cmd is required." >&2
    missing=1
  fi
done
[ "$missing" -eq 0 ] || exit 1

if command -v aria2c >/dev/null 2>&1 || [ -x /opt/homebrew/bin/aria2c ] || [ -x /usr/local/bin/aria2c ]; then
  echo "aria2c found: downloads can use multiple connections and mirrors."
else
  echo "Optional but recommended: aria2c downloads faster using multiple connections and mirrors."
  if [ "$(uname -s)" = "Darwin" ]; then
    echo "  Install it with: brew install aria2"
  elif command -v apt-get >/dev/null 2>&1 || command -v apt >/dev/null 2>&1; then
    echo "  Install it with: sudo apt install aria2"
  else
    echo "  Install aria2 with your package manager (macOS: brew install aria2; Debian/Ubuntu: sudo apt install aria2)."
  fi
  echo "Continuing without aria2c; downloads will use curl."
fi

if [ "${#}" -gt 1 ]; then
  echo "Usage: $0 [directory]" >&2
  exit 1
fi
case "${1:-}" in
  -h|--help)
    echo "Usage: $0 [directory]"
    echo "Set OFFLINE_BASE or pass a directory. Default: $HOME/Offline"
    exit 0
    ;;
  -*) echo "Unknown option: $1" >&2; exit 1 ;;
esac

HERE=$(cd "$(dirname "$0")" && pwd)
if [ "${#}" -eq 1 ]; then
  OFFLINE_BASE=$1
fi
. "$HERE/common.sh"

check_offline_mount || exit 1

case "$BASE" in
  /*) ;;
  *) BASE="$(pwd)/$BASE" ;;
esac
case "$BASE" in
  *$'\n'*) echo "ERROR: the directory name cannot contain a newline." >&2; exit 1 ;;
esac

if [ "$BASE" = / ] || [ "$BASE" = "$HOME" ]; then
  echo "ERROR: choose a dedicated directory for the offline library." >&2
  exit 1
fi

LOCK="$BASE/logs/download.lock"
if [ -f "$LOCK/pid" ] && kill -0 "$(cat "$LOCK/pid")" 2>/dev/null; then
  echo "ERROR: a download is running in $BASE. Wait for it to finish or stop it before reinstalling." >&2
  exit 1
fi

mkdir -p "$BASE/zim" "$BASE/maps/viewer/vendor" "$BASE/maps/viewer/assets" "$BASE/tools" "$BASE/logs" || {
  echo "ERROR: cannot create directories in $BASE" >&2
  exit 1
}
BASE=$(cd "$BASE" && pwd)

if [ ! -w "$BASE" ] || [ ! -w "$BASE/tools" ]; then
  echo "ERROR: $BASE is not writable." >&2
  exit 1
fi

DEST="$BASE/tools"
if [ "$HERE" != "$DEST" ]; then
  for name in common.sh download.sh start-download.sh progress.sh setup-tools.sh \
      start-offline-library.sh stop-offline-library.sh start-map-viewer.sh; do
    cp "$HERE/$name" "$DEST/$name" || exit 1
    chmod +x "$DEST/$name" || exit 1
  done
  for name in build_library.py write_manifest.py offline-search.py map_server.py; do
    cp "$HERE/$name" "$DEST/$name" || exit 1
    chmod +x "$DEST/$name" || exit 1
  done
  cp "$HERE/viewer-index.html" "$DEST/viewer-index.html" || exit 1
  cp "$HERE/offline_config.py" "$DEST/offline_config.py" || exit 1

  if [ -f "$DEST/sources.tsv" ]; then
    if ! cmp -s "$HERE/sources.tsv" "$DEST/sources.tsv"; then
      echo "Keeping existing $DEST/sources.tsv. Compare it with $HERE/sources.tsv to update the content list."
    fi
  else
    # Select the Kiwix build for this computer on a fresh installation.
    python3 - "$HERE/sources.tsv" "$DEST/sources.tsv" << 'PY' || exit 1
import platform, sys

src, dest = sys.argv[1:]
system = platform.system()
machine = platform.machine().lower()
target = None
if system == "Darwin":
    if machine in ("arm64", "aarch64"):
        target = "macos-arm64"
    elif machine in ("x86_64", "amd64"):
        target = "macos-x86_64"
elif system == "Linux":
    if machine in ("arm64", "aarch64"):
        target = "linux-aarch64"
    elif machine in ("x86_64", "amd64"):
        target = "linux-x86_64"
    elif machine in ("i386", "i686"):
        target = "linux-i586"

with open(src) as inp, open(dest, "w") as out:
    for line in inp:
        if target:
            line = line.replace("kiwix-tools_macos-arm64-", "kiwix-tools_" + target + "-")
        out.write(line)
if not target:
    print("Warning: unsupported platform; install Kiwix manually and edit sources.tsv.", file=sys.stderr)
PY
  fi
fi

: > "$DEST/.ghl-resilience-box"
if [ ! -f "$BASE/maps/viewer/index.html" ]; then
  cp "$HERE/viewer-index.html" "$BASE/maps/viewer/index.html" || exit 1
fi

mkdir -p "$(dirname "$GHL_CONFIG")" || exit 1
printf '%s\n' "$BASE" > "$GHL_CONFIG" || exit 1

echo "Installed GHL Resilience Box in $BASE"
echo "This location is saved in $GHL_CONFIG."

# Report disk space. macOS and Linux disk accounting differ slightly; use decimal GB.
python3 - "$BASE" "$DEST/sources.tsv" << 'PY'
import os, shutil, sys

base, src = sys.argv[1:]
need = 0
unknown = 0
with open(src) as f:
    for line in f:
        if line.startswith("#") or not line.strip():
            continue
        p = line.rstrip("\n").split("\t")
        path = os.path.join(base, p[0], p[1])
        if os.path.exists(path):
            continue
        if len(p) > 8 and p[8] and os.path.exists(os.path.join(base, p[0], p[8])):
            continue
        size = int(p[3] or 0)
        if size == 0 and p[0] == "zim":
            unknown += 1
        part = path + ".part"
        have = os.path.getsize(part) if os.path.exists(part) else 0
        need += max(size - have, 0)
free = shutil.disk_usage(base).free
print(f"Disk space: {free / 1e9:.1f} GB free; remaining listed downloads about {need / 1e9:.1f} GB, plus 10% headroom.")
if unknown:
    print(f"{unknown} ZIM files have no size in sources.tsv; allow extra space for them.")
if free < need * 1.10:
    print("Warning: not enough free space for the full set. Remove entries from")
    print(f"{src} or choose a larger drive before starting the download.")
PY

printf '\nNext step:\n  bash "%s/tools/start-download.sh"\n' "$BASE"
