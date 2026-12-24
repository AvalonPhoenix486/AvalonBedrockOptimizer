# Otimizacoes do pack (v0.1.0)

Fonte dos arquivos originais: Mojang/bedrock-samples, commit `8f675ac1018d3c170a8cc1027421275c7867ad2b` (pasta `resource_pack`). Gerador: `tools/gen_pack.py`. **Nenhum ganho de FPS foi medido** (nem no Minecraft, nem no dispositivo-alvo). Todos os beneficios abaixo sao ESPERADOS, nao comprovados.

## 1. Particulas
- Arquivo original: `particles/*.json` (194 oficiais). 187 sao substituidos; 7 ficam intactos (`block_destruct`, `block_slide`, `breaking_item_icon`, `breaking_item_terrain`, `bubble_column_bubble/down/up`).
- Alteracao: cada arquivo mantem `identifier` e `basic_render_parameters` e passa a ter 1 particula de 0,05 s com tamanho 0,001.
- Motivo tecnico: reduzir particulas vivas por quadro (overdraw e custo de CPU de simulacao do cliente).
- Beneficio esperado: menos custo em cenas com fogo, fumaca, explosoes, chuva e magia. Nao medido.
- Efeitos colaterais: sem feedback visual de explosoes, critico, cura, portais, fumaca etc. Particulas mantidas: quebra de bloco, areia/cascalho deslizando, colunas de bolhas.
- Limite: o jogo ainda cria o emissor; trocar o arquivo reduz o custo de cada particula, nao elimina a chamada de criacao.
- Validacao: `tools/validate_pack.py` (JSON estrito, identificadores unicos, render params). Visual: nao testado no jogo.

## 2. Animacoes de textura (flipbook)
- Arquivo original: `textures/flipbook_textures.json` (83 entradas: fogo, fogueira, lanternas, agua, lava, kelp, grama marinha, portal, sculk, command blocks e outras animacoes de atlas do arquivo oficial).
- Alteracao: `ticks_per_frame = 1000000`, `frames` reduzido ao primeiro quadro, `blend_frames = false`.
- Motivo: parar a troca de quadro e a interpolacao entre quadros no atlas de blocos.
- Beneficio esperado: menos atualizacao do atlas por quadro. Nao medido.
- Efeitos colaterais: fogo, agua e lava ficam estaticos (agua e lava mantem fisica e luz normais). Congelar a textura NAO reduz iluminacao dinamica nem a simulacao de fluidos.
- Validacao: validador exige ticks altos e 1 quadro por entrada; efeito real nao testado.

## 3. Fog (subpacks `fog_2`, `fog_3`, `fog_4`)
- Arquivos originais: `fogs/*.json`; so os 15 que definem `air` ou `weather` sao sobrescritos (os demais definem apenas `water` e nao mudam).
- Alteracao: `air` e `weather` passam a `render_distance_type: fixed` com `fog_end` = 32/48/64 blocos (2/3/4 chunks), inicio a 60% (ar) e 40%/90% (clima).
- Motivo: esconder o terreno distante com neblina curta.
- **Limite importante:** fog NAO reduz a distancia real de renderizacao nem a simulacao de chunks. Ele so cobre visualmente o que esta longe; o jogo continua carregando os chunks configurados em Configuracoes > Video. Para ganho real, reduza tambem a distancia de renderizacao no jogo.
- Efeitos colaterais: visao curta; agua e lava nao mudam.
- Validacao: `fog_end` do ar consistente por subpack, `inicio < fim`. Nao testado no jogo.

## Pendente / nao feito nesta versao
- Texturas: nenhuma reducao de resolucao ou simplificacao (exige os PNG oficiais e analise de custo; planejado).
- Animacoes de entidades e modelos: nao investigadas.
- Medicao de FPS no OPPO A6x: nao realizada.
