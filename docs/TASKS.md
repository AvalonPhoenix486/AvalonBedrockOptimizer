# TASKS

## Concluídas
- Estrutura, .gitignore/.gitattributes, VERSION, scripts base (Setup, Validate, Backup, Restore, Checkpoint, Create-Handoff, Apply-Update), documentos de estado e README (v0.1.0).
- Auditoria v0.1.1: transações persistentes + `-Recover`; backups sem seguir links; Restore em staging com limites; atualizações normal x infraestrutura; hash do ZIP via chat; fixtures (48), `Test-Infrastructure.ps1`, `model_recovery.py`.
- Revisão estática e testes de sandbox (lint, espelho de regras, modelo do protocolo).

## Em andamento
- v0.1.2 (achado 1): IMPLEMENTADA no branch local `v0.1.2-infra-recovery`, NÃO aprovada: falta rodar `Test-Infrastructure.ps1` (21 casos antigos + C22-C30) no Windows PowerShell 5.1 (CI `windows-validation.yml`). VERSION continua 0.1.1; sem tag.
- Etapa 0: aguardando a validação real da v0.1.2.

## Próximas
- Etapa 1 (somente após a Etapa 0 verificada): identificar a versão estável do Minecraft Bedrock Android, obter os arquivos oficiais da Mojang (bedrock-samples) e criar o esqueleto do Resource Pack (manifest, UUIDs, validação).
- Etapas seguintes (ideias, NÃO iniciadas): partículas, flipbook_textures, fog por subpacks (2/3/4 chunks), animações, simplificação de texturas, empacotamento .mcpack.

## Bloqueadas
- Etapa 1: bloqueada até a verificação da Etapa 0 no Windows.

## Pendentes de teste
- C22-C30 (recuperação independente, verificação pós-recuperação exit 4, fallback seguro PS-A/PS-B) no Windows PowerShell 5.1; `Expand-Archive`, `Get-FileHash`, `Copy-Item -Recurse -Force` e `Directory.Move` do fallback nunca rodaram; ORDEM 04 (D2-D5, R5-R7) implementada, NÃO aprovada.
- `.\tests\Test-Infrastructure.ps1 -WriteReport` no Windows PowerShell 5.1 (21 casos; SKIP de link simbólico não conta).
- Setup.cmd/Setup.ps1, Validate.ps1 (parser real), Backup/Restore/Checkpoint/Create-Handoff e Apply-Update na prática (README, seção Verificação).
- Observar na 1ª execução: `File.Replace` com backup nulo, `ZipArchiveEntry.ExternalAttributes` (.NET 4.7.2+), `Environment.Exit` no modo de falhas, `ConvertTo-Json` de dicionários ordenados.
