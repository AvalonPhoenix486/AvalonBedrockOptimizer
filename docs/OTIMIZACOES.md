# Otimizacoes do pack (v0.2.0)

Fonte dos originais: Mojang/bedrock-samples `8f675ac1018d3c170a8cc1027421275c7867ad2b` (`resource_pack`). Gerador: `tools/gen_pack.py`. **Nenhum ganho de FPS foi medido.** Beneficios abaixo sao ESPERADOS. Resultados do teste real da v0.1.0 (usuario, OPPO A6x): tochas, fogueiras, lava, fogo, agua, vagalume, portal, magma e algas sem animacao = funcionou.

## Base (sempre ativa)
### 1. Particulas (194 arquivos oficiais, `particles/*.json`)
- Alteracao: cada arquivo mantem `identifier` e `basic_render_parameters`; emissor com `activation_expression 0` e `max_particles 0` (nunca emite).
- Causa do erro da v0.1.0: `block_destruct`, `block_slide`, `breaking_item_*` e `bubble_column_*` estavam numa lista de excecoes (erro meu). Agora TODOS sao neutralizados, inclusive a quebra de blocos (`block_destruct`, textura `atlas.terrain`). O FPS Optimizer usa o mesmo mecanismo (`max_particles 0`), verificado no pack de referencia.
- Efeito colateral: sem feedback visual de quebra, explosoes, critico, cura, portais, bolhas etc.
### 2. Texturas de particula (`textures/particle/*.png`, 32 arquivos)
- Alteracao: mesmo tamanho, 100% transparentes.
- Motivo: particulas que o motor cria sem arquivo JSON (nao ha arquivo oficial de "fuligem/cinza" do Nether) usam essas texturas; tornar o atlas transparente as esconde mesmo que sejam criadas. **Hipotese nao verificada** para a fuligem: depende de ela usar `particles.png`. Ela continua sendo simulada pelo motor (so fica invisivel).
- Limite: o Resource Pack nao impede o motor de criar particulas internas; so as torna invisiveis/vazias.
### 3. Animacoes (`textures/flipbook_textures.json`, 83 entradas)
- Igual a v0.1.0 (confirmado no aparelho): `ticks_per_frame 1000000`, 1 quadro, sem blend. Cobre fogo, fogueira, lanternas, agua, lava, magma, portal, algas, grama marinha, vagalume, sculk, command blocks etc.
### 4. Agua mais clara
- Mecanismos reais: (a) `fogs/*.json` secao `water`: o escurecimento vem do fog submerso (vanilla fim=60 blocos + rampa escura de 30 s); agora inicio 32, fim 128 e sem rampa; (b) `biomes_client.json`: `water_surface_transparency` 0.65 -> 0.4 (superficie, vista de fora; semantica aparentemente opacidade, nao confirmada em jogo). (c) `water/water.json` so vale em Vibrant Visuals: nao alterado.
- 80 arquivos de fog sao regravados; ceu (`air`) e clima (`weather`) ficam exatamente como no jogo (nao ha mais fog artificial).
- Ajuste fino: constantes `WATER_START/WATER_END/WATER_OPACITY` em `tools/gen_pack.py`.
- Valores finais dependem do seu gosto: diga "mais claro" ou "menos claro".

## Subpacks (Bedrock permite escolher UM por vez; por isso as combinacoes sao subpacks)
| Subpack | Conteudo |
|---|---|
| (nenhum) | so a Base: particulas, animacoes, agua |
| `texturas_leves` | 76 texturas de terreno/vegetacao/troncos 16x16 -> 8x8 (PNG e TGA, mesma extensao do original, alfa preservado, filtro box) |
| `ferramentas_pequenas` | 35 icones (espada, picareta, machado, pa, enxada; madeira a netherite): sprite 16 -> 12 px centrado no quadro 16x16 |
| `texturas_leves_ferramentas_pequenas` | os dois |
- Texturas leves: efeito esperado = menos memoria de textura e amostragem; **nao medido**. Risco: tamanhos mistos no atlas e, em Vibrant Visuals, descompasso com `_mers.tga` (nao usado fora de VV). Blocos coloridos (concreto, la) e minerios nao foram reduzidos.
- Ferramentas pequenas: so reduz o sprite (inclusive na mao, pois o item e extrudado do icone). Nao muda modelo nem mecanica. Reducao visual nao e ganho de FPS.
- Lanças/outros itens e textura de UI: nao alterados.

## Removido
- Subpacks de fog 2/3/4 chunks (sem beneficio observado e pior visual).

## Referencias analisadas (nada copiado)
- **ZN Pack V7** (anexo): compilacao de packs de terceiros (`creditos.txt` lista Durability Viewer, No-particles-MAX-FPS, No FOG Ultra etc.). Contem UI GPL3 de terceiros e muitos assets sem licenca clara: **nenhum arquivo ou codigo incorporado**. Aprendido: "ferramentas pequenas" = so PNGs de icone em `subpacks/subpack_N/textures/items`; subpacks por combinacao (8) — nos mantemos 3.
- **FPS Optimizer 2.10.0** (anexo): `max_fps` = particulas com `max_particles 0`, texturas de particula 1x1 transparentes e fog de agua 1032..1064; `default` = 48 particulas; `settings` com sliders (recurso de manifest `format_version 3`, `min_engine_version 1.26.40`). Aprendido o mecanismo; implementacao propria. Sliders nao adotados (exigem formato 3 e verificacao do motor).
- Versoes mais novas dos criadores em outras plataformas: nao consultadas (so os anexos foram examinados).
