"""Gera pack/ (v0.2.0) a partir dos arquivos oficiais da Mojang (bedrock-samples).
Uso: python3 tools/gen_pack.py <bedrock-samples>/resource_pack <saida pack/>
Fonte pinada: Mojang/bedrock-samples 8f675ac1018d3c170a8cc1027421275c7867ad2b
Requer Pillow (so para texturas). Nenhum arquivo de packs de terceiros e usado.
"""
import sys, os, re, json, shutil, glob, struct, zlib
sys.path.insert(0, os.path.dirname(__file__))
import jsonc, simplify as simp, avalon_art
from PIL import Image

PACK_VERSION = [0, 3, 0]
MIN_ENGINE = [1, 20, 0]  # NAO verificado contra a versao do jogo; v0.1.0 importou no aparelho-alvo (ver docs/COMPATIBILIDADE.md)
UUID_PACK = "5f2b8c1e-3d47-4a9b-9c60-7e1a4d2f8b13"
UUID_MOD = "a94d7e30-1c5b-4f82-b3e6-0d8c2a7f5e49"
FREEZE_TICKS = 1000000
# agua: fog de agua (nao e fog de ceu). Vanilla: fim 60 + transicao escura de 30 s.
WATER_START, WATER_END = 32.0, 128.0
WATER_OPACITY = 0.4  # vanilla 0.65 em biomes_client.json (semantica = opacidade, nao verificada em jogo)
TOOL_KINDS = {"sword": "sword", "pickaxe": "pickaxe", "axe": "axe", "shovel": "shovel", "hoe": "hoe"}
TOOL_MATS = ("wood", "stone", "copper", "iron", "gold", "diamond", "netherite")
TOOLS = [(f"{m}_{t}", t, m) for m in TOOL_MATS for t in TOOL_KINDS]
# simplificacao seletiva SEM mudar tamanho: (regex do nome, cores, grupos, suavizar). Alfa preservado exatamente.
SIMPLIFY = [
    (r"^(dirt|coarse_dirt)$", 4, None, True), (r"^gravel$", 4, None, True),  # stone.png ja tem 4 cores: nao alterada
    (r"^cobblestone$", 4, None, False), (r"^grass_top$", 5, None, True), (r"^grass_side$", 4, "mask", False),
    (r"^grass_side_carried$", 4, None, False), (r"^planks_.*$", 4, None, False),
    (r"^log_.*$", 4, None, False), (r"^leaves_.*$", 3, "mask", False),
    (r"^(tallgrass|fern|fern_carried|tallgrass_carried|double_plant_grass_.*|vine|vine_carried)$", 3, None, False),
]
SUBPACKS = {  # nome -> (rotulo, texturas simplificadas, ferramentas Avalon)  [nomes de pasta mantidos desde a v0.2.0]
    "texturas_leves": ("Texturas simplificadas (mesmo tamanho)", True, False),
    "ferramentas_pequenas": ("Ferramentas Avalon (menores)", False, True),
    "texturas_leves_ferramentas_pequenas": ("Texturas simplificadas + Ferramentas Avalon", True, True),
}

def wjson(path, obj):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w", encoding="utf-8", newline="\n") as f:
        json.dump(obj, f, indent=2, ensure_ascii=False); f.write("\n")

def particle(src):
    """Emissor que nunca ativa e nao cria particulas (max_particles 0); identifier e render params preservados."""
    d = jsonc.load(src)["particle_effect"]["description"]
    return {"format_version": "1.10.0", "particle_effect": {
        "description": {"identifier": d["identifier"], "basic_render_parameters": d["basic_render_parameters"]},
        "components": {"minecraft:emitter_lifetime_expression": {"activation_expression": 0, "expiration_expression": 1},
                       "minecraft:emitter_rate_manual": {"max_particles": 0}}}}

def water_fog(src):
    d = jsonc.load(src)
    w = d["minecraft:fog_settings"]["distance"].get("water")
    if not w: return None
    w.update(fog_start=WATER_START, fog_end=WATER_END, render_distance_type="fixed")
    if "transition_fog" in w:  # sem rampa escura inicial: o fog ja comeca no valor final
        w["transition_fog"]["init_fog"].update(fog_start=WATER_START, fog_end=WATER_END)
        w["transition_fog"].update(min_percent=1.0, mid_percent=1.0)
    return d

def flipbook(src):
    out = []
    for e in jsonc.load(src):
        e["ticks_per_frame"] = FREEZE_TICKS
        if "frames" in e: e["frames"] = e["frames"][:1]
        if "blend_frames" in e or "frames" in e: e["blend_frames"] = False
        out.append(e)
    return out

def biomes(src):
    d = jsonc.load(src)
    for b in d["biomes"].values():
        if "water_surface_transparency" in b: b["water_surface_transparency"] = WATER_OPACITY
    return d

def save_png(im, path):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    im.save(path, "PNG", optimize=True)

def clear_png(src, dst):  # mesmo tamanho, 100% transparente (neutraliza particulas fixas do motor que usam o atlas)
    im = Image.open(src); save_png(Image.new("RGBA", im.size, (0, 0, 0, 0)), dst)

def simplified(src, dst):
    name = os.path.splitext(os.path.basename(src))[0]
    for rx, n, g, sm in SIMPLIFY:
        if re.match(rx, name):
            os.makedirs(os.path.dirname(dst), exist_ok=True)
            simp.simplify(Image.open(src), n, g, sm).save(dst, "TGA" if dst.endswith(".tga") else "PNG")
            return True
    return False

def icon(path):
    raw = b"".join(b"\x00" + bytes([40, 40, 40]) * 64 for _ in range(64))
    def ch(t, b): c = struct.pack(">I", len(b)) + t + b; return c + struct.pack(">I", zlib.crc32(t + b))
    open(path, "wb").write(b"\x89PNG\r\n\x1a\n" + ch(b"IHDR", struct.pack(">IIBBBBB", 64, 64, 8, 2, 0, 0, 0)) + ch(b"IDAT", zlib.compress(raw, 9)) + ch(b"IEND", b""))

def main(ref, out):
    if os.path.isdir(out): shutil.rmtree(out)
    n = 0
    for f in sorted(glob.glob(ref + "/particles/*.json")):
        wjson(f"{out}/particles/{os.path.basename(f)}", particle(f)); n += 1
    ntex = 0
    for f in sorted(glob.glob(ref + "/textures/particle/*.png")):
        clear_png(f, f"{out}/textures/particle/{os.path.basename(f)}"); ntex += 1
    wjson(f"{out}/textures/flipbook_textures.json", flipbook(ref + "/textures/flipbook_textures.json"))
    nf = 0
    for f in sorted(glob.glob(ref + "/fogs/*.json")):
        d = water_fog(f)
        if d: wjson(f"{out}/fogs/{os.path.basename(f)}", d); nf += 1
    wjson(f"{out}/biomes_client.json", biomes(ref + "/biomes_client.json"))
    srcs = sorted(f for f in glob.glob(ref + "/textures/blocks/*.*") if f.endswith((".png", ".tga")) and not re.search(r"_(mers|normal|heightmap)\.", f))
    for sp, (_, want_blocks, want_tools) in SUBPACKS.items():
        if want_blocks:
            nb = sum(simplified(f, f"{out}/subpacks/{sp}/textures/blocks/{os.path.basename(f)}") for f in srcs)
        if want_tools:
            for fname, t, m in TOOLS: save_png(avalon_art.render(t, m), f"{out}/subpacks/{sp}/textures/items/{fname}.png")
    wjson(f"{out}/manifest.json", {
        "format_version": 2,
        "header": {"name": "Avalon Bedrock Optimizer", "description": "Sem particulas, animacoes congeladas, agua clara. Subpacks: texturas simplificadas e ferramentas Avalon.",
                   "uuid": UUID_PACK, "version": PACK_VERSION, "min_engine_version": MIN_ENGINE},
        "modules": [{"type": "resources", "description": "Avalon Bedrock Optimizer", "uuid": UUID_MOD, "version": PACK_VERSION}],
        "subpacks": [{"folder_name": k, "name": v[0], "memory_tier": 0} for k, v in SUBPACKS.items()]})
    icon(f"{out}/pack_icon.png")
    print(f"particles={n} particle_textures={ntex} water_fogs={nf} simplified_blocks={nb} tools={len(TOOLS)}")

if __name__ == "__main__": main(sys.argv[1], sys.argv[2])
