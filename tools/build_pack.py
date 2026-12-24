"""Empacota pack/ em dist/AvalonBedrockOptimizer.mcpack (zip deterministico, manifest na raiz)."""
import sys, os, zipfile, hashlib
SRC = sys.argv[1] if len(sys.argv) > 1 else "pack"
OUT = sys.argv[2] if len(sys.argv) > 2 else "dist/AvalonBedrockOptimizer.mcpack"
os.makedirs(os.path.dirname(OUT), exist_ok=True)
files = sorted(os.path.relpath(os.path.join(r, f), SRC).replace(os.sep, "/") for r, _, fs in os.walk(SRC) for f in fs)
with zipfile.ZipFile(OUT, "w", zipfile.ZIP_DEFLATED, compresslevel=9) as z:
    for rel in files:
        zi = zipfile.ZipInfo(rel, (2026, 1, 1, 0, 0, 0)); zi.compress_type = zipfile.ZIP_DEFLATED; zi.external_attr = 0o644 << 16
        z.writestr(zi, open(os.path.join(SRC, rel), "rb").read())
print(OUT, len(files), "arquivos", os.path.getsize(OUT), "bytes sha256", hashlib.sha256(open(OUT, "rb").read()).hexdigest())
