# TASKS

## Concluídas
- Estrutura, .gitignore/.gitattributes, VERSION, scripts base (Setup, Validate, Backup, Restore, Checkpoint, Create-Handoff, Apply-Update), documentos de estado e README (v0.1.0).
- Auditoria v0.1.1: transações persistentes + `-Recover`; backups sem seguir links; Restore em staging com limites; atualizações normal x infraestrutura; hash do ZIP via chat; fixtures (48), `Test-Infrastructure.ps1`, `model_recovery.py`.
- Revisão estática e testes de sandbox (lint, espelho de regras, modelo do protocolo).

## Em andamento
- Etapa 0: hotfix dos defeitos A (`File.Replace` com backup nulo) e B (`Compare-Tree` com resultado vazio) escrito e verificado só estaticamente/por modelo; aguardando o usuário aplicar e rodar `Test-Infrastructure.ps1 -WriteReport` no Windows (C01-C21).

## Próximas
- Etapa 1 (somente após a Etapa 0 verificada): identificar a versão estável do Minecraft Bedrock Android, obter os arquivos oficiais da Mojang (bedrock-samples) e criar o esqueleto do Resource Pack (manifest, UUIDs, validação).
- Etapas seguintes (ideias, NÃO iniciadas): partículas, flipbook_textures, fog por subpacks (2/3/4 chunks), animações, simplificação de texturas, empacotamento .mcpack.

## Bloqueadas
- Etapa 1: bloqueada até a verificação da Etapa 0 no Windows.

## Pendentes de teste
- `.\tests\Test-Infrastructure.ps1 -WriteReport` no Windows PowerShell 5.1 (21 casos; SKIP de link simbólico não conta).
- Setup.cmd/Setup.ps1, Validate.ps1 (parser real), Backup/Restore/Checkpoint/Create-Handoff e Apply-Update na prática (README, seção Verificação).
- Observar na 1ª execução: `ZipArchiveEntry.ExternalAttributes` (.NET 4.7.2+), `Environment.Exit` no modo de falhas, `ConvertTo-Json` de dicionários ordenados.
- Pós-hotfix: confirmar no Windows C13, C16-C21 (dependiam de `Update-TxState`) e C02/C07/C12/C14; conferir que não restam `*.bak_*` em `<Backups>\transactions\tx_*` após atualizações normais.
