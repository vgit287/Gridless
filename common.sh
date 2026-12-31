# Shared configuration. Set OFFLINE_BASE to choose where the library is stored.
# Priority: OFFLINE_BASE, the installed location of this script, saved installation, default.
GHL_DEFAULT_BASE="$HOME/Offline"
GHL_CONFIG="$HOME/.config/ghl-resilience-box/location"
GHL_SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)

resolve_offline_base() {
  BASE=""
  if [ -n "${OFFLINE_BASE:-}" ]; then
    BASE="$OFFLINE_BASE"
  elif [ -f "$GHL_SCRIPT_DIR/.ghl-resilience-box" ]; then
    BASE=$(dirname "$GHL_SCRIPT_DIR")
  elif [ -r "$GHL_CONFIG" ]; then
    IFS= read -r BASE < "$GHL_CONFIG" || true
  fi
  if [ -z "$BASE" ]; then
    BASE="$GHL_DEFAULT_BASE"
  fi
  case "$BASE" in
    "~") BASE="$HOME" ;;
    "~/"*) BASE="$HOME/${BASE#\~/}" ;;
  esac
}

check_offline_mount() {
  case "$BASE" in
    /Volumes/*)
      local rest volume
      rest=${BASE#/Volumes/}
      volume="/Volumes/${rest%%/*}"
      if [ ! -d "$volume" ]; then
        echo "ERROR: external volume $volume is not mounted" >&2
        return 1
      fi
      ;;
  esac
  return 0
}

resolve_offline_base
