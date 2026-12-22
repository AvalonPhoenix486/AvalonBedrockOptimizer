# Avalon Bedrock Optimizer — Etapa 0 (infraestrutura)

Infraestrutura de backup, versionamento e continuidade do projeto. **Ainda não há nenhuma otimização de Minecraft.**
**v0.1.1** (correções da auditoria de segurança: transações persistentes com recuperação, links/junções, restore atômico, atualizações de infraestrutura).
Os scripts foram revisados estaticamente e o protocolo foi modelado no sandbox, mas **ainda não foram executados no Windows**: a verificação abaixo faz parte da entrega.

## Requisitos
- Windows 10/11 com **Windows PowerShell 5.1** (já vem no Windows). PowerShell 7 também serve.
- **Git** (recomendado): `winget install --id Git.Git -e`. Sem Git, os checkpoints têm só o ZIP.
- Pasta do projeto **fora do OneDrive** e com caminho curto, ex.: `C:\Dev\AvalonBedrockOptimizer`.

## Instalação
1. Extraia o ZIP em `C:\Dev\` (botão direito → *Extrair tudo*). Deve existir `C:\Dev\AvalonBedrockOptimizer\Setup.cmd`.
2. Dê **duplo clique em `Setup.cmd`**. Ele: confere o PowerShell, desbloqueia os scripts, cria a pasta de backups (`C:\Dev\AvalonBedrockOptimizer_Backups`, fora do projeto), inicializa o Git, roda a validação e cria o **checkpoint inicial** (commit + tag `cp-0000` + backup ZIP verificado).
3. Se aparecer erro, copie o texto da janela e envie ao Claude.

Para os comandos abaixo, abra o PowerShell na pasta do projeto e rode **uma vez por janela**:
```powershell
cd C:\Dev\AvalonBedrockOptimizer
Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass -Force
```
(vale só para aquela janela; não muda a configuração do Windows).

## Verificação (envie o resultado ao Claude)
```powershell
# 1. Validação (deve terminar sem FALHAS)
.\scripts\Validate.ps1

# 2. Backups: deve haver Avalon_*_cp-*.zip, .sha256, backups.csv, checkpoints.csv
Get-ChildItem ..\AvalonBedrockOptimizer_Backups
Get-Content ..\AvalonBedrockOptimizer_Backups\checkpoints.csv

# 3. O SHA-256 do ZIP confere com o arquivo .sha256? (troque pelo nome real)
$z = (Get-ChildItem ..\AvalonBedrockOptimizer_Backups\Avalon_*.zip | Select-Object -First 1).FullName
(Get-FileHash $z -Algorithm SHA256).Hash ; Get-Content "$z.sha256"

# 4. Restauração em pasta nova + validação dela
.\scripts\Restore.ps1 -Backup $z -Destination C:\Dev\Avalon_restore_teste
.\scripts\Validate.ps1 -ProjectRoot C:\Dev\Avalon_restore_teste

# 5. Git
git log --oneline ; git tag

# 6. Pacote de continuidade
.\scripts\Create-Handoff.ps1

# 7. Atualização: o ZIP exige o SHA-256 informado "pelo chat" (aqui calculamos do próprio arquivo, só para o teste)
$ok = ".\tests\fixtures\update_ok.zip"
$h = (Get-FileHash $ok -Algorithm SHA256).Hash.ToLower()
.\scripts\Apply-Update.ps1 -UpdateZip $ok -DryRun -ExpectedSha256 $h
.\scripts\Apply-Update.ps1 -UpdateZip $ok -ExpectedSha256 $h ; "exit=$LASTEXITCODE"

# 8. TESTES AUTOMATIZADOS REAIS (copia descartavel do projeto; leva alguns minutos). Cobrem: links/juncoes,
#    ZIPs duplicados/colisoes/manifestos invalidos, queda abrupta e recuperacao, falha no rollback e no restore,
#    DryRun sem residuos e scripts protegidos. Casos de link simbolico dao SKIP sem Administrador/Modo de Desenvolvedor.
.\tests\Test-Infrastructure.ps1 -WriteReport
```
Esperado no passo 7: `update_ok` cria `tests\UPDATE_TEST.txt` (e um backup `pre-update`). Passo 8: `RESUMO: N aprovados, 0 falhas`; **envie a saída completa ao Claude** (SKIP não conta como aprovado). Depois: `.\scripts\Checkpoint.ps1 -Message "teste de atualizacao"`.
As pastas de teste ficam em `%TEMP%\avalon_test_*` e são removidas pelo próprio teste; `C:\Dev\Avalon_restore_teste` pode ser apagada por você (nenhum script a apaga).

## Uso diário
| Quero... | Comando |
|---|---|
| Salvar o trabalho (commit + ZIP) | `.\scripts\Checkpoint.ps1 -Message "o que fiz"` |
| Salvar mesmo com validação falhando | `.\scripts\Checkpoint.ps1 -Message "..." -Wip` |
| Só um backup ZIP | `.\scripts\Backup.ps1 -Label antes-de-algo` |
| Aplicar atualização do Claude | `.\scripts\Apply-Update.ps1 -UpdateZip C:\caminho\update.zip -ExpectedSha256 <hash que o Claude informou no chat>` (`-DryRun` mostra o plano sem alterar nada) |
| Aplicar atualização que muda os scripts (infraestrutura) | igual, mais `-AllowInfrastructure` (o hash completo é obrigatório). Depois feche e abra o PowerShell |
| **Recuperar de queda/falha durante uma atualização** | `.\scripts\Apply-Update.ps1 -Recover` |
| Continuar em outro chat | `.\scripts\Create-Handoff.ps1` (parcial: `-Only 'docs/*','src/*'`) |
| Recuperar um backup | `.\scripts\Restore.ps1 -Backup <zip> -Destination <pasta nova>` |
| Conferir o projeto | `.\scripts\Validate.ps1` |

## Protocolo entre conversas
- **Antes de um limite de uso ou ao encerrar:** rode `Checkpoint.ps1`. O Claude também atualiza `docs/PROJECT_STATE.md` e `docs/TASKS.md` a cada etapa.
- **Novo chat (mesmo Projeto):** rode `Create-Handoff.ps1`, envie o ZIP e diga: *"Leia HANDOFF_INFO.md e docs/PROJECT_STATE.md e continue de onde parou."* Não depende do histórico antigo.
- **Receber trabalho do Claude:** ele entrega um ZIP de atualização; você roda `Apply-Update.ps1` e depois `Checkpoint.ps1`. Confira o SHA-256 que o Claude informar com `Get-FileHash`.

## Recuperação
- *Primeira instalação da v0.1.2 (a partir da v0.1.1):* NÃO use o `Apply-Update` da v0.1.1 para isso (sem snapshot nem escrita atômica). Rode `Backup.ps1`, copie os arquivos da v0.1.2 para uma pasta nova (ou `git checkout`), rode `Validate.ps1` e `Test-Infrastructure.ps1`; detalhes em `docs/ARCHITECTURE.md`.
- *`-Recover` terminou com código 4:* a transação foi desfeita, mas `scripts\` difere do snapshot. Nada foi sobrescrito; leia a lista na tela e use as linhas `PS-A>` impressas (também em `RECUPERACAO_MANUAL_*.txt` na pasta da transação). A `scripts\` atual fica preservada em `scripts.evidencia_*`.
- *O PowerShell fechou / o Windows desligou / deu erro no meio de uma atualização:* o estado fica registrado fora do projeto (`..\AvalonBedrockOptimizer_Backups\transactions`). Enquanto houver transação incompleta, `Apply-Update`, `Validate` e `Checkpoint` **recusam continuar** e mandam rodar `.\scripts\Apply-Update.ps1 -Recover`, que devolve o projeto ao estado anterior (pode ser repetido quantas vezes precisar, mesmo se cair de novo). Nada da transação é apagado antes de a recuperação ser confirmada.
- *Atualização deu errado:* o Apply-Update já restaura sozinho se a validação falhar (exit 2). Se disser rollback incompleto (exit 3), rode `-Recover`; se ainda falhar, ele mostra o comando `Restore.ps1` com o backup `pre-update`.
- *Aviso "item(ns) NAO incluido(s) no backup":* havia link/junção (ou arquivo "somente nuvem" do OneDrive) no projeto; o backup NÃO os segue. Veja `<zip>.skipped.txt`; o backup está incompleto em relação à pasta.
- *Arquivos perdidos/estragados:* `Restore.ps1` em pasta nova, compare e copie o que precisar (a restauração traz o `.git` junto).
- *Voltar a um estado do Git:* peça ajuda ao Claude antes; este projeto **não** usa `git reset --hard` nem `git clean` automaticamente.

## O que os scripts NÃO fazem
Não apagam backups antigos, não sobrescrevem backups, não gravam fora do projeto (exceto a pasta de backups e o destino que você escolhe no Restore), não seguem links/junções, não alteram a política de execução do Windows, não acessam a internet, não instalam nada. O hash dentro de um ZIP de atualização não prova de onde ele veio: por isso o hash do ZIP deve vir do Claude, no chat.

## Problemas comuns
- *"a execução de scripts foi desabilitada"*: rode o `Set-ExecutionPolicy -Scope Process ...` acima ou use `Setup.cmd`.
- *Git não encontrado*: instale e abra um PowerShell novo.
- *Aviso de OneDrive/caminho longo*: mova o projeto para `C:\Dev`.

Detalhes técnicos: `docs/ARCHITECTURE.md`, decisões em `docs/DECISIONS.md`, estado em `docs/PROJECT_STATE.md`.
