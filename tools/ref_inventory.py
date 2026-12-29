"""Inventario agregado das referencias de terceiros (somente leitura). Uso: ref_inventory.py <dir_com_packs> [...] > docs/REFERENCIAS_INVENTARIO.json
Nao copia nem redistribui arquivos das referencias: apenas contagens por pack/pasta/extensao."""
import sys, os, json, collections
out = {}
for base in sys.argv[1:]:
    for pack in sorted(os.listdir(base)):
        root = os.path.join(base, pack)
        if not os.path.isdir(root): continue
        ext, top, n, size = collections.Counter(), collections.Counter(), 0, 0
        for r, _, fs in os.walk(root):
            for f in fs:
                p = os.path.join(r, f); rel = os.path.relpath(p, root).split(os.sep)
                ext[os.path.splitext(f)[1].lower() or "(sem)"] += 1; top[rel[0] if len(rel) > 1 else "(raiz)"] += 1
                n += 1; size += os.path.getsize(p)
        out[pack] = {"arquivos": n, "bytes": size, "extensoes": dict(ext.most_common()), "pastas": dict(top.most_common())}
print(json.dumps(out, indent=1, ensure_ascii=False))
