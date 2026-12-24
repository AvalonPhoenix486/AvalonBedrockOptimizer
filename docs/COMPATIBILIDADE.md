# Compatibilidade

- Base oficial: Mojang/bedrock-samples `8f675ac` (2026-12-08). Seu manifest de exemplo usa `min_engine_version [1, 26, 70]`.
- Este pack declara `min_engine_version [1, 20, 0]` e usa so formatos antigos e estaveis: particulas `format_version 1.10.0`, fog `1.16.100`/`1.21.90` (conforme o arquivo oficial), flipbook sem versao.
- **NAO verificado:** a versao estavel exata do Minecraft Android do dispositivo-alvo. Particulas 1.10.0 existem nas versoes atuais (4 arquivos oficiais ainda usam), mas o teste em jogo ainda nao foi feito.
- Se o jogo recusar o pack ou mostrar erro de conteudo, anexe o texto do erro (Configuracoes > Armazenamento / Registro de conteudo) para ajuste.
- Sem Behavior Pack, sem scripts, sem dependencias.
- Os arquivos de fog de `water` de cada bioma nao sao sobrescritos; arquivos oficiais mais novos que o `bedrock-samples` pinado nao sao cobertos.
