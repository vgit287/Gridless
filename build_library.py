#!/usr/bin/env python3
"""Build a Kiwix library.xml listing every complete .zim under zim/."""
import os, sys, uuid, subprocess, datetime
from xml.sax.saxutils import escape

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from offline_config import offline_base

base = sys.argv[1] if len(sys.argv) > 1 else offline_base()
zimdir = os.path.join(base, "zim")
manager = os.path.join(base, "tools", "kiwix-tools", "kiwix-manage")
lib = os.path.join(base, "tools", "library.xml")

zims = sorted(
    os.path.join(zimdir, n) for n in os.listdir(zimdir)
    if n.endswith(".zim") and not n.endswith(".part")
) if os.path.isdir(zimdir) else []

if os.path.exists(lib):
    os.remove(lib)

if os.path.exists(manager) and os.access(manager, os.X_OK):
    for z in zims:
        subprocess.run([manager, lib, "add", z], check=False, stdout=subprocess.DEVNULL)
    print(f"library.xml: {len(zims)} zim files via kiwix-manage")
    sys.exit(0)

# Fallback: minimal library XML. kiwix-serve can read books by path.
books = []
for z in zims:
    bid = str(uuid.uuid5(uuid.NAMESPACE_URL, z))
    books.append(
        f'  <book id="{bid}" path="{escape(z)}" title="{escape(os.path.basename(z))}" '
        f'language="eng" date="{datetime.date.today().isoformat()}" />'
    )
xml = '<?xml version="1.0" encoding="UTF-8"?>\n<library version="20110515">\n' + "\n".join(books) + "\n</library>\n"
open(lib, "w").write(xml)
print(f"library.xml: {len(zims)} zim files (fallback writer)")
