"""Analise estatistica de packs de referencia (somente leitura; nao copia nada). Uso: analyze_ref.py <pack_dir> <vanilla resource_pack>"""
import sys, os, json, glob, collections, re
from PIL import Image
sys.path.insert(0, os.path.dirname(__file__)); import jsonc
P, V = sys.argv[1], sys.argv[2]
def rel(r, f): return os.path.relpath(f, r).replace(os.sep, "/")
files = [rel(P, os.path.join(d, f)) for d, _, fs in os.walk(P) for f in fs]
ext = collections.Counter(os.path.splitext(f)[1].lower() for f in files)
print("arquivos", len(files), dict(ext.most_common(8)))
top = collections.Counter(f.split("/")[0] for f in files); print("topo", dict(top.most_common(14)))
sizes = collections.Counter(); alpha = collections.Counter(); ncol = []
vs = {}
for f in files:
    if f.endswith((".png", ".tga")):
        try: im = Image.open(os.path.join(P, f))
        except Exception: continue
        sizes[im.size] += 1; alpha[im.mode] += 1
        vp = os.path.join(V, f)
        if os.path.exists(vp) and f.startswith("textures/blocks/") and "/" not in f[16:]:
            vi = Image.open(vp); a = im.convert("RGBA"); b = vi.convert("RGBA")
            vs[f] = (vi.size, im.size, len(set(a.getdata())), len(set(b.getdata())))
print("tamanhos (top8)", sizes.most_common(8)); print("modos", dict(alpha))
chg = [(f, v) for f, v in vs.items() if v[0] != v[1]]
print("blocos do pack que existem no vanilla:", len(vs), "| tamanho diferente:", len(chg), "| exemplos", chg[:3])
red = [(f, v[2], v[3]) for f, v in vs.items() if v[2] < v[3]]
print("blocos com menos cores que o vanilla:", len(red), "de", len(vs), "| exemplos (arq, cores pack, cores vanilla):", red[:5])
tool = [f for f in files if re.search(r"textures/items/.*(sword|pickaxe|_axe|shovel|hoe)\.png$", f)]
print("icones de ferramenta no pack:", len(tool), "(raiz+subpacks)")
for f in tool[:3]:
    im = Image.open(os.path.join(P, f)).convert("RGBA"); print(" ", f, im.size, "bbox", im.getchannel("A").getbbox())
sp = [rel(P, d) for d in glob.glob(P + "/subpacks/*")]
for s in sp:
    fs = [f for f in files if f.startswith(s + "/")]
    print("subpack", s, len(fs), dict(collections.Counter(f.split("/")[2] if len(f.split("/")) > 3 else "?" for f in fs).most_common(5)))
m = jsonc.load(P + "/manifest.json"); print("manifest", m["format_version"], m["header"]["min_engine_version"], "caps", m.get("capabilities"), "settings", len(m.get("settings", [])), "subpacks", [(s["folder_name"], s.get("memory_tier", s.get("memory_performance_tier"))) for s in m.get("subpacks", [])][:9])
pa = glob.glob(P + "/particles/*.json"); print("particulas na raiz", len(pa))
mp0 = 0
for f in pa:
    try:
        d = jsonc.load(f)["particle_effect"]["components"]
        if d.get("minecraft:emitter_rate_manual", {}).get("max_particles") == 0: mp0 += 1
    except Exception: pass
print(" com max_particles 0:", mp0)
fb = P + "/textures/flipbook_textures.json"
if os.path.exists(fb): d = jsonc.load(fb); print("flipbook entradas", len(d), "ticks>=1e5:", sum(1 for e in d if e.get("ticks_per_frame", 0) >= 100000))
tt = P + "/textures/terrain_texture.json"
if os.path.exists(tt): d = jsonc.load(tt); print("terrain_texture.json: texture_name", d.get("texture_name"), "tile", d.get("padding"), d.get("num_mip_levels"), "entradas", len(d["texture_data"]))
