# ARCHITECTURE

## Objetivo do projeto (resumo)
Resource Pack de otimização extrema para Minecraft Bedrock Android (alvo: OPPO A6x 4G, Snapdragon 685). Desempenho acima de estética. Primeira versão: SOMENTE Resource Pack (sem Behavior Pack/scripts). A Etapa 0 cobre apenas a infraestrutura; nenhuma otimização existe ainda.

## Limitações do conceito (documentar e não esquecer)
- Fog não altera a distância real de renderização nem de simulação; só reduz o que se enxerga.
- Resource Pack não controla livremente a simulação de chunks.
- Remover a textura de uma partícula não elimina necessariamente o emissor.
- Nem toda animação pode ser congelada sem efeitos colaterais.
Todas as afirmações técnicas das próximas etapas devem ser verificadas na documentação oficial (Microsoft/Mojang, bedrock-samples) e na versão instalada no aparelho.

## Estrutura
```
AvalonBedrockOptimizer\
  Setup.cmd              primeira execução (duplo clique)
  README.md  VERSION  .gitignore  .gitattributes
  scripts\               Common, Setup, Validate, Backup, Restore, Checkpoint, Create-Handoff, Apply-Update (.ps1)
  docs\                  PROJECT_STATE, ARCHITECTURE, DECISIONS, TASKS
  reports\               TEST_RESULTS.json (execuções reais; ver D-006) e sandbox\
  src\                   (vazio) futuro Resource Pack
  tests\                 Test-Infrastructure.ps1 (testes REAIS, Windows), make_fixtures.py, fixtures\ (ZIPs de teste),
                         model_recovery.py (modelo do protocolo de transacao, sandbox)
  tools\                 make_update.py, lint_ps1.py (uso do Claude no sandbox)
<pasta-pai>\AvalonBedrockOptimizer_Backups\   FORA do projeto
  Avalon_*.zip (+ .sha256, + .skipped.txt se algo foi ignorado), backups.csv, checkpoints.csv, updates.csv,
  handoffs\, staging\ (area temporaria), transactions\tx_*\ (estado das atualizacoes; ver abaixo)
```

## Scripts
| Script | Função |
|---|---|
| Common.ps1 | funções compartilhadas (ZIP com manifesto, hash, caminhos seguros, Git, processo filho) |
| Setup.ps1 | requisitos, desbloqueio, pasta de backups, `git init`, Validate, checkpoint inicial |
| Validate.ps1 | estrutura, .ps1 (ASCII + parser), JSON, docs, local de backups, Git; `-WriteReport` grava em TEST_RESULTS.json |
| Backup.ps1 | ZIP datado fora do projeto, SHA-256, verificação por releitura, log |
| Restore.ps1 | restaura em pasta NOVA via staging irmao `<destino>.partial_*`; limites; recusa duplicatas/colisoes/links; so promove apos conferir todos os hashes |
| Checkpoint.ps1 | Validate -> commit/tag -> Backup; registra em checkpoints.csv |
| Create-Handoff.ps1 | pacote de continuidade (docs, estado, código de texto, HANDOFF_INFO.md) sem .git/binários/backups |
| Apply-Update.ps1 | aplica ZIP de atualização em TRANSAÇÃO persistente (backup prévio, journal, rollback, `-Recover`); separa atualização normal de infraestrutura |

## Formato do ZIP de atualização
`UPDATE_MANIFEST.json` (único, até 256 KB, só os campos abaixo) na raiz do ZIP:
```json
{ "schema_version": 1, "update_id": "etapa1-a", "kind": "normal", "description": "...",
  "requires_version": "0.1.1", "new_version": "0.1.2",
  "files": [ { "path": "docs/TASKS.md", "sha256": "<64 hex minúsculos>" } ] }
```
O ZIP contém exatamente os arquivos de `files` (nomes com `/`). Gerar e conferir com `python tools/make_update.py build|verify`.

| `kind` | Pode alterar | Exige |
|---|---|---|
| `normal` (padrão) | `docs/ src/ tests/ tools/ reports/sandbox/`, `README.md`, `VERSION`. **Nenhum script/executável.** | `-ExpectedSha256` (hash completo do chat) ou digitar os 8 primeiros caracteres |
| `infrastructure` | tudo acima + arquivos centrais: `scripts/*`, `Setup.cmd`, `.gitignore`, `.gitattributes` | `-AllowInfrastructure` **e** `-ExpectedSha256` completo; `.ps1/.cmd` só ASCII e sintaxe válida (parser, sem executar) |

Nunca por ZIP: `.git`, `reports/TEST_RESULTS.json`. O SHA-256 dentro do ZIP não autentica a origem; a autenticação é o hash do ZIP que o Claude informa no chat (D-017).

Verificações antes de tocar o projeto (nada é gravado nesta fase): ZIP copiado para área temporária (evita troca do arquivo) -> limites (100 MB / 2000 entradas / 200 MB descompactado, limite real de bytes) -> nomes seguros (sem `..`, absolutos, `:`, `.git`, reservados, `~N`, `\`) -> entradas duplicadas (sem diferenciar maiúsculas) e colisões arquivo/pasta -> sem entradas marcadas como link -> manifesto único, tipos e campos conferidos -> manifesto == conteúdo do ZIP -> extração e SHA-256 -> plano -> destinos dentro do projeto e sem links/junções.
Códigos de saída: 0 ok; 1 rejeitado/erro sem alterar o projeto; 2 falhou após alterar (rollback concluído); 3 rollback incompleto (siga as instruções na tela).

## Transações e recuperação (Apply-Update)
Cada aplicação cria `<Backups>\transactions\tx_AAAAMMDD_HHMMSS_xxxxxx\` (FORA do projeto):
| Arquivo | Conteúdo |
|---|---|
| `state.json` | fase: `preparing -> ready -> applying -> validating -> committed`; ou `rolling_back -> rolled_back`; `rollback_failed`; `discarded`. Gravado de forma atômica (`.new` + flush + `Replace`) |
| `plan.json` | arquivos, ação (NOVO/SUBSTITUI), SHA-256 **anterior** e **esperado**, cópia de rollback |
| `journal.log` | write-ahead: `MKDIR`, `BEGIN <arq>` (antes de copiar), `DONE <arq>`, `RB <arq>`; flush em disco a cada linha; linha final truncada é ignorada |
| `rollback\` | cópia dos originais que serão substituídos |
| `preserved\` | cópia de qualquer arquivo inesperado que a recuperação precisou sobrescrever/remover |
Backup `pre-update` (caminho e SHA-256 em `state.json`) é criado antes da primeira modificação.

Estados terminais: `committed`, `rolled_back`, `discarded`. Qualquer outro estado = **transação incompleta** (queda, fechamento do PowerShell, desligamento): `Apply-Update` recusa novas atualizações, `Validate.ps1` falha (`transacao.pendente`) e `Checkpoint.ps1` não faz commit, até rodar `.\scripts\Apply-Update.ps1 -Recover`. A recuperação é **idempotente** (pode cair e ser repetida) e decide pelo SHA-256 real de cada arquivo tocado (só os que têm `BEGIN`): restaura de `rollback\` ou, se faltar/estiver corrompido, extrai o arquivo do backup pre-update (conferindo hash). Nada da transação é apagado antes da conclusão ou recuperação ser confirmada; só a pasta `new\` é limpa. Uma trava exclusiva (`transactions\.lock`, liberada pelo sistema se o processo morrer) impede duas execuções simultâneas.

### Recuperação independente de atualização de infraestrutura (v0.1.2, D-025..D-033)
Em `kind=infrastructure` a transação também contém `scripts_old\` (cópia completa de `scripts\`) e `scripts_old.sha256` (`<sha256> *<arquivo>`), verificados antes do primeiro BEGIN. Se `scripts\` ficar inutilizável (Common.ps1/Apply-Update.ps1 truncados, versões misturadas), recupere direto do snapshot:
`powershell -NoProfile -ExecutionPolicy Bypass -File "<tx>\scripts_old\Apply-Update.ps1" -Recover -ProjectRoot "<projeto>" -BackupRoot "<backups>"` (o comando exato é impresso quando o rollback falha). O snapshot é reconferido por hash antes de qualquer código dele ser carregado; se estiver adulterado a recuperação é recusada.
**Recuperação da transação × restauração integral da infraestrutura (D-030).** `-Recover` desfaz a TRANSAÇÃO (arquivos do plano, via journal BEGIN). Depois confere `scripts\` inteira com o snapshot. Só "scripts\ idêntica ao snapshot" confirma a restauração integral. Se algo fora do plano está ausente/divergente/extra, o código de saída é 4: nada é sobrescrito, as diferenças são listadas, cópias vão para `<tx>\scripts_divergentes_*` e o fallback seguro é impresso.
**Fallback seguro (D-031), sem depender de nenhum script do projeto.** O Apply-Update imprime linhas `PS-A>` (a partir de `scripts_old`) e `PS-B>` (a partir do ZIP pre-update, se `scripts_old` não for confiável), também gravadas em `<tx>\RECUPERACAO_MANUAL_<id>.txt`. Execute as linhas de uma rota, em ordem, no PowerShell: (1) confere o snapshot por hash; (2) copia para `scripts.restore_<id>`; (3) confere a cópia; (4) renomeia a `scripts\` atual para `scripts.evidencia_<id>` (nunca sobrescreve; falha se já existir); (5) renomeia o staging para `scripts\`; (6) `-Recover`. Se cair entre (4) e (5), repita só o comando (5). Se um passo falhar nada foi sobrescrito. Nada é apagado: `scripts.evidencia_*` e `scripts.restore_*` ficam para você revisar e remover manualmente. Sem `plan.json` legível, a orientação continua sendo impressa (só `scripts_old.sha256` é obrigatório; o cruzamento com o plano vira aviso).
**Escopo do snapshot (D-029, D-033).** Inclui subpastas e arquivos ocultos. Não inclui pastas vazias, nem sobras `*.avalon_tmp_*`/`*.bak_*` (registradas em `plan.json`, `scripts_snapshot_skipped`).
**Instalação inicial segura da v0.1.2 (D1).** O Apply-Update da v0.1.1 NÃO faz snapshot nem escrita atômica; não instale a v0.1.2 com ele. Procedimento: (1) `.\scripts\Backup.ps1`; (2) com o projeto sem transação pendente, extraia/copie os arquivos da v0.1.2 sobre uma pasta NOVA (ou `git checkout v0.1.2-infra-recovery` num clone) em vez de `Apply-Update`; (3) `.\scripts\Validate.ps1`; (4) `.\tests\Test-Infrastructure.ps1 -WriteReport`; (5) só depois use `Apply-Update` (agora com snapshot) para atualizações de infraestrutura.
Arquivos `*.avalon_tmp_*` sobrados de queda são removidos pelo rollback; `*.bak_*` nunca são apagados automaticamente.

## Segurança contra links/junções (D-018)
Backup nunca segue link/junção (arquivo ou pasta): itens ignorados vão para `<zip>.skipped.txt` e o backup é avisado como INCOMPLETO. Recusa: raiz do projeto que é link; pasta de backups cujo caminho passa por link; destino de Restore (ou ancestral) que é link; destino de atualização que passa por link, rechecado imediatamente antes de cada escrita. Pastas de trabalho (`staging`, `transactions`, `handoffs`) são conferidas como pastas reais. Janela residual: um processo local com permissão de escrita no projeto poderia trocar um componente por link entre a checagem e a escrita; esse atacante já teria acesso ao projeto, por isso não é tratado além de reduzir a janela.

## Protocolo entre conversas
1. Fim de uma sessão de trabalho (ou limite próximo): `Checkpoint.ps1 -Message "..."` (ou `-Wip`).
2. Para continuar em outro chat: `Create-Handoff.ps1`, enviar o ZIP ao Claude e pedir "leia HANDOFF_INFO.md e docs/PROJECT_STATE.md e continue".
3. O Claude atualiza PROJECT_STATE/TASKS/DECISIONS a cada etapa e entrega ZIP de atualização; o usuário aplica com Apply-Update e roda Checkpoint.
Detalhes para o usuário no README.
