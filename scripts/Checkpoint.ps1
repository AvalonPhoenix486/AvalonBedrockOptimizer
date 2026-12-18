<#
.SYNOPSIS
  Cria um checkpoint recuperavel: valida, faz commit no Git e gera um backup ZIP verificado.
.DESCRIPTION
  Ordem: (1) Validate.ps1 -WriteReport  (2) git add -A + commit (+ tag opcional)  (3) Backup ZIP.
  O backup e feito DEPOIS do commit, entao o ZIP ja contem o commit na pasta .git.
  Se a validacao falhar, nada e commitado (use -Wip para salvar mesmo assim; o commit recebe o prefixo "WIP:").
  Cada checkpoint e registrado em checkpoints.csv na pasta de backups.
.EXAMPLE
  .\scripts\Checkpoint.ps1 -Message "Etapa 1: manifest do pack" -Tag cp-0001
.EXAMPLE
  .\scripts\Checkpoint.ps1 -Message "salvando antes do limite de uso" -Wip
#>
[CmdletBinding()]
param(
    [string]$Message = 'checkpoint',
    [string]$Tag = '',
    [switch]$Wip,
    [string]$ProjectRoot = '',
    [string]$BackupRoot = ''
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'Common.ps1')
if (-not $ProjectRoot) { $ProjectRoot = Split-Path -Parent $PSScriptRoot }
$ProjectRoot = (Resolve-FullPath $ProjectRoot).TrimEnd('\')

try {
    if ($Tag -and ($Tag -notmatch '^[A-Za-z0-9._-]+$')) { throw 'Tag invalida: use apenas letras, numeros, ponto, hifen e sublinhado.' }
    $cleanMsg = ($Message -replace '["\r\n]', ' ').Trim()
    if (-not $cleanMsg) { $cleanMsg = 'checkpoint' }
    $backupRootResolved = Get-BackupRoot $ProjectRoot $BackupRoot

    # 1. Validacao
    Write-Info '1/3 Validando o projeto...'
    $vArgs = @('-ProjectRoot', $ProjectRoot, '-WriteReport', '-BackupRoot', $backupRootResolved)
    $vcode = Invoke-ScriptChild (Join-Path $PSScriptRoot 'Validate.ps1') $vArgs
    $validationOk = ($vcode -eq 0)
    if ((-not $validationOk) -and (-not $Wip)) {
        Write-Fail 'Validacao falhou: checkpoint cancelado (nada foi commitado). Corrija os erros ou use -Wip para salvar mesmo assim.'
        exit 1
    }
    if (-not $validationOk) { Write-Warn 'Validacao com falhas; prosseguindo por causa de -Wip.' }

    # 2. Git
    $commitOk = $true
    $commitHash = 'sem-git'
    $gitNote = ''
    if (-not (Test-GitAvailable)) {
        $gitNote = 'Git nao encontrado'
        Write-Warn 'Git nao encontrado: o checkpoint tera somente o backup ZIP.'
    }
    elseif (-not (Test-GitRepo $ProjectRoot)) {
        $gitNote = 'repositorio nao inicializado'
        Write-Warn 'Repositorio Git nao inicializado (rode Setup.cmd): o checkpoint tera somente o backup ZIP.'
    }
    else {
        Write-Info '2/3 Registrando no Git...'
        $st = Invoke-Git $ProjectRoot @('status', '--porcelain')
        $changes = @($st.Output | Where-Object { $_.Trim().Length -gt 0 })
        if ($changes.Count -gt 0) {
            $prefix = 'checkpoint: '
            if ($Wip) { $prefix = 'WIP: ' }
            $add = Invoke-Git $ProjectRoot @('add', '-A')
            if ($add.ExitCode -ne 0) { $commitOk = $false; $gitNote = 'git add falhou: ' + ($add.Output -join ' | ') }
            else {
                $cm = Invoke-Git $ProjectRoot @('commit', '-m', ($prefix + $cleanMsg))
                if ($cm.ExitCode -ne 0) { $commitOk = $false; $gitNote = 'git commit falhou: ' + ($cm.Output -join ' | ') }
            }
        }
        else { Write-Info 'Nenhuma alteracao nova para commitar.' }
        $hh = Invoke-Git $ProjectRoot @('rev-parse', '--short', 'HEAD')
        if ($hh.ExitCode -eq 0 -and $hh.Output.Count -gt 0) { $commitHash = $hh.Output[0].Trim() } else { $commitHash = 'sem-commits' }
        if ($commitOk -and $Tag) {
            $exists = Invoke-Git $ProjectRoot @('rev-parse', '-q', '--verify', ('refs/tags/' + $Tag))
            if ($exists.ExitCode -eq 0) { Write-Warn ('A tag ' + $Tag + ' ja existe; nao foi recriada.') }
            else {
                $tg = Invoke-Git $ProjectRoot @('tag', $Tag)
                if ($tg.ExitCode -ne 0) { Write-Warn ('Falha ao criar a tag: ' + ($tg.Output -join ' | ')) }
            }
        }
        if (-not $commitOk) { Write-Fail $gitNote }
    }

    # 3. Backup ZIP (mesmo se o commit falhou: preservar o trabalho vem primeiro)
    Write-Info '3/3 Criando backup ZIP...'
    $label = 'cp'
    if ($commitHash -ne 'sem-git' -and $commitHash -ne 'sem-commits') { $label = 'cp-' + $commitHash }
    $b = Invoke-ProjectBackup -ProjectRoot $ProjectRoot -BackupRoot $backupRootResolved -Label $label

    $ts = (Get-Date).ToString('yyyy-MM-ddTHH:mm:sszzz')
    $vtxt = 'falhou'
    if ($validationOk) { $vtxt = 'ok' }
    Add-CsvLogLine (Join-Path $backupRootResolved 'checkpoints.csv') 'timestamp,commit,tag,zip,zip_sha256,validation,wip,message' @($ts, $commitHash, $Tag, $b.Name, $b.Sha256, $vtxt, [string][bool]$Wip, $cleanMsg)

    Write-Host ''
    Write-Ok 'CHECKPOINT CONCLUIDO'
    Write-Info ('Commit  : ' + $commitHash)
    if ($Tag) { Write-Info ('Tag     : ' + $Tag) }
    Write-Info ('Backup  : ' + $b.Path)
    Write-Info ('SHA-256 : ' + $b.Sha256)
    if ($b.Skipped.Count -gt 0) { Write-Warn ('{0} link(s)/juncao(oes) NAO incluido(s) no backup (veja {1}.skipped.txt).' -f $b.Skipped.Count, $b.Path) }
    if ($gitNote) { Write-Warn ('Git: ' + $gitNote) }
    if ($Wip -and -not $validationOk) { Write-Warn 'Checkpoint WIP: validacao tinha falhas.' }
    if (-not $commitOk) { exit 1 }
    exit 0
}
catch {
    Write-Fail $_.Exception.Message
    exit 1
}
