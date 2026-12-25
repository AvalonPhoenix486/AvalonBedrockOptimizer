"""Gera pack/ (v0.2.0) a partir dos arquivos oficiais da Mojang (bedrock-samples).
Uso: python3 tools/gen_pack.py <bedrock-samples>/resource_pack <saida pack/>
Fonte pinada: Mojang/bedrock-samples 8f675ac1018d3c170a8cc1027421275c7867ad2b
Requer Pillow (so para texturas). Nenhum arquivo de packs de terceiros e usado.
"""
import sys, os, re, json, shutil, glob, struct, zlib
sys.path.insert(0, os.path.dirname(__file__))
import jsonc
from PIL import Image

PACK_VERSION = [0, 2, 0]
MIN_ENGINE = [1, 20, 0]  # NAO verificado contra a versao do jogo; v0.1.0 importou no aparelho-alvo (ver docs/COMPATIBILIDADE.md)
UUID_PACK = "5f2b8c1e-3d47-4a9b-9c60-7e1a4d2f8b13"
UUID_MOD = "a94d7e30-1c5b-4f82-b3e6-0d8c2a7f5e49"
FREEZE_TICKS = 1000000
# agua: fog de agua (nao e fog de ceu). Vanilla: fim 60 + transicao escura de 30 s.
WATER_START, WATER_END = 32.0, 128.0
WATER_OPACITY = 0.4  # vanilla 0.65 em biomes_client.json (semantica = opacidade, nao verificada em jogo)
TOOLS = [f"{m}_{t}" for m in ("wood", "stone", "copper", "iron", "gold", "diamond", "netherite") for t in ("sword", "pickaxe", "axe", "shovel", "hoe")]
TOOL_SCALE = 12  # sprite 16 -> 12 px, centrado em 16x16
# texturas de blocos naturais/vegetacao 16x16 reduzidas a 8x8 (subpack texturas_leves)
LITE = re.compile(r"^(stone|cobblestone|dirt|coarse_dirt|grass_(side|top|path_side|path_top|carried|side_carried|side_snowed)|sand|gravel|netherrack|deepslate.*|cobbled_deepslate|andesite|diorite|granite|log_.*|leaves_.*|tallgrass.*|fern.*|vine|snow|ice|clay|bedrock|end_stone|blackstone|basalt_.*|tuff|calcite|dripstone_block|moss_block|soul_sand|soul_soil|mud|mycelium_.*|podzol_.*|sandstone_.*|red_sandstone_.*)$")
SUBPACKS = {  # nome -> (blocos, ferramentas)
    "texturas_leves": ("Texturas leves (8x8: terreno e vegetacao)", True, False),
    "ferramentas_pequenas": ("Ferramentas pequenas", False, True),
    "texturas_leves_ferramentas_pequenas": ("Texturas leves + Ferramentas pequenas", True, True),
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

def halve(src, dst):  # mantem a extensao (png/tga): assim o arquivo substitui exatamente o do jogo
    im = Image.open(src).convert("RGBA")
    assert im.size == (16, 16), src
    os.makedirs(os.path.dirname(dst), exist_ok=True)
    im.convert("RGBa").resize((8, 8), Image.BOX).convert("RGBA").save(dst, "TGA" if dst.endswith(".tga") else "PNG")

def shrink_tool(src, dst):
    im = Image.open(src).convert("RGBA"); assert im.size == (16, 16), src
    o = (16 - TOOL_SCALE) // 2
    c = Image.new("RGBA", (16, 16), (0, 0, 0, 0))
    c.paste(im.convert("RGBa").resize((TOOL_SCALE, TOOL_SCALE), Image.NEAREST).convert("RGBA"), (o, o))
    save_png(c, dst)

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
    lite = [os.path.basename(f) for f in srcs if LITE.match(os.path.splitext(os.path.basename(f))[0]) and Image.open(f).size == (16, 16)]
    for sp, (_, want_blocks, want_tools) in SUBPACKS.items():
        if want_blocks:
            for b in lite: halve(f"{ref}/textures/blocks/{b}", f"{out}/subpacks/{sp}/textures/blocks/{b}")
        if want_tools:
            for t in TOOLS: shrink_tool(f"{ref}/textures/items/{t}.png", f"{out}/subpacks/{sp}/textures/items/{t}.png")
    wjson(f"{out}/manifest.json", {
        "format_version": 2,
        "header": {"name": "Avalon Bedrock Optimizer", "description": "Sem particulas, animacoes congeladas, agua clara. Subpacks: texturas leves e ferramentas pequenas. Aparencia simplificada.",
                   "uuid": UUID_PACK, "version": PACK_VERSION, "min_engine_version": MIN_ENGINE},
        "modules": [{"type": "resources", "description": "Avalon Bedrock Optimizer", "uuid": UUID_MOD, "version": PACK_VERSION}],
        "subpacks": [{"folder_name": k, "name": v[0], "memory_tier": 0} for k, v in SUBPACKS.items()]})
    icon(f"{out}/pack_icon.png")
    print(f"particles={n} particle_textures={ntex} water_fogs={nf} lite_blocks={len(lite)} tools={len(TOOLS)}")

if __name__ == "__main__": main(sys.argv[1], sys.argv[2])
