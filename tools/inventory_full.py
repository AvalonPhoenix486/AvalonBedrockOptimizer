"""Inventario completo por recurso: id, caminho, categoria, familia/variantes, 8x8, metodo, validacao. Uso: inventory_full.py <ref> <pack> <saida_sem_extensao>"""
import os, re, sys, csv, json, collections
sys.path.insert(0, os.path.dirname(__file__))
import inventory as INV, gen_pack as G, jsonc
from PIL import Image
COLORS = "white|orange|magenta|light_blue|yellow|lime|pink|gray|light_gray|silver|cyan|purple|blue|brown|green|red|black".split("|")
MATS = "wooden|wood|stone|iron|golden|gold|diamond|netherite|copper|chainmail|leather|turtle|oak|spruce|birch|jungle|acacia|dark_oak|darkoak|mangrove|cherry|bamboo|crimson|warped|pale_oak|poplar|exposed|weathered|oxidized|waxed|polished|cut|smooth|chiseled|deepslate".split("|")
CATS = [("ferramenta", r"_(pickaxe|axe|shovel|hoe)$|^(wood|stone|iron|gold|diamond|netherite|copper)_(pickaxe|axe|shovel|hoe)$|^shears$|^flint_and_steel$|^fishing_rod|^brush$"),
        ("arma", r"_sword$|_spear$|^bow_|^bow$|^crossbow|^mace$|^trident$|^arrow$|^tipped_arrow"),
        ("armadura/equipamento", r"_(helmet|chestplate|leggings|boots)$|horse_armor|nautilus_armor|^wolf_armor|^elytra|^shield|armor_trim|^empty_armor|^turtle_"),
        ("alimento", r"apple|beef|pork|chicken|mutton|rabbit_(cooked|raw|stew)|bread|cookie|cake|carrot|potato|beetroot|melon|stew|soup|berries|pie|fish|salmon|cod|honey_bottle|dried_kelp|rotten_flesh|spider_eye|chorus_fruit|golden_apple"),
        ("pocao", r"potion_bottle|^glass_bottle|experience_bottle|ominous_bottle|dragons_breath"),
        ("ovo de invocacao", r"^spawn_egg|^egg_"),
        ("balde", r"^bucket_"), ("disco/registro", r"^record_|music_disc"), ("mapa/livro", r"^map_|^book|^paper|banner_pattern"),
        ("ceramica", r"pottery_sherd"), ("barco/vagoneta", r"^boat|_boat|_chest_boat|^minecart"), ("porta/placa", r"^door_|_door$|_sign$|^sign|hanging_sign"),
        ("tinta/cama/almofada", r"^dye_powder|^bed_|_cushion$"), ("minerio/material", r"ingot|nugget|raw_|diamond$|emerald|coal|charcoal|quartz|amethyst|netherite_scrap|redstone_dust|lapis|dust|powder")]
def categorize(rel, group):
    n = os.path.splitext(os.path.basename(rel))[0]
    if group == "entity": return "bloco-entidade (bau/shulker)"
    if group == "blocks":
        if re.search(r"_ore$|ancient_debris|gilded_blackstone", n): return "minerio"
        for c, rx in (("funcional", r"furnace|smoker|crafting|barrel|anvil|grindstone|stonecutter|enchant|brewing|hopper|dispenser|dropper|observer|piston|rail|door|trapdoor|lever|button|repeater|comparator|loom|lectern|cartography|smithing|composter|jukebox|note|command|beacon|cauldron|bell|campfire|lantern|chest|ender|shulker|target|sculk|crafter|copper_bulb|vault|spawner"),
                      ("natural", r"stone|dirt|grass|gravel|sand|clay|log|leaves|planks|ice|snow|nether|end_|deepslate|tuff|moss|mud|vine|flower|sapling|fern|coral|kelp|mushroom|bamboo|cactus|dripstone|calcite|basalt|blackstone|soul|magma|obsidian|bedrock|sponge|amethyst"),
                      ("construcao", r"brick|concrete|terracotta|wool|glass|copper|quartz|prismarine|purpur|slab|stairs|wall|fence|carpet|bed")):
            if re.search(rx, n): return "bloco " + c
        return "bloco outro"
    for c, rx in CATS:
        if re.search(rx, n): return c
    return "item outro"
def family(n):
    n = re.sub(r"\.(png|tga)$", "", os.path.basename(n))
    toks = [t for t in n.split("_") if t not in COLORS and t not in MATS and not t.isdigit()]
    return "_".join(toks) or n
if __name__ == "__main__":
    ref, pack, out = sys.argv[1:4]
    inv = INV.inventory(ref); tp, _ = INV.atlas_info(ref); ids = collections.defaultdict(list)
    for k, v in tp.items():
        for p in v: ids[p].append(k)
    it_t = jsonc.load(ref + "/textures/item_texture.json")["texture_data"]
    for k, v in it_t.items():
        for x in (v["textures"] if isinstance(v["textures"], list) else [v["textures"]]): ids[x["path"] if isinstance(x, dict) else x].append(k)
    fam = collections.defaultdict(list)
    for i in inv: fam[(i["group"], family(i["path"]))].append(os.path.basename(i["path"]))
    rows = []
    for i in inv:
        stem = os.path.splitext(i["path"])[0]; dst = f"{pack}/subpacks/texturas_leves/{i['path']}"; has = os.path.exists(dst)
        method, val = "-", "excecao"
        if i["ore"]: method = "minerio:reducao por celula + Ore Border (subpacks de minerios)"
        elif i["convert"]: method = G.expected(i, ref)[1]
        if i["convert"]:
            val = "FALHA"
            if has:
                g = Image.open(dst).convert("RGBA")
                if i["ore"]: val = "OK" if g.size == (i["w"] // 2, i["h"] // 2) else "FALHA"
                else: val = "OK" if list(g.getdata()) == list(G.expected(i, ref)[0].getdata()) else "FALHA"
        fm = fam[(i["group"], family(i["path"]))]
        rows.append({"id": ";".join(sorted(set(ids.get(stem, [])))) or os.path.splitext(os.path.basename(i["path"]))[0], "caminho": i["path"], "grupo": i["group"], "categoria": categorize(i["path"], i["group"]),
                     "familia": family(i["path"]), "variantes_na_familia": len(fm), "tamanho_original": f"{i['w']}x{i['h']}", "tem_8x8": has, "tamanho_8x8": f"{i['w'] // 2}x{i['h'] // 2}" if has else "-",
                     "metodo": method, "validacao": val, "excecao": i["reason"] or ""})
    json.dump(rows, open(out + ".json", "w"), ensure_ascii=False, separators=(",", ":"))
    with open(out + ".csv", "w", newline="", encoding="utf-8") as f:
        w = csv.DictWriter(f, fieldnames=list(rows[0])); w.writeheader(); w.writerows(rows)
    c = collections.Counter((r["grupo"], r["validacao"]) for r in rows); print(len(rows), dict(c))
    print(collections.Counter(r["categoria"] for r in rows).most_common(30))
