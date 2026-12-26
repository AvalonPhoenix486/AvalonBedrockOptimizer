# PROJECT_STATE - Avalon Bedrock Optimizer

> Fonte oficial de estado. Atualizado em 2026-12-24. Branch de trabalho: `dev/resource-pack` (main intocada em 07e9522).

- ETAPA_ATUAL: Etapa 1 - Resource Pack v0.4.0 (8x8 recuperado, ferramentas originais, contorno de minerios, subpacks estaveis; validado estaticamente; NAO testado em jogo).
- ULTIMA_ETAPA_CONCLUIDA: Etapa 0 (infraestrutura v0.1.2, aprovada no Windows PS 5.1 pelo CI; ver TEST_RESULTS.json).
- TAREFA_EM_ANDAMENTO: usuario testar o .mcpack v0.4.0 no 1.26.71.1 (8x8, grama, minerios, selecao dos 4 subpacks).
- ULTIMO_CHECKPOINT: branch `dev/resource-pack` no GitHub (commits rastreaveis); pacote v0.4.0 entregue no chat.
- PACK 0.4.0 (PACK_VERSION): base (194 particulas max_particles 0, texturas de particula transparentes, 83 flipbooks, agua clara, sem fog) + subpacks `vanilla`, `texturas_leves` (84 texturas 8x8 + minerios 8x8), `texturas_leves_minerios`, `minerios` (docs/SUBPACKS.md). Ferramentas originais. VERSION da infra continua 0.1.1.
- GRAMA: alfa = mascara de tinta; 8x8 preserva alfa e RGB (testes no validador e negativos). Nao confirmado em jogo.
- CRISTAL OFICIAL: intacto (`assets/official/avalon_crystal.png`, sha256 f7296df5...f989), nao aplicado.
- INFO CONTEXTUAL: nao implementada; viabilidade em docs/VIABILIDADE_INFO_CONTEXTUAL.md (exige complemento BP + Script API; luz e combustivel sem fonte).
- NAO VERIFICADO: aparencia no jogo; 'vanilla' selecionavel; fuligem do Nether; opacidade da agua; FPS; textos de 1.26.71.1 sem tag oficial (ref 1.26.70.3).
- PROXIMA_ACAO: retorno do teste no aparelho; decidir complemento "Avalon Info".

## O que mudou na v0.1.1 (auditoria)
1. Apply-Update em TRANSACAO persistente fora do projeto (state.json atomico, plan.json, journal write-ahead, rollback, backup pre-update) + `-Recover` idempotente; transacao incompleta bloqueia Apply/Validate/Checkpoint (D-013, D-014).
2. Backup nao segue links/juncoes de arquivo ou pasta; raiz do projeto/pasta de backups com link sao recusadas; ignorados vao para `.skipped.txt` (D-018).
3. Restore: destino/ancestrais sem link, limites, duplicatas e colisoes, staging irmao e promocao so apos conferir todos os hashes (D-019, D-020).
4. Atualizacao `normal` x `infrastructure`: scripts centrais protegidos; manifesto unico, <=256 KB, campos/tipos estritos; DryRun/sem mudancas limpam e registram (D-015).
5. Origem do ZIP autenticada pelo hash do chat (`-ExpectedSha256`); ZIP copiado antes de verificar; nada executado antes da checagem estatica (D-017).
6. Testes: 48 fixtures, `tests/Test-Infrastructure.ps1` (Windows, 21 casos), `tests/model_recovery.py` (modelo, sandbox) (D-016, D-021).

## Testes
| Tipo | Resultado |
|---|---|
| Lint estatico (9 .ps1) no sandbox | aprovado (heuristico, nao e o parser do PowerShell) |
| Espelho Python das regras: 48 fixtures | aprovado (nao prova o PowerShell) |
| Modelo Python do protocolo de transacao: 352 cenarios de queda | aprovado (modelo, nao prova o PowerShell) |
| Test-Infrastructure.ps1 e demais scripts no Windows PowerShell 5.1 | **NAO EXECUTADO (pendente)** |
| Minecraft / dispositivo-alvo | nao aplicavel (nenhuma otimizacao existe) |

## Problemas conhecidos / limites
- Nenhum script PowerShell foi executado: o sandbox nao tem PowerShell. Pontos de atencao em TEST_RESULTS.json (`pending_windows_tests`).
- Janela residual de corrida com links; OneDrive "somente nuvem" e ignorado no backup; pastas vazias nao entram no backup.

## Tentativas que falharam / descartadas
- Rollback so em memoria (v0.1.0) nao cobre queda do processo -> substituido pela transacao persistente.
- Aceitar `scripts/` em qualquer atualizacao -> substituido por `kind=infrastructure`.
- `Remove-Item -Recurse` para limpar areas de trabalho -> `Remove-OwnedTree` (nao entra em links).

## Regra da etapa
Nenhuma otimizacao de Minecraft foi implementada. Nao avancar para a Etapa 1 antes da verificacao no Windows.
