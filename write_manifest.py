#!/usr/bin/env python3
"""Write MANIFEST.md and manifest.json for the offline library."""
import json, os, sys, datetime

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from offline_config import offline_base

base = sys.argv[1] if len(sys.argv) > 1 else offline_base()
src = os.path.join(base, "tools", "sources.tsv")
status_path = os.path.join(base, "logs", "status.tsv")

status = {}
if os.path.exists(status_path):
    for line in open(status_path):
        p = line.rstrip("\n").split("\t")
        if len(p) >= 4:
            status[p[0]] = {"state": p[1], "bytes": p[2], "checksum": p[3], "note": p[4] if len(p) > 4 else "", "updated": p[5] if len(p) > 5 else ""}

rows = []
for line in open(src):
    if line.startswith("#") or not line.strip():
        continue
    p = line.rstrip("\n").split("\t")
    while len(p) < 10:
        p.append("")
    dest, name, url, size, check, group, note, fb_url, fb_file, fb_bytes = p[:10]
    path = os.path.join(base, dest, name)
    actual = os.path.getsize(path) if os.path.exists(path) else 0
    part = path + ".part"
    partial = os.path.getsize(part) if os.path.exists(part) else 0
    st = status.get(name, {})
    used_file = name
    used_url = url
    # fallback recorded separately
    if fb_file and not os.path.exists(path) and os.path.exists(os.path.join(base, dest, fb_file)):
        used_file = fb_file
        used_url = fb_url
        path = os.path.join(base, dest, fb_file)
        actual = os.path.getsize(path)
        st = status.get(fb_file, st)
    state = st.get("state") or ("done" if actual else ("partial" if partial else "queued"))
    rows.append({
        "file": used_file,
        "requested_file": name,
        "path": path if actual else os.path.join(base, dest, name),
        "source_url": used_url,
        "expected_bytes": int(size or 0),
        "bytes_on_disk": actual or partial,
        "group": group,
        "state": state,
        "checksum_status": st.get("checksum", "pending"),
        "note": note,
        "updated": st.get("updated", ""),
        "date": datetime.datetime.fromtimestamp(os.path.getmtime(path)).isoformat(timespec="seconds") if actual and os.path.exists(path) else "",
    })

doc = {
    "generated": datetime.datetime.now().isoformat(timespec="seconds"),
    "base": base,
    "files": rows,
}
with open(os.path.join(base, "manifest.json"), "w") as f:
    json.dump(doc, f, indent=2)

def gb(n):
    return f"{n/1e9:.2f} GB" if n else ""

lines = [
    "# Offline library manifest",
    "",
    f"Generated: {doc['generated']} (local time)",
    "",
    f"Base: `{base}`",
    "",
    "| File | Group | State | Size on disk | Checksum | Source |",
    "|---|---|---|---|---|---|",
]
for r in rows:
    lines.append(f"| {r['file']} | {r['group']} | {r['state']} | {gb(r['bytes_on_disk'])} | {r['checksum_status']} | {r['source_url']} |")
lines.append("")
with open(os.path.join(base, "MANIFEST.md"), "w") as f:
    f.write("\n".join(lines) + "\n")
print("manifest written", len(rows), "rows")
