#!/bin/bash
# Unpack kiwix-tools and the offline map viewer once their archives have downloaded.
set -u
SCRIPT_DIR=$(cd "$(dirname "$0")" && pwd)
if [ ! -r "$SCRIPT_DIR/common.sh" ]; then
  echo "ERROR: $SCRIPT_DIR/common.sh is missing" >&2
  exit 1
fi
. "$SCRIPT_DIR/common.sh"
export OFFLINE_BASE="$BASE"
TOOLS="$BASE/tools"
check_offline_mount || exit 1
mkdir -p "$TOOLS" "$BASE/maps/viewer/vendor" "$BASE/logs"

case "$(uname -s):$(uname -m)" in
  Darwin:arm64|Darwin:aarch64) platform=macos-arm64 ;;
  Darwin:x86_64) platform=macos-x86_64 ;;
  Linux:x86_64|Linux:amd64) platform=linux-x86_64 ;;
  Linux:aarch64|Linux:arm64) platform=linux-aarch64 ;;
  Linux:i?86) platform=linux-i586 ;;
  *) platform=unsupported ;;
esac
archive=$(ls "$TOOLS"/kiwix-tools_"$platform"-*.tar.gz 2>/dev/null | tail -1 || true)
if [ -n "$archive" ]; then
  tmp=$(mktemp -d)
  tar -xzf "$archive" -C "$tmp"
  inner=$(find "$tmp" -type f -name kiwix-serve -print | head -1)
  if [ -n "$inner" ]; then
    rm -rf "$TOOLS/kiwix-tools"
    mkdir -p "$TOOLS/kiwix-tools"
    cp -R "$(dirname "$inner")/." "$TOOLS/kiwix-tools/"
    chmod +x "$TOOLS/kiwix-tools/"* || true
    xattr -dr com.apple.quarantine "$TOOLS/kiwix-tools" 2>/dev/null || true
    echo "kiwix-tools installed:"
    "$TOOLS/kiwix-tools/kiwix-serve" --version || true
  else
    echo "kiwix-serve not found inside $archive" >&2
  fi
  rm -rf "$tmp"
else
  echo "kiwix-tools archive not downloaded yet"
fi

V="$BASE/maps/viewer"
mkdir -p "$V/vendor" "$V/assets"
if [ -f "$V/vendor/maplibre-gl-5.24.2.tgz" ]; then
  tmp=$(mktemp -d); tar -xzf "$V/vendor/maplibre-gl-5.24.2.tgz" -C "$tmp"
  cp "$tmp/package/dist/maplibre-gl.js" "$tmp/package/dist/maplibre-gl.css" "$V/vendor/"
  for lic in "$tmp"/package/LICENSE*; do
    if [ -f "$lic" ]; then cp "$lic" "$V/vendor/maplibre-gl-LICENSE"; fi
  done
  rm -rf "$tmp"
fi
if [ -f "$V/vendor/pmtiles-4.5.0.tgz" ]; then
  tmp=$(mktemp -d); tar -xzf "$V/vendor/pmtiles-4.5.0.tgz" -C "$tmp"
  cp "$tmp/package/dist/pmtiles.js" "$V/vendor/"
  for lic in "$tmp"/package/LICENSE*; do
    if [ -f "$lic" ]; then cp "$lic" "$V/vendor/pmtiles-LICENSE"; fi
  done
  rm -rf "$tmp"
fi
if [ -f "$V/vendor/basemaps-5.7.2.tgz" ]; then
  tmp=$(mktemp -d); tar -xzf "$V/vendor/basemaps-5.7.2.tgz" -C "$tmp"
  cp "$tmp/package/dist/basemaps.js" "$V/vendor/"
  for lic in "$tmp"/package/LICENSE*; do
    if [ -f "$lic" ]; then cp "$lic" "$V/vendor/protomaps-basemaps-LICENSE"; fi
  done
  rm -rf "$tmp"
fi
if [ -f "$V/vendor/basemaps-assets-main.zip" ]; then
  tmp=$(mktemp -d)
  unzip -q -o "$V/vendor/basemaps-assets-main.zip" -d "$tmp"
  src=$(find "$tmp" -type d -name fonts -print | head -1)
  if [ -n "$src" ]; then
    root=$(dirname "$src")
    rm -rf "$V/assets/fonts" "$V/assets/sprites"
    cp -R "$root/fonts" "$V/assets/fonts"
    cp -R "$root/sprites" "$V/assets/sprites"
  fi
  rm -rf "$tmp"
fi

if [ ! -f "$V/index.html" ] && [ -f "$SCRIPT_DIR/viewer-index.html" ]; then
  cp "$SCRIPT_DIR/viewer-index.html" "$V/index.html"
fi
planet=$(ls "$BASE/maps"/*.pmtiles 2>/dev/null | tail -1 || true)
if [ -f "$V/index.html" ] && [ -n "$planet" ]; then
  python3 - "$V/index.html" "$(basename "$planet")" << 'PY'
import re, sys, urllib.parse
path, name = sys.argv[1:]
with open(path) as f:
    text = f.read()
name = urllib.parse.quote(name)
text = text.replace("PLANET_FILE", name)
text = re.sub(r'(url: "pmtiles://" \+ origin \+ "/)[^"]*(")', lambda m: m.group(1) + name + m.group(2), text)
with open(path, "w") as f:
    f.write(text)
PY
fi

echo "viewer files:"
ls -lh "$V/vendor" 2>/dev/null | head -20
ls "$V/assets" 2>/dev/null
