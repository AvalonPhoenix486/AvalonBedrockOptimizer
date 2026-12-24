"""Gera pack/ a partir dos arquivos oficiais da Mojang (bedrock-samples).
Uso: python3 tools/gen_pack.py <bedrock-samples>/resource_pack <saida pack/>
Fonte pinada: Mojang/bedrock-samples 8f675ac1018d3c170a8cc1027421275c7867ad2b
"""
import sys, os, json, uuid, shutil, glob, struct, zlib
sys.path.insert(0, os.path.dirname(__file__))
import jsonc

PACK_VERSION = [0, 1, 0]
MIN_ENGINE = [1, 20, 0]  # nao verificado contra a versao estavel do Android; ver docs/COMPATIBILIDADE.md
UUID_PACK = "5f2b8c1e-3d47-4a9b-9c60-7e1a4d2f8b13"
UUID_MOD = "a94d7e30-1c5b-4f82-b3e6-0d8c2a7f5e49"
FOGS = {"fog_2": 32, "fog_3": 48, "fog_4": 64}  # chunks -> blocos (2/3/4 * 16)
# particulas mantidas intactas (feedback de jogo): nao geradas -> usa a do jogo
KEEP = {"block_destruct", "block_slide", "breaking_item_icon", "breaking_item_terrain",
        "bubble_column_bubble", "bubble_column_down", "bubble_column_up"}
FREEZE_TICKS = 1000000

def wjson(path, obj):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w", encoding="utf-8", newline="\n") as f:
        json.dump(obj, f, indent=2, ensure_ascii=False); f.write("\n")

def particle(src):
    d = jsonc.load(src)["particle_effect"]["description"]
    return {"format_version": "1.10.0", "particle_effect": {
        "description": {"identifier": d["identifier"],
                        "basic_render_parameters": d["basic_render_parameters"]},
        "components": {
            "minecraft:emitter_rate_instant": {"num_particles": 1},
            "minecraft:emitter_lifetime_once": {"active_time": 0.05},
            "minecraft:emitter_shape_point": {},
            "minecraft:particle_lifetime_expression": {"max_lifetime": 0.05},
            "minecraft:particle_appearance_billboard": {
                "size": [0.001, 0.001], "facing_camera_mode": "lookat_xyz",
                "uv": {"texture_width": 1, "texture_height": 1, "uv": [0, 0], "uv_size": [1, 1]}}}}}

def fog(src, blocks):
    d = jsonc.load(src)
    dist = d["minecraft:fog_settings"]["distance"]
    if not ({"air", "weather"} & set(dist)): return None
    if "air" in dist:
        dist["air"].update(fog_start=round(blocks * 0.6, 1), fog_end=float(blocks), render_distance_type="fixed")
    if "weather" in dist:
        dist["weather"].update(fog_start=round(blocks * 0.4, 1), fog_end=round(blocks * 0.9, 1), render_distance_type="fixed")
    return d

def flipbook(src):
    out = []
    for e in jsonc.load(src):
        e["ticks_per_frame"] = FREEZE_TICKS
        if "frames" in e: e["frames"] = e["frames"][:1]
        if "blend_frames" in e or "frames" in e: e["blend_frames"] = False
        out.append(e)
    return out

def icon(path):  # PNG 64x64 cinza liso, sem dependencias
    raw = b"".join(b"\x00" + bytes([40, 40, 40]) * 64 for _ in range(64))
    def ch(t, b): c = struct.pack(">I", len(b)) + t + b; return c + struct.pack(">I", zlib.crc32(t + b))
    png = b"\x89PNG\r\n\x1a\n" + ch(b"IHDR", struct.pack(">IIBBBBB", 64, 64, 8, 2, 0, 0, 0)) + ch(b"IDAT", zlib.compress(raw, 9)) + ch(b"IEND", b"")
    open(path, "wb").write(png)

def main(ref, out):
    if os.path.isdir(out): shutil.rmtree(out)
    n = 0
    for f in sorted(glob.glob(ref + "/particles/*.json")):
        name = os.path.basename(f)
        if name.split(".")[0] in KEEP: continue
        wjson(f"{out}/particles/{name}", particle(f)); n += 1
    wjson(f"{out}/textures/flipbook_textures.json", flipbook(ref + "/textures/flipbook_textures.json"))
    nf = 0
    for sp, blocks in FOGS.items():
        for f in sorted(glob.glob(ref + "/fogs/*.json")):
            d = fog(f, blocks)
            if d: wjson(f"{out}/subpacks/{sp}/fogs/{os.path.basename(f)}", d); nf += 1
    wjson(f"{out}/manifest.json", {
        "format_version": 2,
        "header": {"name": "Avalon Bedrock Optimizer", "description": "Otimizacao extrema: sem particulas, animacoes congeladas, fog curta (subpacks). Aparencia simplificada.",
                   "uuid": UUID_PACK, "version": PACK_VERSION, "min_engine_version": MIN_ENGINE},
        "modules": [{"type": "resources", "description": "Avalon Bedrock Optimizer", "uuid": UUID_MOD, "version": PACK_VERSION}],
        "subpacks": [{"folder_name": k, "name": f"Fog {v // 16} chunks ({v} blocos)", "memory_tier": 0} for k, v in FOGS.items()]})
    icon(f"{out}/pack_icon.png")
    print(f"particles={n} fogs={nf} subpacks={len(FOGS)}")

if __name__ == "__main__": main(sys.argv[1], sys.argv[2])
