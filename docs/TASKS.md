# TASKS

## Concluídas
- Estrutura, .gitignore/.gitattributes, VERSION, scripts base (Setup, Validate, Backup, Restore, Checkpoint, Create-Handoff, Apply-Update), documentos de estado e README (v0.1.0).
- Auditoria v0.1.1: transações persistentes + `-Recover`; backups sem seguir links; Restore em staging com limites; atualizações normal x infraestrutura; hash do ZIP via chat; fixtures (48), `Test-Infrastructure.ps1`, `model_recovery.py`.
- Revisão estática e testes de sandbox (lint, espelho de regras, modelo do protocolo).

## Concluidas (2026-12-28, v0.7.0)
- Analise das 5 referencias; HUD de durabilidade; agua sem caustics; validador e 5 testes negativos.

## Concluidas (2026-12-28, v0.6.0)
- 8x8 para itens (929), redesenhos, inventario completo, validador e testes negativos de itens.

## Concluidas (2026-12-26, v0.5.0)
- 8x8 total por inventario automatico; Ore Border no perimetro; validador de cobertura e testes negativos.

## Concluidas (2026-12-26, v0.4.0)
- Pack 0.4.0: 8x8 recuperado, ferramentas originais, contorno de minerios 16/8, subpacks estaveis, validador e testes negativos, viabilidade documentada.

## Concluidas (2026-12-24)
- Infra v0.1.2 aprovada no Windows PS 5.1 (CI, 32/32). Pack 0.1.0 gerado (particulas, flipbook, fog por subpacks), build reproduzivel, validador, .mcpack publicado em dist/.

## Em andamento (anterior ao 2026-12-24; v0.1.2 agora aprovada)
- v0.1.2 (achado 1): IMPLEMENTADA no branch local `v0.1.2-infra-recovery`, NÃO aprovada: falta rodar `Test-Infrastructure.ps1` (21 casos antigos + C22-C30) no Windows PowerShell 5.1 (CI `windows-validation.yml`). VERSION continua 0.1.1; sem tag.
- Etapa 0: aguardando a validação real da v0.1.2.

## Próximas
- Teste da v0.5.0 no aparelho; avaliar camas/placas/bandeiras (entidades) e 1.26.71.x quando houver tag oficial.
- Teste da v0.4.0 no aparelho (1.26.71.1); complemento "Avalon Info" (BP + Script API) se aprovado.
- v0.2.0: usuario testa no aparelho; ajustar agua/fuligem/texturas conforme o retorno; considerar migrar agua para client_biome; opcional: UI/outros itens, entidades.
- Teste do .mcpack no Android (usuario) e correcao do que falhar.
- Texturas: reducao seletiva (obter PNG oficiais, escolher alvos de maior custo, preservar alfa).
- Verificar versao estavel do Minecraft Android e ajustar min_engine_version.
- Animacoes de entidades (investigar).
- (feito parcialmente) Etapa 1 (somente após a Etapa 0 verificada): identificar a versão estável do Minecraft Bedrock Android, obter os arquivos oficiais da Mojang (bedrock-samples) e criar o esqueleto do Resource Pack (manifest, UUIDs, validação).
- Etapas seguintes (ideias, NÃO iniciadas): partículas, flipbook_textures, fog por subpacks (2/3/4 chunks), animações, simplificação de texturas, empacotamento .mcpack.

## Bloqueadas
- (nenhuma)

## Pendentes de teste
- C22-C30 (recuperação independente, verificação pós-recuperação exit 4, fallback seguro PS-A/PS-B) no Windows PowerShell 5.1; `Expand-Archive`, `Get-FileHash`, `Copy-Item -Recurse -Force` e `Directory.Move` do fallback nunca rodaram; ORDEM 04 (D2-D5, R5-R7) implementada, NÃO aprovada.
- `.\tests\Test-Infrastructure.ps1 -WriteReport` no Windows PowerShell 5.1 (21 casos; SKIP de link simbólico não conta).
- Setup.cmd/Setup.ps1, Validate.ps1 (parser real), Backup/Restore/Checkpoint/Create-Handoff e Apply-Update na prática (README, seção Verificação).
- Observar na 1ª execução: `File.Replace` com backup nulo, `ZipArchiveEntry.ExternalAttributes` (.NET 4.7.2+), `Environment.Exit` no modo de falhas, `ConvertTo-Json` de dicionários ordenados.
