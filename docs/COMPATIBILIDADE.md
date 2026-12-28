# Compatibilidade (v0.6.0)

- Itens: 929 imagens em `textures/items` + `item_texture.json` (509 chaves, 834 referencias) cruzados no validador; attachables (55) lidos: armaduras vestidas usam `textures/models/armor`, arco/besta usam `textures/items/*` (risco declarado em COBERTURA_TEXTURAS.md). Diferencas 1.26.70.3 -> 1.26.71.1: desconhecidas (sem tag); itens/blocos novos da 1.26.71.1 so entram ao atualizar o SHA e rodar o validador.


- Atualizacao 2026-12-26: `main` de bedrock-samples ainda e `8f675ac` (= v1.26.70.3); ha tags de preview ate `v1.26.70.26-preview`, nenhuma 1.26.71.x. Caminhos e formatos conferidos contra o oficial pelo validador (inventario, terrain_texture.json, blocks.json, flipbook). Textura de bloco nova de 1.26.71.1 ficaria sem reducao ate o SHA pinado ser atualizado.

- Versao do jogo do usuario: **1.26.71.1**. O ultimo exemplo oficial publicado (bedrock-samples) e a tag `v1.26.70.3` (= SHA pinado); **nao existe tag 1.26.71.x**, entao a lista de minerios/texturas de 1.26.71.1 nao pode ser verificada contra um exemplo publicado. Uma textura nova dessa versao ficaria sem override (visual vanilla, sem erro).
- Formatos que continuam validos por evidencia: manifest v2, subpacks com `memory_tier`, particula 1.10.0, fog e flipbook (v0.1.0-v0.3.0 importaram no aparelho). Nao verificado no 1.26.71.1: `biomes_client.json` legado (pode estar ignorado), comportamento de subpack vazio (`vanilla`).


- Fonte oficial: Mojang/bedrock-samples `8f675ac` (2026-12-08; manifest de exemplo com `min_engine_version [1, 26, 70]`, ou seja, mais novo que o jogo estavel).
- Documentacao oficial consultada: bedrock.dev lista a versao estavel como **1.26.40.5** (pagina Water, canal stable). O pack de referencia FPS Optimizer 2.10.0 declara `min_engine_version 1.26.40`; o ZN Pack V7, 1.26.0.
- Este pack declara `min_engine_version [1, 20, 0]` (conservador). **Verificado:** a v0.1.0 (mesmos formatos de particula 1.10.0, fog 1.16.100/1.21.90, flipbook, subpack `memory_tier`) foi importada e funcionou no aparelho do usuario. A **versao exata do Minecraft do aparelho nao foi informada**; a v0.2.0 ainda nao foi testada em jogo.
- `biomes_client.json`: desde 1.21.40 o jogo usa `biomes/*.client_biome.json` (`minecraft:water_appearance.surface_opacity`); o arquivo antigo foi mantido porque os packs de referencia o usam e a opcao `water_surface_transparency` foi restaurada (MCPE-187270, corrigido em 1.21.60.24). Se a superficie da agua nao mudar, o motivo provavel e este e o proximo passo e migrar para `client_biome`.
- Sem Behavior Pack, scripts ou dependencias.
- Licenca dos originais: arquivos derivados dos exemplos publicos da Mojang (uso para criar packs); nenhum arquivo de ZN Pack ou FPS Optimizer foi incorporado.
