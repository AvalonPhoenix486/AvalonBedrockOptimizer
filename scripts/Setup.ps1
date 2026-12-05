<#
.SYNOPSIS
  Prepara o ambiente Windows: confere requisitos, cria a pasta de backups, inicializa o Git,
  valida o projeto e cria o checkpoint inicial (commit + backup ZIP verificado).
.DESCRIPTION
  Pode ser executado quantas vezes quiser; nao apaga nada. Requisito: Windows PowerShell 5.1+.
  Git e recomendado (nao e instalado automaticamente).
.PARAMETER SkipCheckpoint
  Nao cria o checkpoint inicial no final.
.EXAMPLE
  Setup.cmd   (duplo clique)   ou   powershell -ExecutionPolicy Bypass -File .\scripts\Setup.ps1
#>
[CmdletBinding()]
param(
    [string]$ProjectRoot = '',
    [string]$BackupRoot = '',
    [switch]$SkipCheckpoint
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'Common.ps1')
if (-not $ProjectRoot) { $ProjectRoot = Split-Path -Parent $PSScriptRoot }
$ProjectRoot = (Resolve-FullPath $ProjectRoot).TrimEnd('\')

try {
    Write-Host '=== Avalon Bedrock Optimizer - Setup ==='
    Write-Info ('Projeto: ' + $ProjectRoot)
    Write-Info ('Versao : ' + (Get-AvalonVersion $ProjectRoot))

    # 1. PowerShell
    if ($PSVersionTable.PSVersion.Major -lt 5) { throw ('PowerShell ' + $PSVersionTable.PSVersion + ' nao suportado. Requer 5.1 ou superior.') }
    Write-Ok ('PowerShell ' + $PSVersionTable.PSVersion)

    # 2. Localizacao do projeto
    if ($ProjectRoot.Length -gt 120) { Write-Warn 'Caminho do projeto longo; prefira algo como C:\Dev\AvalonBedrockOptimizer.' }
    if ($ProjectRoot -match 'OneDrive') { Write-Warn 'O projeto esta dentro do OneDrive. Recomendado mover para fora (ex.: C:\Dev) para evitar conflitos de sincronizacao com Git e backups.' }

    # 3. Desbloquear scripts baixados da internet (marca "Mark of the Web")
    try {
        foreach ($f in @(Get-ChildItem -LiteralPath (Join-Path $ProjectRoot 'scripts') -Filter '*.ps1' -File)) { Unblock-File -LiteralPath $f.FullName }
        Write-Ok 'Scripts desbloqueados (Unblock-File).'
    }
    catch { Write-Warn ('Nao foi possivel desbloquear os scripts: ' + $_.Exception.Message) }

    # 4. Pasta de backups (fora do projeto) e teste de escrita
    $br = Get-BackupRoot $ProjectRoot $BackupRoot
    $probe = Join-Path $br ('.write-test-' + [guid]::NewGuid().ToString('N'))
    [System.IO.File]::WriteAllText($probe, 'ok')
    [System.IO.File]::Delete($probe)
    Write-Ok ('Pasta de backups pronta e gravavel: ' + $br)

    # 5. Git
    if (-not (Test-GitAvailable)) {
        Write-Warn 'Git NAO encontrado. Instale (winget install --id Git.Git -e), abra um novo PowerShell e rode Setup.cmd de novo.'
        Write-Warn 'Sem Git, os checkpoints terao somente o backup ZIP.'
    }
    else {
        $gv = Invoke-Git $ProjectRoot @('--version')
        Write-Ok ('Git: ' + ($gv.Output -join ' '))
        if (-not (Test-GitRepo $ProjectRoot)) {
            $ini = Invoke-Git $ProjectRoot @('init')
            if ($ini.ExitCode -ne 0) { throw ('git init falhou: ' + ($ini.Output -join ' | ')) }
            [void](Invoke-Git $ProjectRoot @('symbolic-ref', 'HEAD', 'refs/heads/main'))
            Write-Ok 'Repositorio Git inicializado (ramo main).'
        }
        else { Write-Ok 'Repositorio Git ja existia (mantido).' }
        $un = Invoke-Git $ProjectRoot @('config', 'user.name')
        if ($un.ExitCode -ne 0 -or $un.Output.Count -eq 0 -or -not $un.Output[0].Trim()) {
            [void](Invoke-Git $ProjectRoot @('config', 'user.name', 'Avalon Dev'))
            Write-Info 'user.name local definido como "Avalon Dev" (somente neste repositorio).'
        }
        $ue = Invoke-Git $ProjectRoot @('config', 'user.email')
        if ($ue.ExitCode -ne 0 -or $ue.Output.Count -eq 0 -or -not $ue.Output[0].Trim()) {
            [void](Invoke-Git $ProjectRoot @('config', 'user.email', 'avalon-dev@localhost'))
            Write-Info 'user.email local definido como "avalon-dev@localhost" (somente neste repositorio).'
        }
        [void](Invoke-Git $ProjectRoot @('config', 'core.autocrlf', 'false'))
    }

    # 6. Validacao
    Write-Info 'Validando o projeto...'
    $vcode = Invoke-ScriptChild (Join-Path $PSScriptRoot 'Validate.ps1') @('-ProjectRoot', $ProjectRoot, '-BackupRoot', $br)
    if ($vcode -ne 0) { throw 'Validate.ps1 reportou falhas. Corrija antes de continuar (nenhum checkpoint foi criado).' }

    # 7. Checkpoint inicial
    if ($SkipCheckpoint) { Write-Info 'Checkpoint inicial ignorado (-SkipCheckpoint).' }
    else {
        Write-Info 'Criando o checkpoint inicial...'
        $cArgs = @('-ProjectRoot', $ProjectRoot, '-Message', 'Etapa 0: infraestrutura inicial', '-Tag', 'cp-0000')
        if ($BackupRoot) { $cArgs += @('-BackupRoot', $BackupRoot) }
        $ccode = Invoke-ScriptChild (Join-Path $PSScriptRoot 'Checkpoint.ps1') $cArgs
        if ($ccode -ne 0) { throw 'Checkpoint inicial falhou; veja as mensagens acima.' }
    }

    Write-Host ''
    Write-Ok 'SETUP CONCLUIDO'
    Write-Info ('Backups em: ' + $br)
    Write-Info 'Proximo passo: siga "Verificacao" no README.md e envie o resultado ao Claude.'
    exit 0
}
catch {
    Write-Fail $_.Exception.Message
    exit 1
}
