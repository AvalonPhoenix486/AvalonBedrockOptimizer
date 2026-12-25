"""Validacao estatica do pack e do .mcpack. Uso: validate_pack.py <pack/> <arquivo.mcpack>. Saida !=0 se falhar.
Nao substitui teste no Minecraft/dispositivo."""
import sys, os, re, json, uuid, zipfile
sys.path.insert(0, os.path.dirname(__file__))
import jsonc
PACK, MCPACK = sys.argv[1], sys.argv[2]
REF = sys.argv[3] if len(sys.argv) > 3 else None  # resource_pack oficial (opcional): ativa comparacoes com o original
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
    if not os.path.isdir(f"{PACK}/subpacks/{s['folder_name']}/textures"): E(f"subpack sem textures: {s['folder_name']}")
for d in os.listdir(f"{PACK}/subpacks") if os.path.isdir(f"{PACK}/subpacks") else []:
    if d not in names: E(f"pasta de subpack nao declarada: {d}")
# fog de agua (so a secao water; ceu/clima ficam vanilla)
for f in files:
    if f.startswith("fogs/") and f not in bad:
        d = json.load(open(f"{PACK}/{f}"))["minecraft:fog_settings"]
        if not d["description"]["identifier"].startswith("minecraft:fog_"): E(f"{f}: identificador fog inesperado")
        for k in ("air", "weather"):  # ceu/clima = vanilla (gerados do oficial; aqui so barra os valores da v0.1.0)
            if d["distance"].get(k, {}).get("fog_end") in (32.0, 48.0, 64.0, 28.8, 43.2, 57.6): E(f"{f}:{k} parece fog curto da v0.1.0")
        w = d["distance"].get("water", {})
        if w.get("fog_end") != 128.0 or w.get("fog_start") != 32.0: E(f"{f}: fog de agua inesperado")
if any(f.startswith("subpacks/") and "/fogs/" in f for f in files): E("fog em subpack: removido na v0.2.0")
# biomes_client
bc = json.load(open(f"{PACK}/biomes_client.json"))["biomes"]
if any(v.get("water_surface_transparency", 0.4) != 0.4 for v in bc.values()): E("biomes_client: opacidade de agua inconsistente")
# particulas: todas neutralizadas
ids = set()
for f in files:
    if f.startswith("particles/") and f not in bad:
        pe = json.load(open(f"{PACK}/{f}"))["particle_effect"]; p = pe["description"]
        if p["identifier"] in ids: E(f"particula duplicada {p['identifier']}")
        ids.add(p["identifier"])
        if not p["identifier"].startswith("minecraft:"): E(f"{f}: identificador")
        t = p["basic_render_parameters"]
        if "texture" not in t or "material" not in t: E(f"{f}: render params")
        if pe["components"].get("minecraft:emitter_rate_manual", {}).get("max_particles") != 0: E(f"{f}: max_particles != 0")
# imagens
from PIL import Image
def img(f): return Image.open(f"{PACK}/{f}")
for f in files:
    if not f.endswith((".png", ".tga")) or f == "pack_icon.png": continue
    im = img(f)
    if f.startswith("textures/particle/") and im.convert("RGBA").getchannel("A").getextrema() != (0, 0): E(f"{f}: nao esta transparente")
    if "/textures/blocks/" in f:
        if im.size != (16, 16): E(f"{f}: textura simplificada deve manter 16x16")
        bm = im.convert("RGBA")
        if f.endswith(".tga") and any(p[3] == 0 and p[:3] == (0, 0, 0) for p in bm.getdata()) and REF is None:
            pass  # sem referencia nao da para distinguir; com REF a regressao da grama e verificada abaixo
        if REF:
            vp = os.path.join(REF, f.split("/", 2)[2]); vi = Image.open(vp).convert("RGBA")
            if vi.size != im.size: E(f"{f}: tamanho difere do oficial")
            elif [p[3] for p in vi.getdata()] != [p[3] for p in bm.getdata()]: E(f"{f}: alfa/mascara difere do oficial (deve ser preservado)")
            elif len(set(bm.getdata())) > len(set(vi.getdata())): E(f"{f}: mais cores que o original")
            # regressao v0.2.0: cor dos pixels de alfa 0 (mascara de tinta) nao pode ser zerada
            z = sum(1 for p in bm.getdata() if p[3] == 0 and p[:3] == (0, 0, 0)); zv = sum(1 for p in vi.getdata() if p[3] == 0 and p[:3] == (0, 0, 0))
            if z > zv: E(f"{f}: cor de pixels com alfa 0 foi zerada (regressao da grama)")
    if "/textures/items/" in f:
        if im.size != (16, 16) or im.mode != "RGBA": E(f"{f}: ferramenta deve ser 16x16 RGBA")
        bb = im.getchannel("A").getbbox()
        if bb is None: E(f"{f}: ferramenta vazia")
        elif not (bb[2] - bb[0] <= 12 and bb[3] - bb[1] <= 12 and 1 <= bb[0] <= 3 and bb[2] <= 15): E(f"{f}: pegada {bb} deve ser <=12x12 e centrada")
        elif any(p[3] not in (0, 255) for p in im.getdata()): E(f"{f}: alfa deve ser 0 ou 255")
sp_files = {n: [f for f in files if f.startswith(f"subpacks/{n}/")] for n in names}
for n, fl in sp_files.items():
    has_b = any("/textures/blocks/" in f for f in fl); has_t = any("/textures/items/" in f for f in fl)
    if (has_b, has_t) != ("texturas_leves" in n, "ferramentas_pequenas" in n): E(f"{n}: conteudo nao corresponde ao nome")
    if has_t and sum("/textures/items/" in f for f in fl) != 35: E(f"{n}: esperado 35 ferramentas")
    if any(f.split("/", 2)[2] not in ("",) and not f.split("/", 2)[2].startswith("textures/") for f in fl): E(f"{n}: so textures/ e permitido")
tb = [f.split("/", 2)[2] for f in sp_files.get("texturas_leves", [])]
if sorted(tb) != sorted(f.split("/", 2)[2] for f in sp_files.get("texturas_leves_ferramentas_pequenas", []) if "/blocks/" in f): E("subpack combinado difere do de texturas")
# cristal oficial: arquivo original intacto no repositorio (hash)
import hashlib
cr = os.path.join(os.path.dirname(os.path.abspath(PACK)), "assets", "official", "avalon_crystal.png")
if os.path.exists(cr):
    if hashlib.sha256(open(cr, "rb").read()).hexdigest() != "f7296df5f606ccfcff1793e4164242f9c9dee0c5ec4bed4f8bf683bdb1c6f989": E("cristal oficial foi alterado!")
else: E("assets/official/avalon_crystal.png ausente")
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
