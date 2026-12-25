"""Compara duas arvores de pack: JSON/outros byte a byte; PNG por pixels (bytes do PNG variam com zlib/Pillow)."""
import sys, os
from PIL import Image
a, b = sys.argv[1:3]
ls = lambda r: sorted(os.path.relpath(os.path.join(d, f), r) for d, _, fs in os.walk(r) for f in fs)
la, lb = ls(a), ls(b)
bad = [f"so em um lado: {x}" for x in set(la) ^ set(lb)]
for f in set(la) & set(lb):
    pa, pb = os.path.join(a, f), os.path.join(b, f)
    if f.endswith((".png", ".tga")):
        ia, ib = Image.open(pa).convert("RGBA"), Image.open(pb).convert("RGBA")
        if ia.size != ib.size or ia.tobytes() != ib.tobytes(): bad.append(f"pixels diferem: {f}")
    elif open(pa, "rb").read() != open(pb, "rb").read(): bad.append(f"bytes diferem: {f}")
print("\n".join(bad) or f"identicos ({len(la)} arquivos)"); sys.exit(1 if bad else 0)
