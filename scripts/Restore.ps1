<#
.SYNOPSIS
  Restaura um backup ZIP em uma pasta NOVA (nunca sobrescreve o projeto atual).
.DESCRIPTION
  Ordem de seguranca:
  1. Destino: nao pode ser (nem passar por) link/juncao, nome especial do Windows, arquivo ou pasta nao vazia.
  2. ZIP: limites (tamanho, numero de arquivos, tamanho total descompactado), SHA-256 contra o .sha256 ao lado,
     manifesto interno unico, nomes seguros, SEM entradas duplicadas (sem diferenciar maiusculas) e SEM colisoes
     arquivo x pasta. Tudo isso ANTES de gravar qualquer byte.
  3. Extracao para uma pasta temporaria IRMA do destino (<Destino>.partial_XXXXXXXX), com limite real de bytes e
     SHA-256 de cada arquivo conferido durante a gravacao e de novo depois.
  4. Somente quando TODOS os arquivos conferem, a pasta temporaria e renomeada para o destino (operacao unica).
  Se algo falhar, a pasta temporaria e removida e o destino NAO e criado. Se o processo for encerrado a forca, sobra
  somente a pasta *.partial_* (com o arquivo .restore-in-progress), que nao se confunde com uma restauracao concluida
  e pode ser apagada por voce.
.PARAMETER MaxZipMB / MaxEntries / MaxTotalMB
  Limites (padrao: 2048 MB de ZIP, 50000 arquivos, 4096 MB descompactados).
.EXAMPLE
  .\scripts\Restore.ps1 -Backup C:\Dev\AvalonBedrockOptimizer_Backups\Avalon_20261128_120000.zip -Destination C:\Dev\Avalon_restaurado
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][string]$Backup,
    [Parameter(Mandatory = $true)][string]$Destination,
    [int]$MaxZipMB = 2048,
    [int]$MaxEntries = 50000,
    [int]$MaxTotalMB = 4096
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'Common.ps1')

$MarkerName = '.restore-in-progress'
$zip = $null
$stage = $null
$destParent = $null
$exitCode = 0

try {
    $zipPath = Resolve-FullPath $Backup
    $dest = (Resolve-FullPath $Destination).TrimEnd('\')
    $maxZipBytes = [long]$MaxZipMB * 1048576
    $maxTotalBytes = [long]$MaxTotalMB * 1048576

    # ---------------- 1. Destino ----------------
    if ($dest.StartsWith('\\.\') -or $dest.StartsWith('\\?\')) { throw 'Destino invalido (caminho de dispositivo).' }
    $destParent = Split-Path -Parent $dest
    if ([string]::IsNullOrEmpty($destParent)) { throw 'Destino invalido (raiz de unidade).' }
    # scripts_old (snapshot de uma transacao) serve so para Apply-Update.ps1 -Recover: daqui a raiz do projeto seria deduzida errado.
    if ((Split-Path -Leaf $PSScriptRoot) -ieq 'scripts_old') { throw 'Restore.ps1 nao pode ser executado a partir de scripts_old. Use o comando de recuperacao impresso pelo Apply-Update.ps1.' }
    $projRoot = (Resolve-FullPath (Split-Path -Parent $PSScriptRoot)).TrimEnd('\')
    if (Test-PathInside $dest $projRoot) { throw 'O destino nao pode ficar dentro da pasta do projeto (nada do projeto e sobrescrito).' }
    $leafReason = Test-SafeRelativePath (Split-Path -Leaf $dest)
    if ($leafReason) { throw ("Nome de destino invalido ('{0}'): {1}" -f (Split-Path -Leaf $dest), $leafReason) }
    if (-not [System.IO.Directory]::Exists($destParent)) { throw ('A pasta pai do destino nao existe: ' + $destParent) }
    if (-not (Test-NoReparseInPath ([System.IO.Path]::GetPathRoot($dest)) $dest)) { throw ('O destino (ou um componente do caminho) e um link/juncao: ' + $dest) }
    if ([System.IO.File]::Exists($dest)) { throw ('O destino e um arquivo: ' + $dest) }
    if ([System.IO.Directory]::Exists($dest)) {
        if (@([System.IO.Directory]::GetFileSystemEntries($dest)).Count -gt 0) { throw ('Destino nao esta vazio (nada sera sobrescrito): ' + $dest) }
    }

    # ---------------- 2. ZIP: limites e verificacoes ANTES de gravar ----------------
    if (-not [System.IO.File]::Exists($zipPath)) { throw ('Backup nao encontrado: ' + $zipPath) }
    $zipLen = (New-Object System.IO.FileInfo($zipPath)).Length
    if ($zipLen -eq 0) { throw 'ZIP vazio.' }
    if ($zipLen -gt $maxZipBytes) { throw ('ZIP maior que o limite de {0} MB (use -MaxZipMB se for legitimo).' -f $MaxZipMB) }

    $sidecar = $zipPath + '.sha256'
    if ([System.IO.File]::Exists($sidecar)) {
        $expected = ([System.IO.File]::ReadAllText($sidecar).Trim() -split '\s+')[0].ToLowerInvariant()
        $actual = Get-FileSha256 $zipPath
        if ($expected -ne $actual) { throw ('SHA-256 do ZIP nao confere com o arquivo .sha256 (esperado {0}, obtido {1}).' -f $expected, $actual) }
        Write-Ok 'SHA-256 do ZIP confere com o arquivo .sha256.'
    }
    else { Write-Warn 'Arquivo .sha256 ao lado do ZIP nao encontrado; verificando apenas o manifesto interno.' }

    $zip = [System.IO.Compression.ZipFile]::OpenRead($zipPath)
    $mName = Get-ManifestEntryName
    $man = Read-ManifestFromZip $zip
    $entries = @{}
    $names = New-Object System.Collections.ArrayList
    $declared = 0L
    $count = 0
    $maxRel = 0
    foreach ($e in $zip.Entries) {
        $count++
        if ($count -gt ($MaxEntries + 1)) { throw ('ZIP com entradas demais (limite {0}; use -MaxEntries se for legitimo).' -f $MaxEntries) }
        if ($e.FullName -ieq $mName) { continue }
        $name = $e.FullName
        if ($name.EndsWith('/')) { throw ('Entrada de diretorio inesperada (backups deste projeto nao as contem): ' + $name) }
        if ($name.Contains('\')) { throw ("Entrada com barra invertida rejeitada: '{0}'" -f $name) }
        $lk = Test-ZipEntryLink $e
        if ($lk) { throw ("Entrada rejeitada '{0}': {1}" -f $name, $lk) }
        $reason = Test-SafeRelativePath $name -AllowGit
        if ($reason) { throw ("Entrada rejeitada '{0}': {1}" -f $name, $reason) }
        $declared += $e.Length
        if ($declared -gt $maxTotalBytes) { throw ('Tamanho total descompactado acima do limite de {0} MB (use -MaxTotalMB se for legitimo).' -f $MaxTotalMB) }
        if ($name.Length -gt $maxRel) { $maxRel = $name.Length }
        [void]$names.Add($name)
        if (-not $entries.ContainsKey($name)) { $entries[$name] = $e }
    }
    if ($names.Count -eq 0) { throw 'ZIP sem arquivos.' }
    if (($dest.Length + 1 + $maxRel) -gt 250) { throw ('Caminho de destino longo demais para os arquivos do backup ({0}); escolha uma pasta mais curta, ex.: C:\Dev\Restore.' -f $dest) }
    $coll = @(Test-PathCollisions @($names))
    if ($coll.Count -gt 0) { throw ('ZIP rejeitado: ' + ($coll -join '; ')) }
    foreach ($k in $names) { if (-not $man.ContainsKey($k)) { throw ("Arquivo no ZIP fora do manifesto interno: '{0}'" -f $k) } }
    foreach ($k in @($man.Keys)) { if (-not $entries.ContainsKey($k)) { throw ("Arquivo do manifesto interno ausente no ZIP: '{0}'" -f $k) } }
    Write-Ok ('Estrutura do ZIP validada ({0} arquivos, {1:N1} MB descompactados).' -f $names.Count, ($declared / 1048576))

    # ---------------- 3. Extracao em area temporaria irma ----------------
    $stage = $dest + '.partial_' + [guid]::NewGuid().ToString('N').Substring(0, 8)
    [void][System.IO.Directory]::CreateDirectory($stage)
    Assert-NotReparse $stage 'A area temporaria de restauracao'
    Write-TextFileUtf8 (Join-Path $stage $MarkerName) "Restauracao em andamento ou interrompida. Esta pasta NAO e uma restauracao concluida; pode ser apagada.`r`n"

    foreach ($name in @($names | Sort-Object)) {
        $target = Resolve-FullPath (Join-Path $stage ($name.Replace('/', '\')))
        if (-not (Test-PathInside $target $stage)) { throw ('Entrada fora da area de restauracao: ' + $name) }
        if (-not (Test-NoReparseInPath $stage $target)) { throw ('Link/juncao encontrado na area de restauracao: ' + $name) }
        $ent = $entries[$name]
        $h = Export-ZipEntryToFile $ent $target $ent.Length
        if ($h -ne $man[$name]) { throw ('SHA-256 diverge do manifesto ao extrair: ' + $name) }
        Invoke-FaultPoint 'restore_after_file'
    }

    # ---------------- 4. Verificacao final e promocao ----------------
    Write-Info 'Reverificando os arquivos gravados em disco...'
    foreach ($name in $names) {
        $target = Join-Path $stage ($name.Replace('/', '\'))
        if ((Get-FileSha256 $target) -ne $man[$name]) { throw ('SHA-256 diverge apos a gravacao em disco: ' + $name) }
    }
    $onDisk = @([System.IO.Directory]::GetFiles($stage, '*', [System.IO.SearchOption]::AllDirectories)).Count
    if ($onDisk -ne ($names.Count + 1)) { throw ('Quantidade de arquivos na area de restauracao ({0}) difere do esperado ({1}).' -f ($onDisk - 1), $names.Count) }

    [System.IO.File]::Delete((Join-Path $stage $MarkerName))
    if ([System.IO.Directory]::Exists($dest)) { [System.IO.Directory]::Delete($dest, $false) }
    if (-not (Test-NoReparseInPath ([System.IO.Path]::GetPathRoot($dest)) $dest)) { throw ('O destino virou link/juncao durante a restauracao: ' + $dest) }
    [System.IO.Directory]::Move($stage, $dest)
    $stage = $null

    Write-Ok ('Restauracao concluida e verificada: {0} arquivos em {1}' -f $names.Count, $dest)
    Write-Info 'Nada do projeto atual foi sobrescrito. Compare as pastas e copie o que precisar.'
    Write-Info 'Se a pasta restaurada contem .git, o historico Git tambem foi recuperado.'
}
catch {
    Write-Fail $_.Exception.Message
    Write-Fail 'Restauracao NAO concluida; o destino nao foi criado.'
    $exitCode = 1
}
finally {
    if ($null -ne $zip) { $zip.Dispose() }
    if ($null -ne $stage) {
        $cleaned = $false
        try { $cleaned = Remove-OwnedTree $stage $destParent '*.partial_*' } catch { $cleaned = $false }
        if (-not $cleaned) { Write-Warn ('Nao foi possivel remover a pasta temporaria; apague manualmente (e parcial, NAO use): ' + $stage) }
    }
}
exit $exitCode
