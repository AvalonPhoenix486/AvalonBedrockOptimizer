<#
.SYNOPSIS
  Cria um backup ZIP datado do projeto, SEMPRE fora da pasta do projeto.
.DESCRIPTION
  - Nome: Avalon_AAAAMMDD_HHMMSS[_rotulo].zip (nunca sobrescreve; acrescenta _2, _3... se preciso).
  - Verifica a integridade relendo cada arquivo do ZIP e conferindo o SHA-256.
  - Grava <zip>.sha256 e uma linha em backups.csv (tamanho, horario, SHA-256).
  - Inclui a pasta .git. Exclui somente caches regeneraveis (__pycache__, .cache, _work, *.pyc, *.tmp, *.partial, Thumbs.db, desktop.ini).
  - Nunca apaga backups antigos.
.PARAMETER Label
  Rotulo curto opcional no nome do arquivo (ex.: antes-etapa1).
.PARAMETER BackupRoot
  Pasta de destino. Padrao: <pasta-pai-do-projeto>\<NomeDoProjeto>_Backups (ou variavel AVALON_BACKUP_ROOT).
.EXAMPLE
  .\scripts\Backup.ps1 -Label antes-etapa1
#>
[CmdletBinding()]
param(
    [string]$Label = '',
    [string]$BackupRoot = '',
    [string]$ProjectRoot = ''
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'Common.ps1')
if (-not $ProjectRoot) { $ProjectRoot = Split-Path -Parent $PSScriptRoot }

try {
    $r = Invoke-ProjectBackup -ProjectRoot $ProjectRoot -BackupRoot $BackupRoot -Label $Label
    Write-Ok ('Backup criado e verificado: ' + $r.Path)
    Write-Info ('Tamanho : {0:N2} MB ({1} bytes)' -f ($r.Bytes / 1MB), $r.Bytes)
    Write-Info ('Arquivos: ' + $r.FileCount)
    Write-Info ('SHA-256 : ' + $r.Sha256)
    Write-Info ('Horario : ' + $r.Timestamp)
    if ($r.Skipped.Count -gt 0) {
        Write-Warn ('{0} item(ns) NAO incluido(s) no backup (links/juncoes/pontos de reanalise): lista em {1}.skipped.txt' -f $r.Skipped.Count, $r.Path)
        Write-Warn 'Este backup esta INCOMPLETO em relacao a pasta do projeto.'
    }
    exit 0
}
catch {
    Write-Fail $_.Exception.Message
    exit 1
}
