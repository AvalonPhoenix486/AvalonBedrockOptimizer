# Investigacao de referencias (v0.5.0)

Limites da investigacao: o sandbox so alcanca GitHub; CurseForge e Planet Minecraft nao abrem (paginas so via busca) e os arquivos dos packs de terceiros **nao foram baixados nem inspecionados** (licencas, e nao ha acesso). Nao tenho comparacao pixel a pixel com nenhum pack de terceiros. O que segue vem de descricoes publicas (resultados de busca) mais os arquivos oficiais da Mojang. Nada foi copiado.

## Ore Borders / Outlined Ores
- Descricoes publicas: um pack adiciona "bordas ao redor dos minerios" para enxergar no escuro; outro, "bordas claras ao redor de cada textura de minerio"; outros dizem "contorno colorido por minerio, combinando com a identidade de cada um (esmeralda verde, redstone vermelha, diamante ciano, ouro amarelo)"; um deles oferece variantes so de canto e uma so para antigos destroços; outro lista tambem Ancient Debris e Gilded Blackstone entre as texturas alteradas.
- Conclusao de tecnica: o efeito e um **anel no perimetro da face de 16x16**, cor por minerio, interior intacto. Funciona em Resource Pack puro (so troca de PNG do mesmo caminho; Behavior Pack e Script API nao sao necessarios). Brilho/emissivo/x-ray sao recursos a parte (Vibrant Visuals, shaders, texturas transparentes): fora do escopo e proibidos.
- Erro da v0.4.0: contornei os **fragmentos** minerais. Corrigido na v0.5.0 (D-048).
- Nao ha referencia 8x8 de Ore Borders que eu tenha visto; o 8x8 e solucao propria (D-049).

## Packs 8x8 de baixa resolucao
- "Pack of 8x Textures" (Bedrock): reduz "quase todo bloco e item" para 8x8 e **deixa mobs intactos** para evitar problemas de animacao/renderizacao. Outros (Default 8x8, Vanilla 8x, Pixels) reduzem com vizinho mais proximo; alguns incluem entidades.
- Licoes aplicadas: (1) cobertura por descoberta no disco, nao por lista; (2) mobs ficam fora; (3) unica entidade tocada: blocos desenhados como entidade pedidos pelo usuario (bau, bau do End, bau armadilhado, shulker), com risco declarado (ver COBERTURA_TEXTURAS.md); (4) reducao 2x2 por celula (nao vizinho mais proximo) com regras de alfa.
- Referencias ja analisadas antes (ZN Pack V7, FPS Optimizer): docs/ENGENHARIA_REVERSA.md.

## Arquivos oficiais da Mojang (verificados)
- Fonte: Mojang/bedrock-samples `8f675ac` = tag `v1.26.70.3` = HEAD de `main` em 2026-12-26. Existem tags de **preview** ate `v1.26.70.26-preview`; **nao existe tag 1.26.71.x**. Diferenca para o 1.26.71.1 do usuario: desconhecida; blocos novos dessa versao nao estao no inventario. O validador detecta automaticamente blocos novos assim que o SHA pinado for atualizado.
- `terrain_texture.json`: 1386 chaves; `blocks.json`: 1383 blocos com faces por chave. `textures/blocks`: 1317 imagens de cor (PNG/TGA, fora `_mers/_normal/_heightmap`), 64 nao referenciadas pelo atlas (camas, padroes de vaso, etc.), mais 29 imagens de entidade (baus e shulkers).
- Tamanhos reais: 1207 de 16x16; o resto sao tiras animadas (16xN, 32xN, 64xN), 32x32, 64x64, 128x64 (baus duplos), 16x17 (portal do End), 24x12 e 8x8 (conduit).
