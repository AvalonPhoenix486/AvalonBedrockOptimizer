"""Validacao estatica do pack e do .mcpack. Uso: validate_pack.py <pack/> <arquivo.mcpack>. Saida !=0 se falhar.
Nao substitui teste no Minecraft/dispositivo."""
import sys, os, re, json, uuid, zipfile
sys.path.insert(0, os.path.dirname(__file__))
import jsonc
PACK, MCPACK = sys.argv[1], sys.argv[2]
errs = []
bad = set()
def E(m): errs.append(m)
def ok_uuid(u):
    try: x = uuid.UUID(u); return x.version == 4 and str(x) == u.lower()
    except Exception: return False
BAD = re.compile(r"(\.DS_Store|Thumbs\.db|\.tmp$|\.bak|\.new$|~$|\.orig$|\.git)")

files = sorted(os.path.relpath(os.path.join(r, f), PACK).replace(os.sep, "/") for r, _, fs in os.walk(PACK) for f in fs)
for f in files:
    if BAD.search(f): E(f"arquivo indesejado: {f}")
    if f.endswith(".json"):
        try: json.load(open(os.path.join(PACK, f), encoding="utf-8"))  # estrito: sem comentarios/virgulas finais
        except Exception as e: E(f"JSON invalido {f}: {e}"); bad.add(f)
# manifest
m = json.load(open(f"{PACK}/manifest.json"))
h = m["header"]
if m.get("format_version") != 2: E("format_version != 2")
for k in ("name", "description", "uuid", "version", "min_engine_version"):
    if k not in h: E(f"header sem {k}")
uu = [h["uuid"]] + [x["uuid"] for x in m["modules"]]
if not all(ok_uuid(u) for u in uu): E("UUID invalido (precisa v4 minusculo)")
if len(set(uu)) != len(uu): E("UUIDs repetidos")
for v in (h["version"], h["min_engine_version"]) + tuple(x["version"] for x in m["modules"]):
    if not (len(v) == 3 and all(isinstance(i, int) and i >= 0 for i in v)): E(f"versao invalida {v}")
if [x["type"] for x in m["modules"]] != ["resources"]: E("modulos devem ser apenas 'resources'")
if "dependencies" in m: E("dependencias externas nao permitidas na v1")
if not os.path.isfile(f"{PACK}/pack_icon.png"): E("pack_icon.png ausente")
# subpacks
sp = m.get("subpacks", [])
names = [s["folder_name"] for s in sp]
if len(set(names)) != len(names) or len({s["name"] for s in sp}) != len(sp): E("subpacks duplicados")
for s in sp:
    if not os.path.isdir(f"{PACK}/subpacks/{s['folder_name']}/fogs"): E(f"subpack sem fogs: {s['folder_name']}")
for d in os.listdir(f"{PACK}/subpacks") if os.path.isdir(f"{PACK}/subpacks") else []:
    if d not in names: E(f"pasta de subpack nao declarada: {d}")
# fog
ends = {}
for f in files:
    if f in bad: continue
    if "/fogs/" in f or f.startswith("fogs/"):
        d = json.load(open(f"{PACK}/{f}"))["minecraft:fog_settings"]
        idf = d["description"]["identifier"]
        if not idf.startswith("minecraft:fog_"): E(f"{f}: identificador fog inesperado")
        for k, v in d["distance"].items():
            if "fog_start" in v and "fog_end" in v and v["fog_start"] >= v["fog_end"] and v["fog_end"] != 0: E(f"{f}:{k} start>=end")
            if k == "air": ends.setdefault(f.split("/")[1], set()).add(v["fog_end"])
for sp_, e in ends.items():
    if len(e) != 1: E(f"{sp_}: fog_end do ar inconsistente {e}")
if sorted(ends) != sorted(names) : E(f"fog de ar ausente em subpacks: {sorted(ends)} vs {names}")
want = {"fog_2": 32.0, "fog_3": 48.0, "fog_4": 64.0}
for s_, e in ends.items():
    if e != {want[s_]}: E(f"{s_} fog_end esperado {want[s_]}, obtido {e}")
# particulas
ids = set()
for f in files:
    if f.startswith("particles/") and f not in bad:
        p = json.load(open(f"{PACK}/{f}"))["particle_effect"]["description"]
        if p["identifier"] in ids: E(f"particula duplicada {p['identifier']}")
        ids.add(p["identifier"])
        if not p["identifier"].startswith("minecraft:"): E(f"{f}: identificador")
        t = p["basic_render_parameters"]
        if "texture" not in t or "material" not in t: E(f"{f}: render params")
# flipbook
fb = json.load(open(f"{PACK}/textures/flipbook_textures.json"))
tiles = set()
for e in fb:
    if "flipbook_texture" not in e or "atlas_tile" not in e: E("flipbook sem chaves")
    if e.get("ticks_per_frame", 0) < 100000: E(f"flipbook nao congelado: {e['atlas_tile']}")
    if len(e.get("frames", [0])) != 1: E(f"flipbook com varios frames: {e['atlas_tile']}")
    k = (e["atlas_tile"], e.get("atlas_index"), e.get("atlas_tile_variant"))
    if k in tiles: E(f"flipbook duplicado {k}")
    tiles.add(k)
# mcpack
with zipfile.ZipFile(MCPACK) as z:
    if z.testzip() is not None: E("zip corrompido")
    zn = sorted(z.namelist())
    if zn != files: E(f"conteudo do mcpack difere de pack/ ({len(zn)} vs {len(files)})")
    if "manifest.json" not in zn: E("manifest.json fora da raiz")
    if any(n.startswith("/") or ".." in n.split("/") or "\\" in n for n in zn): E("caminho inseguro no zip")
print(f"arquivos={len(files)} particulas={len(ids)} flipbook={len(fb)} subpacks={names}")
if errs:
    print("FALHAS:"); [print(" -", x) for x in errs]; sys.exit(1)
print("VALIDACAO ESTATICA OK")
