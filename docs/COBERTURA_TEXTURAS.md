# Cobertura 8x8 do subpack Performance

Inventario gerado por `tools/inventory.py` (descoberta automatica no resource_pack oficial; detalhes em `docs/INVENTARIO_TEXTURAS.json`). O validador recalcula tudo a cada execucao.

| Item | Valor |
|---|---|
| Recursos de textura de bloco/entidade-bloco no oficial (1.26.70.3) | **1346** (1317 `textures/blocks` + 29 baus/shulkers) |
| Compativeis com a reducao | **1341** |
| Convertidos no Performance (e no Performance + Minerios) | **1341 (100%)** |
| Ainda em 16x16 por excecao | 5 |
| Blocos funcionais sem reducao | nenhum (fornalha, alto-forno, defumador, bancada, barril, bigorna, rebolo, cortador, mesa de encantamentos, suporte de pocoes, funil, dispensador, ejetor, observador, pistoes, trilhos, portas, alcapoes, alavanca, repetidor, comparador, bau...) - amostra em `docs/evidencias/blocos_funcionais_original_vs_8x8.png` |
| Blocos cujas faces tem resolucoes diferentes **por causa da reducao** | nenhum (6 ja eram mistos no oficial: bubble_column, decorated_pot, lava, flowing_lava, water, flowing_water) |

## Regra de reducao
- Qualquer imagem com largura e altura pares e >= 16 px e convertida: 16x16 -> 8x8; tiras animadas 16xN -> 8x(N/2) (quadros continuam quadrados, sequencia e quantidade preservadas); 32x32 -> 16x16; 64x64 -> 32x32; 128x64 -> 64x32.
- Celula 2x2: se os 4 pixels tem alfa 0/255, vale a classe majoritaria (empate = 255) e o RGB e a media dessa classe (nunca zerado; correcao da grama); com alfa intermediario (vidro, gelo), media pre-multiplicada; opaco, media simples. Mascara de tinta (`.tga`) e transparencia ficam coerentes.
- Texturas animadas continuam congeladas pelo `flipbook_textures.json` (83 entradas, inalterado).

## Excecoes (5), cada uma com motivo
| Arquivo | Motivo |
|---|---|
| `textures/blocks/end_portal.png`, `end_gateway.png` (16x17) | altura impar: reduzir desalinha quadros; renderizados por shader especial |
| `textures/blocks/conduit_base.png` (24x12) | ja pequena; metade (12x6) perderia o desenho |
| `textures/blocks/conduit_open.png`, `conduit_closed.png` (8x8) | ja sao 8x8 |

## Nao incluidos (fora do inventario, por decisao documentada)
- `*_mers.tga`, `*_normal`, `*_heightmap`, `*.texture_set.json`: arquivos PBR/RTX; nao sao a cor. Em RTX o conjunto fica com mers 16x16 e cor 8x8 (nao testado; alvo e Android sem RTX).
- Texturas de itens (ferramentas originais), `textures/environment` (rachaduras de quebra), `textures/misc`, particulas: nao sao faces de bloco.
- Entidades que **nao sao** blocos (mobs): intactas (licao dos packs 8x).
- Blocos desenhados como entidade alem de bau/ender/armadilhado/shulker: **camas, placas, placas suspensas, bandeiras, sino, livro da mesa de encantamentos, vaso decorado (modelo)**. Motivo: UV/modelo nao verificados e a regra do projeto e nao inventar; ficam originais. Investigar numa proxima versao se o usuario quiser.

## Risco declarado
Baus e shulkers sao entidades: o Bedrock normalmente aceita textura de entidade em outra resolucao com a mesma proporcao, mas **nao foi testado no jogo**. Se algo ficar errado, o ajuste e remover `ENTITY_BLOCKS` em `tools/inventory.py` (e regenerar).
