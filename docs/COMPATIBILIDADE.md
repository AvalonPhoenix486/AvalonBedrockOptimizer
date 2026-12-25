# Compatibilidade (v0.2.0)

- Fonte oficial: Mojang/bedrock-samples `8f675ac` (2026-12-08; manifest de exemplo com `min_engine_version [1, 26, 70]`, ou seja, mais novo que o jogo estavel).
- Documentacao oficial consultada: bedrock.dev lista a versao estavel como **1.26.40.5** (pagina Water, canal stable). O pack de referencia FPS Optimizer 2.10.0 declara `min_engine_version 1.26.40`; o ZN Pack V7, 1.26.0.
- Este pack declara `min_engine_version [1, 20, 0]` (conservador). **Verificado:** a v0.1.0 (mesmos formatos de particula 1.10.0, fog 1.16.100/1.21.90, flipbook, subpack `memory_tier`) foi importada e funcionou no aparelho do usuario. A **versao exata do Minecraft do aparelho nao foi informada**; a v0.2.0 ainda nao foi testada em jogo.
- `biomes_client.json`: desde 1.21.40 o jogo usa `biomes/*.client_biome.json` (`minecraft:water_appearance.surface_opacity`); o arquivo antigo foi mantido porque os packs de referencia o usam e a opcao `water_surface_transparency` foi restaurada (MCPE-187270, corrigido em 1.21.60.24). Se a superficie da agua nao mudar, o motivo provavel e este e o proximo passo e migrar para `client_biome`.
- Sem Behavior Pack, scripts ou dependencias.
- Licenca dos originais: arquivos derivados dos exemplos publicos da Mojang (uso para criar packs); nenhum arquivo de ZN Pack ou FPS Optimizer foi incorporado.
