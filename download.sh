#!/bin/bash
# Offline library downloader. Resumable and idempotent: re-run it and it skips
# verified files and continues partial ones. Started detached by start-download.sh.
set -u
SCRIPT_DIR=$(cd "$(dirname "$0")" && pwd)
if [ ! -r "$SCRIPT_DIR/common.sh" ]; then
  echo "ERROR: $SCRIPT_DIR/common.sh is missing" >&2
  exit 1
fi
. "$SCRIPT_DIR/common.sh"
export OFFLINE_BASE="$BASE"
SRC="$BASE/tools/sources.tsv"
LOG="$BASE/logs/download.log"
STATUS="$BASE/logs/status.tsv"
LOCK="$BASE/logs/download.lock"
check_offline_mount || exit 1
mkdir -p "$BASE/zim" "$BASE/maps" "$BASE/tools" "$BASE/logs" "$BASE/maps/viewer/vendor"

log() { printf '%s %s\n' "$(date '+%Y-%m-%d %H:%M:%S %Z')" "$*" >> "$LOG"; }

if ! mkdir "$LOCK" 2>/dev/null; then
  oldpid=$(cat "$LOCK/pid" 2>/dev/null || true)
  if [ -n "$oldpid" ] && kill -0 "$oldpid" 2>/dev/null; then
    log "already running as pid $oldpid; exiting"
    exit 0
  fi
  log "removing stale lock (pid ${oldpid:-unknown})"
  rm -rf "$LOCK"
  mkdir "$LOCK" || exit 1
fi
echo $$ > "$LOCK/pid"
trap 'rm -rf "$LOCK"' EXIT

filesize() {
  if [ -f "$1" ]; then
    python3 -c 'import os, sys; print(os.path.getsize(sys.argv[1]))' "$1"
  else
    echo 0
  fi
}

hash_file() {
  python3 -c '
import hashlib, sys
h = hashlib.new(sys.argv[1])
with open(sys.argv[2], "rb") as f:
    for block in iter(lambda: f.read(4 * 1024 * 1024), b""):
        h.update(block)
print(h.hexdigest())
' "$1" "$2"
}

remote_size() {
  # prints content-length of the final URL, or empty
  # macOS awk has no IGNORECASE; redirects carry their own small lengths, keep the last non-zero one
  curl -sIL -m 60 "$1" | awk 'tolower($1)=="content-length:" {x=$2; gsub(/\r/,"",x); if (x+0>0) v=x} END{print v}'
}

http_code() {
  curl -sIL -m 60 -o /dev/null -w '%{http_code}' "$1"
}

set_status() {
  # file status bytes sha256_status note
  local f="$1"
  touch "$STATUS"
  grep -v -F "$f	" "$STATUS" > "$STATUS.tmp" 2>/dev/null || true
  printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$1" "$2" "$3" "$4" "$5" "$(date '+%Y-%m-%d %H:%M:%S %Z')" >> "$STATUS.tmp"
  mv "$STATUS.tmp" "$STATUS"
}

verify() {
  # $1 path, $2 url, $3 check kind. echoes status string. returns 0 if ok or unverifiable, 1 if mismatch
  local path="$1" url="$2" kind="$3" want got
  case "$kind" in
    sha256)
      want=$(curl -sfL -m 60 "$url.sha256" | awk '{print $1}')
      if [ -z "$want" ]; then echo "no-checksum-published"; return 0; fi
      got=$(hash_file sha256 "$path")
      if [ "$want" = "$got" ]; then echo "sha256-ok"; return 0; fi
      echo "sha256-MISMATCH"; return 1 ;;
    md5)
      want=$(curl -sfL -m 60 "$url.md5" | awk '{print $1}')
      if [ -z "$want" ]; then echo "no-checksum-published"; return 0; fi
      got=$(hash_file md5 "$path")
      if [ "$want" = "$got" ]; then echo "md5-ok"; return 0; fi
      echo "md5-MISMATCH"; return 1 ;;
    protomaps-md5)
      # Protomaps publishes md5 as base64 in builds.json; compare hex md5 computed locally against it if reachable.
      local b64 key
      key=$(basename "$path")
      key=${key%.part}
      b64=$(curl -sfL -m 60 https://build-metadata.protomaps.dev/builds.json | python3 -c '
import json,sys,base64
key=sys.argv[1]
for b in json.load(sys.stdin):
    if b.get("key")==key:
        print(base64.b64decode(b["md5sum"]).hex()); break
' "$key" 2>/dev/null)
      if [ -z "$b64" ]; then echo "no-checksum-published"; return 0; fi
      got=$(hash_file md5 "$path")
      if [ "$b64" = "$got" ]; then echo "md5-ok"; return 0; fi
      echo "md5-MISMATCH"; return 1 ;;
    *) echo "not-checked"; return 0 ;;
  esac
}

ARIA2C=""
for c in "$(command -v aria2c 2>/dev/null)" /opt/homebrew/bin/aria2c /usr/local/bin/aria2c; do
  if [ -n "$c" ] && [ -x "$c" ]; then ARIA2C="$c"; break; fi
done

mirror_uris() {
  # Kiwix publishes a metalink (.meta4) per file listing every mirror; print them best first.
  curl -sfL -m 60 "$1.meta4" 2>/dev/null | python3 -c '
import re,sys
d=sys.stdin.read()
u=re.findall(r"<url[^>]*priority=\"(\d+)\"[^>]*>([^<]+)</url>",d)
for p,x in sorted(u,key=lambda t:int(t[0])): print(x.strip())
' 2>/dev/null
}

fetch() {
  # $1 url $2 part path $3 resume (yes/no). Without a known size, restart from scratch.
  if [ "${3:-yes}" != "yes" ]; then rm -f "$2"; fi
  if [ -n "$ARIA2C" ] && [ "${3:-yes}" = "yes" ]; then
    # Several connections spread over every mirror; -c continues a partial file from any downloader.
    local uris; uris=$(mirror_uris "$1")
    [ -z "$uris" ] && uris="$1"
    log "aria2c over $(echo "$uris" | wc -l | tr -d ' ') mirror(s)"
    # shellcheck disable=SC2086
    "$ARIA2C" -c -x 8 -s 8 -j 1 -k 4M --file-allocation=none --auto-file-renaming=false \
      --allow-overwrite=true --max-tries=12 --retry-wait=15 --lowest-speed-limit=10K \
      --summary-interval=300 --console-log-level=warn \
      -d "$(dirname "$2")" -o "$(basename "$2")" $uris >> "$LOG" 2>&1
    local rc=$?
    rm -f "$2.aria2"
    [ $rc -eq 0 ] && return 0
    log "aria2c exited $rc; falling back to curl"
  fi
  # (no bash arrays: macOS bash 3.2 with set -u fails on empty ones)
  local cflag="-C"
  if [ "${3:-yes}" != "yes" ]; then cflag="--no-progress-meter"; fi
  curl -L --fail --retry 12 --retry-delay 15 --retry-all-errors $cflag $( [ "$cflag" = "-C" ] && echo - ) \
    --connect-timeout 30 --speed-limit 1024 --speed-time 120 \
    -o "$2" "$1" >> "$LOG" 2>&1
}

download_one() {
  local dest="$1" file="$2" url="$3" bytes="$4" check="$5" group="$6" note="$7" fb_url="$8" fb_file="$9" fb_bytes="${10}"
  local dir="$BASE/$dest"
  mkdir -p "$dir"
  local final="$dir/$file"
  local part="$final.part"

  if [ -f "$final" ]; then
    local st
    st=$(awk -F '\t' -v f="$file" '$1==f {print $4}' "$STATUS" 2>/dev/null | tail -1)
    case "$st" in
      sha256-ok|md5-ok|no-checksum-published|not-checked)
        log "skip $file (already verified: $st)"; return 0 ;;
    esac
    log "verify existing $file"
    local v; v=$(verify "$final" "$url" "$check"); local rc=$?
    if [ $rc -eq 0 ]; then
      set_status "$file" "done" "$(filesize "$final")" "$v" "$note"
      log "ok $file $v"
      return 0
    fi
    log "existing $file failed verification ($v); re-downloading"
    rm -f "$final"
  fi

  local code
  code=$(http_code "$url")
  if [ "$code" != "200" ] && [ -n "$fb_url" ]; then
    log "$file not available (HTTP $code); trying fallback $fb_file"
    # If a previous fallback already completed, keep it.
    if [ -f "$dir/$fb_file" ]; then
      local v; v=$(verify "$dir/$fb_file" "$fb_url" "$check"); local rc=$?
      if [ $rc -eq 0 ]; then
        set_status "$fb_file" "done" "$(filesize "$dir/$fb_file")" "$v" "fallback for $file (latest build not mirrored)"
        log "fallback $fb_file already present: $v"
        set_status "$file" "unavailable" "0" "not-downloaded" "HTTP $code; using $fb_file"
        return 0
      fi
    fi
    set_status "$file" "unavailable" "0" "not-downloaded" "HTTP $code at $(date '+%Y-%m-%d'); fallback $fb_file"
    url="$fb_url"; file="$fb_file"; final="$dir/$file"; part="$final.part"; bytes="$fb_bytes"
    note="fallback because latest build was not available"
    code=$(http_code "$url")
  fi
  if [ "$code" != "200" ]; then
    log "SKIP $file: HTTP $code"
    set_status "$file" "failed" "0" "not-downloaded" "HTTP $code"
    return 1
  fi

  local expect
  expect=$(remote_size "$url")
  log "start $file expect=${expect:-unknown} have=$(filesize "$part")"
  set_status "$file" "downloading" "$(filesize "$part")" "pending" "$note"

  local attempt=0
  while [ $attempt -lt 8 ]; do
    attempt=$((attempt+1))
    if [ -n "$expect" ] && [ "$(filesize "$part")" = "$expect" ]; then break; fi
    if [ -n "$expect" ]; then fetch "$url" "$part" yes; else fetch "$url" "$part" no; fi
    local rc=$?
    local have; have=$(filesize "$part")
    if [ $rc -eq 0 ] && { [ -z "$expect" ] || [ "$have" = "$expect" ]; }; then
      break
    fi
    log "attempt $attempt for $file ended rc=$rc size=$have expect=${expect:-unknown}"
    # curl exit 33: server does not support resume. Restart.
    if [ $rc -eq 33 ]; then rm -f "$part"; fi
    sleep 20
  done

  if [ ! -f "$part" ]; then
    set_status "$file" "failed" "0" "not-downloaded" "no data"
    log "FAILED $file"
    return 1
  fi
  local have; have=$(filesize "$part")
  if [ -n "$expect" ] && [ "$have" != "$expect" ]; then
    set_status "$file" "incomplete" "$have" "pending" "expected $expect"
    log "INCOMPLETE $file $have / $expect"
    return 1
  fi

  log "verifying $file ($have bytes)"
  local v; v=$(verify "$part" "$url" "$check"); local rc=$?
  if [ $rc -ne 0 ]; then
    log "CHECKSUM FAILED $file ($v); removing partial and retrying once from scratch"
    rm -f "$part"
    fetch "$url" "$part" no
    v=$(verify "$part" "$url" "$check"); rc=$?
    if [ $rc -ne 0 ]; then
      mv -f "$part" "$final.bad" 2>/dev/null
      set_status "$file" "checksum-failed" "$have" "$v" "$note"
      log "FAILED checksum $file"
      return 1
    fi
  fi
  mv -f "$part" "$final"
  set_status "$file" "done" "$(filesize "$final")" "$v" "$note"
  log "done $file $(filesize "$final") bytes $v"
  return 0
}

log "=== downloader start pid $$ ==="
# free space guard: need listed remaining bytes + 10%
python3 - "$BASE" "$SRC" >> "$LOG" 2>&1 << 'PY'
import os, sys, shutil
base, src = sys.argv[1], sys.argv[2]
need = 0
for line in open(src):
    if line.startswith("#") or not line.strip():
        continue
    p = line.rstrip("\n").split("\t")
    dest, name, size = p[0], p[1], int(p[3] or 0)
    path = os.path.join(base, dest, name)
    if os.path.exists(path):
        continue
    part = path + ".part"
    have = os.path.getsize(part) if os.path.exists(part) else 0
    need += max(size - have, 0)
free = shutil.disk_usage(base).free
print(f"space check: remaining download ~{need/1e9:.1f} GB, free {free/1e9:.1f} GB")
if free < need * 1.10:
    print("ERROR: not enough free space for the remaining downloads plus 10% headroom")
    sys.exit(2)
PY
if [ $? -ne 0 ]; then log "stopping: space check failed"; exit 2; fi

tab=$(printf '\t')
while IFS="$tab" read -r dest file url bytes check group note fb_url fb_file fb_bytes; do
  case "$dest" in ""|\#*) continue ;; esac
  download_one "$dest" "$file" "$url" "$bytes" "$check" "$group" "$note" "$fb_url" "$fb_file" "$fb_bytes"
done < "$SRC"

python3 "$BASE/tools/write_manifest.py" "$BASE" >> "$LOG" 2>&1 || true
log "=== downloader finished ==="
