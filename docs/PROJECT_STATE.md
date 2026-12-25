# PROJECT_STATE - Avalon Bedrock Optimizer

> Fonte oficial de estado. Atualizado em 2026-12-24. Branch de trabalho: `dev/resource-pack` (main intocada em 07e9522).

- ETAPA_ATUAL: Etapa 1 - Resource Pack v0.3.0 (identidade visual, correcao da grama; validado estaticamente; NAO testado em jogo).
- ULTIMA_ETAPA_CONCLUIDA: Etapa 0 (infraestrutura v0.1.2, aprovada no Windows PS 5.1 pelo CI; ver TEST_RESULTS.json).
- TAREFA_EM_ANDAMENTO: usuario testar o .mcpack v0.3.0 (lateral da grama, ferramentas Avalon, texturas simplificadas) e decidir como usar o cristal verde oficial.
- ULTIMO_CHECKPOINT: branch `dev/resource-pack` no GitHub (commits rastreaveis); pacote v0.3.0 entregue no chat.
- PACK 0.3.0 (PACK_VERSION): base = v0.2.0 (194 particulas max_particles 0, texturas de particula transparentes, 83 flipbooks congelados, agua clara, sem fog). Subpacks `texturas_leves` (53 texturas simplificadas 16x16), `ferramentas_pequenas` (35 icones Avalon), combinado. VERSION da infra continua 0.1.1.
- GRAMA: causa confirmada (alfa de `grass_side.tga` = mascara de tinta; reamostragem pre-multiplicada zerou a cor da terra). Corrigido + teste de regressao no validador. Nao confirmado em jogo.
- CRISTAL OFICIAL: guardado intacto (`assets/official/avalon_crystal.png`, sha256 f7296df5...f989). NAO aplicado: exige reamostragem de arte 1024x1536; aguarda decisao do proprietario (D-041).
- NAO VERIFICADO: aparencia das ferramentas e texturas no jogo; fuligem do Nether; opacidade da agua; FPS; versao do Minecraft do aparelho.
- PROXIMA_ACAO: retorno do teste; decisao sobre o cristal (opcoes em D-041/relatorio).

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
