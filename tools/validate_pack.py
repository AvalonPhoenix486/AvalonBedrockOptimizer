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
    if s["folder_name"] != "vanilla" and not os.path.isdir(f"{PACK}/subpacks/{s['folder_name']}/textures"): E(f"subpack sem textures: {s['folder_name']}")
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
import gen_pack as G, ore_outline as OO
def img(f): return Image.open(f"{PACK}/{f}")
CONTRATO = ["vanilla", "texturas_leves", "texturas_leves_minerios", "minerios"]  # contrato estavel (docs/SUBPACKS.md)
if names != CONTRATO: E(f"subpacks fora do contrato estavel: {names}")
for f in files:
    if not f.endswith((".png", ".tga")) or f == "pack_icon.png": continue
    if f.startswith("textures/particle/") and img(f).convert("RGBA").getchannel("A").getextrema() != (0, 0): E(f"{f}: nao esta transparente")
    if "textures/items/" in f: E(f"{f}: ferramentas/itens devem ser as originais (sem override)")
    if f.startswith("textures/blocks/") or f.startswith("textures/terrain"): E(f"{f}: texturas de bloco so em subpacks")
sp_files = {n: sorted(f.split("/", 2)[2] for f in files if f.startswith(f"subpacks/{n}/")) for n in names}
for n, fl in sp_files.items():
    if any(not (x.startswith("textures/") or x == "LEIA-ME.txt") for x in fl): E(f"{n}: so textures/ (e LEIA-ME no vanilla) e permitido")
if sp_files.get("vanilla") != ["LEIA-ME.txt"]: E("vanilla deve conter apenas LEIA-ME.txt")
tb = lambda n: [x for x in sp_files.get(n, []) if x.startswith("textures/blocks/")]
if sorted(tb("texturas_leves")) != sorted(tb("texturas_leves_minerios")): E("Performance e Performance+Minerios devem ter os mesmos arquivos")
if any(not x.endswith("_ore.png") for x in tb("minerios")) or len(tb("minerios")) != 18: E("Visual deve conter somente os 18 minerios")
gold = {"textures/blocks/" + n for n in open(os.path.join(os.path.dirname(__file__), "..", "tests", "golden", "v020_lite_files.txt")).read().split()}
miss = gold - set(tb("texturas_leves"))
if miss: E(f"Performance perdeu {len(miss)} arquivos 8x8 da v0.2.0: {sorted(miss)[:5]}")
if REF:
    B = os.path.join(REF, "textures", "blocks")
    ore_rel = {"textures/blocks/" + os.path.relpath(x, B).replace(os.sep, "/") for x in __import__("glob").glob(B + "/**/*_ore.png", recursive=True)}
    for n in names:
        for x in tb(n):
            rel = x[len("textures/blocks/"):]; off = os.path.join(B, rel); got = Image.open(f"{PACK}/subpacks/{n}/{x}").convert("RGBA")
            if not os.path.isfile(off): E(f"{n}/{x}: sem correspondente oficial"); continue
            vi = Image.open(off).convert("RGBA"); w, h = vi.size; is_ore = x in ore_rel
            if n == "minerios":
                if got.size != vi.size: E(f"{n}/{x}: Visual deve manter {vi.size}")
                if [p[3] for p in got.getdata()] != [p[3] for p in vi.getdata()]: E(f"{n}/{x}: alfa alterado")
                r = OO.process(vi, Image.open(os.path.join(B, ("deepslate/deepslate.png" if os.path.basename(rel).startswith("deepslate_") else "netherrack.png" if os.path.basename(rel) in ("nether_gold_ore.png", "quartz_ore.png") else "stone.png"))))
                if list(got.getdata()) != list(r["o16_out"].getdata()): E(f"{n}/{x}: difere do contorno 16x16 esperado")
                ch = [p for p, a in zip(got.getdata(), vi.getdata()) if p != a]
                if not ch or len({p[:3] for p in ch}) != 1: E(f"{n}/{x}: contorno ausente ou com varias cores")
                if any(vi.getpixel(q) != got.getpixel(q) for q in r["mask16"]): E(f"{n}/{x}: pixels de minerio alterados")
                continue
            if got.size != (w // 2, h // 2): E(f"{n}/{x}: tamanho {got.size} != {(w // 2, h // 2)} (8x8 efetivo)"); continue
            if is_ore:
                base = ("deepslate/deepslate.png" if os.path.basename(rel).startswith("deepslate_") else "netherrack.png" if os.path.basename(rel) in ("nether_gold_ore.png", "quartz_ore.png") else "stone.png")
                r = OO.process(vi, Image.open(os.path.join(B, base)))
                if list(got.getdata()) != list(r["o8_out" if n.endswith("minerios") else "o8"].getdata()): E(f"{n}/{x}: minerio 8x8 difere do esperado")
                if len(r["mask8"]) < 5: E(f"{n}/{x}: fragmentos minerais perdidos no 8x8")
                continue
            if list(got.getdata()) != list(G.halve(vi).getdata()): E(f"{n}/{x}: difere de halve(oficial)")
            # propriedades independentes de halve(): alfa e RGB de alfa 0
            sv, sg = vi.load(), got.load()
            for yy in range(h // 2):
                for xx in range(w // 2):
                    c = [sv[2 * xx + i, 2 * yy + j] for i in (0, 1) for j in (0, 1)]
                    if all(p[3] in (0, 255) for p in c):
                        on = sum(p[3] == 255 for p in c)
                        if sg[xx, yy][3] != (255 if on >= 2 else 0): E(f"{n}/{x}: alfa/mascara de tinta alterado em ({xx},{yy})"); break
                    if sg[xx, yy][:3] == (0, 0, 0) and sg[xx, yy][3] == 0 and any(p[3] == 0 and p[:3] != (0, 0, 0) for p in c) and sum(p[3] == 0 for p in c) >= 2: E(f"{n}/{x}: RGB de alfa 0 zerado em ({xx},{yy}) (regressao da grama)"); break
                else: continue
                break
            if rel == "grass_side.tga":  # lateral: terra (alfa 0) mantem cor; grama (alfa 255) mantem mascara
                dv = [p[:3] for p in vi.getdata() if p[3] == 0]; dg = [p[:3] for p in got.getdata() if p[3] == 0]
                mv = [sum(c[k] for c in dv) / len(dv) for k in range(3)]; mg = [sum(c[k] for c in dg) / len(dg) for k in range(3)]
                if max(abs(a - b) for a, b in zip(mv, mg)) > 12: E(f"{n}/{x}: cor media da terra mudou {mv} -> {mg}")
                if not any(p[3] == 255 for p in got.getdata()): E(f"{n}/{x}: sem mascara de grama")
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
