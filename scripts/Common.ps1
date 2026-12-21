# =====================================================================
# Avalon Bedrock Optimizer - Common.ps1
# Funcoes compartilhadas. Uso: . (Join-Path $PSScriptRoot 'Common.ps1')
# Requisitos: Windows PowerShell 5.1 ou superior.
# Este arquivo deve conter SOMENTE caracteres ASCII (ver docs/DECISIONS.md D-002).
# =====================================================================

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'

Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem

# ---------------------------------------------------------------------
# Saida
# ---------------------------------------------------------------------
function Write-Info { param([string]$Message) Write-Host ('[INFO]  ' + $Message) }
function Write-Ok   { param([string]$Message) Write-Host ('[ OK ]  ' + $Message) -ForegroundColor Green }
function Write-Warn { param([string]$Message) Write-Host ('[AVISO] ' + $Message) -ForegroundColor Yellow }
function Write-Fail { param([string]$Message) Write-Host ('[ERRO]  ' + $Message) -ForegroundColor Red }

# ---------------------------------------------------------------------
# Constantes (funcoes, para evitar problemas de escopo ao usar dot-source)
# ---------------------------------------------------------------------
function Get-AvalonDirExclude  { return @('__pycache__', '.cache', '_work') }
function Get-AvalonFileExclude { return @('*.pyc', '*.tmp', '*.partial', 'Thumbs.db', 'desktop.ini') }
function Get-ManifestEntryName { return '.backup-manifest.sha256' }

# ---------------------------------------------------------------------
# Caminhos
# ---------------------------------------------------------------------
function Resolve-FullPath {
    param([Parameter(Mandatory = $true)][string]$Path)
    return $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path)
}

function Test-PathInside {
    # True se $Child e igual a $Parent ou esta dentro dele (comparacao sem diferenciar maiusculas).
    param([string]$Child, [string]$Parent)
    $c = (Resolve-FullPath $Child).TrimEnd('\', '/')
    $p = (Resolve-FullPath $Parent).TrimEnd('\', '/')
    if ($c.Equals($p, [System.StringComparison]::OrdinalIgnoreCase)) { return $true }
    return $c.StartsWith($p + '\', [System.StringComparison]::OrdinalIgnoreCase)
}

function Get-RelativePath {
    param([string]$Root, [string]$FullPath)
    $r = (Resolve-FullPath $Root).TrimEnd('\')
    return $FullPath.Substring($r.Length + 1).Replace('\', '/')
}

function Get-DefaultBackupRoot {
    param([string]$ProjectRoot)
    $root = (Resolve-FullPath $ProjectRoot).TrimEnd('\')
    $parent = Split-Path -Parent $root
    $leaf = Split-Path -Leaf $root
    if ([string]::IsNullOrEmpty($parent)) {
        throw 'O projeto nao pode ficar na raiz do disco. Mova-o para uma pasta (ex.: C:\Dev\AvalonBedrockOptimizer).'
    }
    return (Join-Path $parent ($leaf + '_Backups'))
}

function Get-BackupRoot {
    # Resolve (e cria, se preciso) a pasta de backups. Sempre FORA do projeto.
    param([string]$ProjectRoot, [string]$Override)
    $b = $Override
    if (-not $b) { $b = $env:AVALON_BACKUP_ROOT }
    if (-not $b) { $b = Get-DefaultBackupRoot $ProjectRoot }
    $b = (Resolve-FullPath $b).TrimEnd('\')
    if ((Test-PathInside $b $ProjectRoot) -or (Test-PathInside $ProjectRoot $b)) {
        throw ('A pasta de backups ({0}) nao pode ficar dentro do projeto nem conter o projeto ({1}).' -f $b, $ProjectRoot)
    }
    if (-not [System.IO.Directory]::Exists($b)) { [void][System.IO.Directory]::CreateDirectory($b) }
    # Nenhum componente do caminho dos backups pode ser link/juncao (um link poderia desviar os backups
    # para dentro do projeto ou para outro local sem que a checagem textual acima percebesse).
    if (-not (Test-NoReparseInPath ([System.IO.Path]::GetPathRoot($b)) $b)) {
        throw ('A pasta de backups passa por um link/juncao (recusado): ' + $b)
    }
    return $b
}

function Test-SafeRelativePath {
    # Retorna $null se o caminho relativo (de uma entrada de ZIP) e seguro; senao, o motivo da rejeicao.
    param([string]$Path, [switch]$AllowGit)
    if ([string]::IsNullOrWhiteSpace($Path)) { return 'caminho vazio' }
    if ($Path -match '[\x00-\x1F]') { return 'caracteres de controle' }
    if ($Path.Length -gt 240) { return 'caminho longo demais' }
    $p = $Path.Replace('\', '/')
    if ($p.StartsWith('/')) { return 'caminho absoluto' }
    if ($p.Contains(':')) { return 'dois-pontos (unidade ou fluxo alternativo) nao permitido' }
    if ($p -match '[<>"|?*]') { return 'caracteres invalidos' }
    if ($p.EndsWith('/')) { return 'entrada de diretorio' }
    foreach ($seg in $p.Split('/')) {
        if ($seg -eq '') { return 'segmento vazio' }
        if ($seg -eq '.' -or $seg -eq '..') { return 'segmento relativo (. ou ..)' }
        if ($seg.EndsWith('.') -or $seg.EndsWith(' ')) { return 'segmento termina com ponto ou espaco' }
        if ($seg -match '~\d') { return 'nome curto 8.3 (~N) nao permitido' }
        $stem = $seg.Split('.')[0].ToUpperInvariant()
        if ($stem -match '^(CON|PRN|AUX|NUL|COM[1-9]|LPT[1-9])$') { return 'nome reservado do Windows' }
        if ((-not $AllowGit) -and ($seg.ToLowerInvariant() -eq '.git')) { return 'acesso a .git nao permitido' }
    }
    return $null
}

function Test-IsReparse {
    # True se o item (arquivo ou pasta) e link simbolico, juncao ou outro ponto de reanalise.
    # Item inexistente -> False. Nao segue o link (le so os atributos do proprio item).
    param([string]$Path)
    $a = $null
    try { $a = [System.IO.File]::GetAttributes($Path) } catch { return $false }
    return (($a -band [System.IO.FileAttributes]::ReparsePoint) -ne 0)
}

function Get-ReparseKind {
    # Descricao curta do tipo de ponto de reanalise (so para mensagens).
    param([string]$Path)
    try {
        $item = Get-Item -LiteralPath $Path -Force -ErrorAction Stop
        if ($item.PSObject.Properties.Name -contains 'LinkType') {
            $lt = $item.LinkType
            if ($lt) { return [string]$lt }
        }
    }
    catch { }
    return 'ponto-de-reanalise'
}

function Assert-NotReparse {
    param([string]$Path, [string]$What)
    if (Test-IsReparse $Path) { throw ('{0} e um link/juncao (ponto de reanalise), nao permitido: {1}' -f $What, $Path) }
}

function Test-NoReparseInPath {
    # False se algum componente existente de $FullPath (da raiz $Root, exclusive, ate o proprio item) e link/juncao.
    # Para checar TODOS os ancestrais, passe como $Root a raiz da unidade ([System.IO.Path]::GetPathRoot).
    param([string]$Root, [string]$FullPath)
    $r = (Resolve-FullPath $Root).TrimEnd('\')
    $cur = (Resolve-FullPath $FullPath).TrimEnd('\')
    while ($cur.Length -gt $r.Length) {
        if (Test-IsReparse $cur) { return $false }
        $cur = Split-Path -Parent $cur
        if ([string]::IsNullOrEmpty($cur)) { break }
    }
    return $true
}

function Get-SafeSubDir {
    # Cria (se preciso) e devolve <Parent>\<Name>, garantindo que e uma pasta real (nao link/juncao).
    param([string]$Parent, [string]$Name)
    $p = Join-Path $Parent $Name
    if (-not [System.IO.Directory]::Exists($p)) {
        if ([System.IO.File]::Exists($p)) { throw ('Existe um arquivo no lugar da pasta de trabalho: ' + $p) }
        [void][System.IO.Directory]::CreateDirectory($p)
    }
    Assert-NotReparse $p 'A pasta de trabalho'
    return $p
}

function Test-PathCollisions {
    # Recebe caminhos relativos (com /) de ARQUIVOS e devolve problemas: duplicatas (sem diferenciar
    # maiusculas, como no NTFS) e colisoes arquivo x pasta (um arquivo que tambem e pasta de outro).
    param([string[]]$Paths)
    $problems = New-Object System.Collections.ArrayList
    $files = @{}
    foreach ($p in $Paths) {
        if ($files.ContainsKey($p)) { [void]$problems.Add('entrada duplicada: ' + $p) }
        else { $files[$p] = $true }
    }
    foreach ($p in @($files.Keys)) {
        $segs = $p.Split('/')
        $acc = ''
        for ($i = 0; $i -lt ($segs.Count - 1); $i++) {
            if ($acc -eq '') { $acc = $segs[$i] } else { $acc = $acc + '/' + $segs[$i] }
            if ($files.ContainsKey($acc)) { [void]$problems.Add('colisao arquivo/pasta: ' + $acc + ' (arquivo) e ' + $p) }
        }
    }
    return @($problems)
}

function Test-ZipEntryLink {
    # Motivo (texto) se a entrada do ZIP esta marcada como link simbolico/ponto de reanalise; senao $null.
    # ExternalAttributes so existe no .NET Framework 4.7.2+; sem ele a checagem e ignorada (a extracao nunca cria
    # links: grava somente arquivos comuns, entao um "link" no ZIP viraria no maximo um arquivo de texto).
    param($Entry)
    if ($null -eq $Entry.PSObject.Properties['ExternalAttributes']) { return $null }
    $ea = [int64]$Entry.ExternalAttributes
    if ((($ea -shr 16) -band 0xF000) -eq 0xA000) { return 'marcada como link simbolico (modo Unix)' }
    if (($ea -band 0x400) -ne 0) { return 'marcada como ponto de reanalise do Windows' }
    return $null
}

function Remove-OwnedTree {
    # Remove uma area de trabalho PROPRIA dos scripts (staging, restauracao parcial). Arquivo por arquivo e depois
    # as pastas (sem Remove-Item -Recurse; ver DECISIONS D-007). NAO entra em links/juncoes (remove so o link).
    # Recusa se o item nao estiver DIRETAMENTE dentro de $AllowedParent ou se o nome nao casar com $LeafLike.
    # Devolve $true se removeu tudo.
    param([string]$Path, [string]$AllowedParent, [string]$LeafLike)
    $full = (Resolve-FullPath $Path).TrimEnd('\')
    $parent = (Resolve-FullPath $AllowedParent).TrimEnd('\')
    $leaf = Split-Path -Leaf $full
    $realParent = (Split-Path -Parent $full).TrimEnd('\')
    if (-not $realParent.Equals($parent, [System.StringComparison]::OrdinalIgnoreCase)) { throw ('Remocao recusada (fora da pasta permitida): ' + $full) }
    if ($leaf -notlike $LeafLike) { throw ('Remocao recusada (nome inesperado): ' + $full) }
    if (-not [System.IO.Directory]::Exists($full)) { return $true }
    if (Test-IsReparse $full) { return $false }
    $ok = $true
    $dirs = New-Object System.Collections.ArrayList
    $stack = New-Object System.Collections.Stack
    $stack.Push($full)
    while ($stack.Count -gt 0) {
        $d = [string]$stack.Pop()
        [void]$dirs.Add($d)
        foreach ($sub in [System.IO.Directory]::GetDirectories($d)) {
            if (Test-IsReparse $sub) {
                try { [System.IO.Directory]::Delete($sub, $false) } catch { $ok = $false }
                continue
            }
            $stack.Push($sub)
        }
        foreach ($f in [System.IO.Directory]::GetFiles($d)) {
            try {
                # Arquivo somente-leitura impede o Delete; em link, nao mexe nos atributos (so remove o link).
                if (-not (Test-IsReparse $f)) { [System.IO.File]::SetAttributes($f, [System.IO.FileAttributes]::Normal) }
                [System.IO.File]::Delete($f)
            }
            catch { $ok = $false }
        }
    }
    $sorted = @($dirs | Sort-Object { $_.Length } -Descending)
    foreach ($d in $sorted) {
        try { [System.IO.Directory]::Delete($d, $false) } catch { $ok = $false }
    }
    return $ok
}

# ---------------------------------------------------------------------
# Hash
# ---------------------------------------------------------------------
function ConvertTo-Hex {
    param([byte[]]$Bytes)
    $sb = New-Object System.Text.StringBuilder
    foreach ($b in $Bytes) { [void]$sb.Append($b.ToString('x2')) }
    return $sb.ToString()
}

function Get-FileSha256 {
    param([Parameter(Mandatory = $true)][string]$Path)
    $sha = [System.Security.Cryptography.SHA256]::Create()
    $fs = New-Object System.IO.FileStream($Path, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::ReadWrite)
    try { return (ConvertTo-Hex ($sha.ComputeHash($fs))) }
    finally { $fs.Dispose(); $sha.Dispose() }
}

function Get-StreamSha256 {
    param([System.IO.Stream]$Stream)
    $sha = [System.Security.Cryptography.SHA256]::Create()
    try { return (ConvertTo-Hex ($sha.ComputeHash($Stream))) }
    finally { $sha.Dispose() }
}

# ---------------------------------------------------------------------
# Texto / logs
# ---------------------------------------------------------------------
function Write-TextFileUtf8 {
    param([string]$Path, [string]$Text)
    [System.IO.File]::WriteAllText($Path, $Text, (New-Object System.Text.UTF8Encoding($false)))
}

function Add-CsvLogLine {
    param([string]$LogFile, [string]$Header, [string[]]$Fields)
    if (-not (Test-Path -LiteralPath $LogFile)) { Write-TextFileUtf8 $LogFile ($Header + "`r`n") }
    $q = @()
    foreach ($f in $Fields) { $q += ('"' + (([string]$f) -replace '"', '""') + '"') }
    $line = ($q -join ',') + "`r`n"
    [System.IO.File]::AppendAllText($LogFile, $line, (New-Object System.Text.UTF8Encoding($false)))
}

function Get-AvalonVersion {
    param([string]$ProjectRoot)
    $v = Join-Path $ProjectRoot 'VERSION'
    if (Test-Path -LiteralPath $v) { return ([System.IO.File]::ReadAllText($v).Trim()) }
    return 'desconhecida'
}

# ---------------------------------------------------------------------
# Enumeracao de arquivos do projeto (nao segue links/juncoes)
# ---------------------------------------------------------------------
function Test-NameExcluded {
    param([string]$Name, [string[]]$Patterns)
    foreach ($p in $Patterns) { if ($Name -like $p) { return $true } }
    return $false
}

function Add-SkippedLink {
    param($Skipped, [string]$Root, [string]$FullPath)
    $msg = ('{0} ({1})' -f (Get-RelativePath $Root $FullPath), (Get-ReparseKind $FullPath))
    Write-Warn ('Ignorando link/ponto de reanalise (nao e seguido nem incluido): ' + $msg)
    if ($null -ne $Skipped) { [void]$Skipped.Add($msg) }
}

function Get-ProjectFileList {
    # Lista os arquivos do projeto SEM seguir links simbolicos/juncoes (de arquivos ou de pastas).
    # Itens ignorados sao relatados e, se $Skipped (ArrayList) for informado, acrescentados a ele.
    # A raiz do projeto nao pode ser link/juncao. A pasta .git e INCLUIDA (ver DECISIONS D-004).
    param(
        [Parameter(Mandatory = $true)][string]$Root,
        [string[]]$ExtraDirExclude = @(),
        $Skipped = $null
    )
    $Root = (Resolve-FullPath $Root).TrimEnd('\')
    if (-not [System.IO.Directory]::Exists($Root)) { throw ('Raiz do projeto nao encontrada: ' + $Root) }
    Assert-NotReparse $Root 'A raiz do projeto'
    $dirEx = @(Get-AvalonDirExclude) + @($ExtraDirExclude)
    $fileEx = @(Get-AvalonFileExclude)
    $result = New-Object System.Collections.ArrayList
    $stack = New-Object System.Collections.Stack
    $stack.Push($Root)
    while ($stack.Count -gt 0) {
        $dir = [string]$stack.Pop()
        foreach ($d in [System.IO.Directory]::GetDirectories($dir)) {
            $name = [System.IO.Path]::GetFileName($d)
            if (Test-NameExcluded $name $dirEx) { continue }
            if (Test-IsReparse $d) { Add-SkippedLink $Skipped $Root $d; continue }
            $stack.Push($d)
        }
        foreach ($f in [System.IO.Directory]::GetFiles($dir)) {
            $name = [System.IO.Path]::GetFileName($f)
            if (Test-NameExcluded $name $fileEx) { continue }
            if (Test-IsReparse $f) { Add-SkippedLink $Skipped $Root $f; continue }
            $fi = New-Object System.IO.FileInfo($f)
            [void]$result.Add([pscustomobject]@{
                Root          = $Root
                FullName      = $f
                RelPath       = (Get-RelativePath $Root $f)
                Length        = $fi.Length
                LastWriteTime = $fi.LastWriteTime
            })
        }
    }
    return @($result | Sort-Object RelPath)
}

# ---------------------------------------------------------------------
# ZIP: criacao com manifesto SHA-256 interno e verificacao
# (Compress-Archive NAO e usado: no PS 5.1 grava barras invertidas nos nomes - D-001)
# ---------------------------------------------------------------------
function New-ZipWithManifest {
    param(
        [Parameter(Mandatory = $true)][string]$ZipPath,
        [object[]]$Files = @(),
        [hashtable]$ExtraText = @{}
    )
    if (Test-Path -LiteralPath $ZipPath) { throw ('Recusando sobrescrever arquivo existente: ' + $ZipPath) }
    $hashes = [ordered]@{}
    $utf8 = New-Object System.Text.UTF8Encoding($false)
    $fs = New-Object System.IO.FileStream($ZipPath, [System.IO.FileMode]::CreateNew, [System.IO.FileAccess]::ReadWrite, [System.IO.FileShare]::None)
    $zip = $null
    $done = $false
    try {
        $zip = New-Object System.IO.Compression.ZipArchive($fs, [System.IO.Compression.ZipArchiveMode]::Create, $false)
        $buf = New-Object byte[] 81920
        foreach ($f in $Files) {
            # Corrida: o arquivo (ou uma pasta do caminho) pode ter virado link/juncao depois da listagem; nesse caso o
            # backup falha (nunca segue o link). Janela residual: entre esta checagem e a abertura (ver DECISIONS D-018).
            if ($null -ne $f.PSObject.Properties['Root']) {
                if (-not (Test-NoReparseInPath $f.Root $f.FullName)) { throw ('O arquivo (ou uma pasta do caminho) virou link/juncao durante o backup (recusado): ' + $f.RelPath) }
            }
            elseif (Test-IsReparse $f.FullName) { throw ('O arquivo virou link durante o backup (recusado): ' + $f.RelPath) }
            $entry = $zip.CreateEntry($f.RelPath, [System.IO.Compression.CompressionLevel]::Optimal)
            $lw = $f.LastWriteTime
            if ($lw.Year -lt 1980 -or $lw.Year -gt 2107) { $lw = [datetime]'1980-01-01' }
            $entry.LastWriteTime = New-Object System.DateTimeOffset -ArgumentList $lw
            $sha = [System.Security.Cryptography.SHA256]::Create()
            $in = New-Object System.IO.FileStream($f.FullName, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::ReadWrite)
            $out = $entry.Open()
            try {
                while (($n = $in.Read($buf, 0, $buf.Length)) -gt 0) {
                    $out.Write($buf, 0, $n)
                    [void]$sha.TransformBlock($buf, 0, $n, $null, 0)
                }
                [void]$sha.TransformFinalBlock($buf, 0, 0)
                $hashes[$f.RelPath] = (ConvertTo-Hex $sha.Hash)
            }
            finally { $out.Dispose(); $in.Dispose(); $sha.Dispose() }
        }
        foreach ($name in $ExtraText.Keys) {
            $bytes = $utf8.GetBytes([string]$ExtraText[$name])
            $entry = $zip.CreateEntry([string]$name, [System.IO.Compression.CompressionLevel]::Optimal)
            $out = $entry.Open()
            try { $out.Write($bytes, 0, $bytes.Length) } finally { $out.Dispose() }
            $sha2 = [System.Security.Cryptography.SHA256]::Create()
            try { $hashes[[string]$name] = (ConvertTo-Hex ($sha2.ComputeHash($bytes))) } finally { $sha2.Dispose() }
        }
        $mName = Get-ManifestEntryName
        if ($hashes.Contains($mName)) { throw ('Nome reservado presente no projeto: ' + $mName) }
        $lines = @()
        foreach ($k in $hashes.Keys) { $lines += ($hashes[$k] + '  ' + $k) }
        $mBytes = $utf8.GetBytes(($lines -join "`n") + "`n")
        $mEntry = $zip.CreateEntry($mName, [System.IO.Compression.CompressionLevel]::Optimal)
        $mOut = $mEntry.Open()
        try { $mOut.Write($mBytes, 0, $mBytes.Length) } finally { $mOut.Dispose() }
        $done = $true
    }
    finally {
        if ($null -ne $zip) { $zip.Dispose() } else { $fs.Dispose() }
        if (-not $done) {
            # Remove apenas o ZIP parcial que ESTE processo acabou de criar.
            if (Test-Path -LiteralPath $ZipPath) { Remove-Item -LiteralPath $ZipPath -Force -ErrorAction SilentlyContinue }
        }
    }
    return $hashes
}

function Read-ZipEntryText {
    # Le uma entrada do ZIP como texto UTF-8 (estrito) com limite REAL de bytes: nao confia no tamanho declarado.
    param($Entry, [long]$MaxBytes)
    $in = $Entry.Open()
    $ms = New-Object System.IO.MemoryStream
    try {
        $buf = New-Object byte[] 65536
        $total = 0L
        while (($n = $in.Read($buf, 0, $buf.Length)) -gt 0) {
            $total += $n
            if ($total -gt $MaxBytes) { throw ('entrada maior que o limite de {0} bytes: {1}' -f $MaxBytes, $Entry.FullName) }
            $ms.Write($buf, 0, $n)
        }
        return (New-Object System.Text.UTF8Encoding($false, $true)).GetString($ms.ToArray())
    }
    finally { $in.Dispose(); $ms.Dispose() }
}

function Get-ZipEntryHash {
    # SHA-256 do conteudo descompactado, lendo no maximo $MaxBytes (protege contra cabecalho que subestima o tamanho).
    param($Entry, [long]$MaxBytes)
    $sha = [System.Security.Cryptography.SHA256]::Create()
    $in = $Entry.Open()
    try {
        $buf = New-Object byte[] 81920
        $total = 0L
        while (($n = $in.Read($buf, 0, $buf.Length)) -gt 0) {
            $total += $n
            if ($total -gt $MaxBytes) { throw ('conteudo real maior que o declarado: ' + $Entry.FullName) }
            [void]$sha.TransformBlock($buf, 0, $n, $null, 0)
        }
        [void]$sha.TransformFinalBlock($buf, 0, 0)
        return (ConvertTo-Hex $sha.Hash)
    }
    finally { $in.Dispose(); $sha.Dispose() }
}

function Read-ManifestFromZip {
    # Retorna hashtable nome -> sha256 lida do manifesto interno; lanca excecao se invalido, duplicado ou grande demais.
    param($Zip, [long]$MaxBytes = 33554432)
    $mName = Get-ManifestEntryName
    $found = @($Zip.Entries | Where-Object { $_.FullName -ieq $mName })
    if ($found.Count -eq 0) { throw ('manifesto interno ausente (' + $mName + ')') }
    if ($found.Count -gt 1) { throw ('manifesto interno duplicado (' + $mName + ')') }
    $text = Read-ZipEntryText $found[0] $MaxBytes
    $man = @{}
    foreach ($line in ($text -split "`n")) {
        $l = $line.TrimEnd("`r")
        if ($l.Length -eq 0) { continue }
        if ($l -match '^([0-9a-f]{64})  (.+)$') {
            if ($man.ContainsKey($Matches[2])) { throw ('entrada duplicada no manifesto interno: ' + $Matches[2]) }
            $man[$Matches[2]] = $Matches[1]
        }
        else { throw ('linha invalida no manifesto interno: ' + $l) }
    }
    return $man
}

function Test-ZipAgainstManifest {
    # Le TODAS as entradas do ZIP e confere o SHA-256 de cada uma contra o manifesto interno.
    # Detecta entradas duplicadas. Se $ExpectedHashes for informado (hashes medidos no disco), confere tambem.
    param([Parameter(Mandatory = $true)][string]$ZipPath, $ExpectedHashes = $null)
    $problems = New-Object System.Collections.ArrayList
    $count = 0
    $zip = $null
    try {
        $zip = [System.IO.Compression.ZipFile]::OpenRead($ZipPath)
        $mName = Get-ManifestEntryName
        $man = Read-ManifestFromZip $zip
        $seen = @{}
        foreach ($e in $zip.Entries) {
            if ($e.FullName -ieq $mName) { continue }
            if ($e.FullName.EndsWith('/')) { continue }
            $count++
            if ($seen.ContainsKey($e.FullName)) { [void]$problems.Add('entrada duplicada: ' + $e.FullName); continue }
            $seen[$e.FullName] = $true
            if (-not $man.ContainsKey($e.FullName)) { [void]$problems.Add('entrada fora do manifesto: ' + $e.FullName); continue }
            $h = $null
            try { $h = Get-ZipEntryHash $e $e.Length } catch { [void]$problems.Add($_.Exception.Message); continue }
            if ($h -ne $man[$e.FullName]) { [void]$problems.Add('hash divergente: ' + $e.FullName) }
        }
        foreach ($k in $man.Keys) {
            if (-not $seen.ContainsKey($k)) { [void]$problems.Add('arquivo ausente no ZIP: ' + $k) }
        }
        if ($null -ne $ExpectedHashes) {
            foreach ($k in $ExpectedHashes.Keys) {
                if (-not $man.ContainsKey($k)) { [void]$problems.Add('esperado e ausente no manifesto: ' + $k) }
                elseif ($man[$k] -ne $ExpectedHashes[$k]) { [void]$problems.Add('hash do disco difere do ZIP: ' + $k) }
            }
            if ($ExpectedHashes.Count -ne $man.Count) { [void]$problems.Add('quantidade de arquivos difere do esperado') }
        }
    }
    catch { [void]$problems.Add('erro ao ler o ZIP: ' + $_.Exception.Message) }
    finally { if ($null -ne $zip) { $zip.Dispose() } }
    return [pscustomobject]@{ Ok = ($problems.Count -eq 0); Problems = @($problems); EntryCount = $count }
}

function Export-ZipEntryToFile {
    # Extrai uma entrada para um arquivo NOVO (falha se ja existir), com limite REAL de bytes ($MaxBytes, normalmente
    # o tamanho declarado), e devolve o SHA-256 calculado durante a gravacao. O chamador compara com o esperado.
    param($Entry, [string]$DestFile, [long]$MaxBytes)
    $dir = Split-Path -Parent $DestFile
    if (-not [System.IO.Directory]::Exists($dir)) { [void][System.IO.Directory]::CreateDirectory($dir) }
    $sha = [System.Security.Cryptography.SHA256]::Create()
    $in = $Entry.Open()
    $out = New-Object System.IO.FileStream($DestFile, [System.IO.FileMode]::CreateNew, [System.IO.FileAccess]::Write, [System.IO.FileShare]::None)
    try {
        $buf = New-Object byte[] 81920
        $total = 0L
        while (($n = $in.Read($buf, 0, $buf.Length)) -gt 0) {
            $total += $n
            if ($total -gt $MaxBytes) { throw ('conteudo real maior que o declarado: ' + $Entry.FullName) }
            $out.Write($buf, 0, $n)
            [void]$sha.TransformBlock($buf, 0, $n, $null, 0)
        }
        [void]$sha.TransformFinalBlock($buf, 0, 0)
        $out.Flush($true)
        return (ConvertTo-Hex $sha.Hash)
    }
    finally { $out.Dispose(); $in.Dispose(); $sha.Dispose() }
}

# ---------------------------------------------------------------------
# Backup ZIP do projeto (usado por Backup.ps1, Checkpoint.ps1 e Apply-Update.ps1)
# ---------------------------------------------------------------------
function Invoke-ProjectBackup {
    param(
        [Parameter(Mandatory = $true)][string]$ProjectRoot,
        [string]$BackupRoot = '',
        [string]$Label = ''
    )
    $ProjectRoot = (Resolve-FullPath $ProjectRoot).TrimEnd('\')
    $BackupRoot = Get-BackupRoot $ProjectRoot $BackupRoot
    $stamp = (Get-Date).ToString('yyyyMMdd_HHmmss')
    $safe = ($Label -replace '[^A-Za-z0-9_-]', '-')
    if ($safe.Length -gt 40) { $safe = $safe.Substring(0, 40) }
    $base = 'Avalon_' + $stamp
    if ($safe) { $base = $base + '_' + $safe }
    $zipPath = Join-Path $BackupRoot ($base + '.zip')
    $i = 2
    while (Test-Path -LiteralPath $zipPath) {
        $zipPath = Join-Path $BackupRoot ('{0}_{1}.zip' -f $base, $i)
        $i++
    }
    $skipped = New-Object System.Collections.ArrayList
    $files = @(Get-ProjectFileList -Root $ProjectRoot -Skipped $skipped)
    if ($files.Count -eq 0) { throw 'Nenhum arquivo encontrado para backup.' }
    Write-Info ('Compactando {0} arquivos...' -f $files.Count)
    $hashes = New-ZipWithManifest -ZipPath $zipPath -Files $files
    Write-Info 'Verificando integridade do ZIP (relendo e conferindo cada arquivo)...'
    $check = Test-ZipAgainstManifest -ZipPath $zipPath -ExpectedHashes $hashes
    if (-not $check.Ok) {
        throw ('Backup FALHOU na verificacao (ZIP mantido para analise: {0}): {1}' -f $zipPath, ($check.Problems -join '; '))
    }
    $info = Get-Item -LiteralPath $zipPath
    $zipSha = Get-FileSha256 $zipPath
    $zipName = Split-Path -Leaf $zipPath
    [System.IO.File]::WriteAllText(($zipPath + '.sha256'), ($zipSha + '  ' + $zipName + "`r`n"), [System.Text.Encoding]::ASCII)
    if ($skipped.Count -gt 0) {
        # Registro dos itens NAO incluidos (links/juncoes/pontos de reanalise): o backup esta INCOMPLETO em relacao a pasta.
        Write-TextFileUtf8 ($zipPath + '.skipped.txt') ((@($skipped) -join "`r`n") + "`r`n")
    }
    $ts = (Get-Date).ToString('yyyy-MM-ddTHH:mm:sszzz')
    Add-CsvLogLine (Join-Path $BackupRoot 'backups.csv') 'timestamp,name,bytes,sha256,files,label' @($ts, $zipName, [string]$info.Length, $zipSha, [string]$check.EntryCount, $Label)
    return [pscustomobject]@{
        Path       = $zipPath
        Name       = $zipName
        Bytes      = $info.Length
        Sha256     = $zipSha
        FileCount  = $check.EntryCount
        Timestamp  = $ts
        BackupRoot = $BackupRoot
        Skipped    = @($skipped)
    }
}

# ---------------------------------------------------------------------
# Git e processos filhos
# ---------------------------------------------------------------------
function Test-GitAvailable {
    return ($null -ne (Get-Command git -ErrorAction SilentlyContinue))
}

function Test-GitRepo {
    param([string]$Root)
    return (Test-Path -LiteralPath (Join-Path $Root '.git'))
}

function Invoke-Git {
    # Executa git no diretorio $Root. Nunca lanca excecao por stderr (PS 5.1 trata stderr como erro).
    param([string]$Root, [string[]]$GitArgs)
    $old = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    $code = 1
    $out = $null
    try {
        $out = & git -C $Root @GitArgs 2>&1
        $code = $LASTEXITCODE
    }
    finally { $ErrorActionPreference = $old }
    $lines = @()
    if ($null -ne $out) { foreach ($o in @($out)) { $lines += [string]$o } }
    return [pscustomobject]@{ ExitCode = $code; Output = $lines }
}

function Get-PowerShellExe {
    $p = $null
    try { $p = (Get-Process -Id $PID).Path } catch { $p = $null }
    if ($p) {
        $leaf = (Split-Path -Leaf $p).ToLowerInvariant()
        if ($leaf -eq 'powershell.exe' -or $leaf -eq 'pwsh.exe' -or $leaf -eq 'pwsh') { return $p }
    }
    return 'powershell.exe'
}

function Invoke-ScriptChild {
    # Executa outro script .ps1 em processo isolado; mostra a saida e devolve o codigo de saida.
    param([Parameter(Mandatory = $true)][string]$ScriptPath, [string[]]$ScriptArgs)
    $all = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $ScriptPath)
    if ($ScriptArgs) { $all += $ScriptArgs }
    $exe = Get-PowerShellExe
    $old = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    $code = 1
    try {
        & $exe @all 2>&1 | ForEach-Object { Write-Host ([string]$_) }
        $code = $LASTEXITCODE
    }
    finally { $ErrorActionPreference = $old }
    return $code
}

# ---------------------------------------------------------------------
# Injecao de falhas (SOMENTE para testes; inerte se AVALON_FAULT nao estiver definida - DECISIONS D-016).
# AVALON_FAULT="<ponto>[:<n>[:<modo>]]": dispara na n-esima passagem (padrao 1) pelo ponto. Modo "exit" (padrao)
# encerra o processo abruptamente, sem catch/finally, simulando queda; "throw" lanca uma excecao comum.
# Modos "delete", "corrupt" (troca 1 byte, mesmo tamanho) e "truncate" (corta 1 byte), so com -Target: adulteram o
# arquivo indicado e a execucao CONTINUA (simulam copia incompleta ou divergente, para provar que a verificacao a detecta).
# ---------------------------------------------------------------------
$script:FaultHits = @{}

function Invoke-FaultPoint {
    param([string]$Name, [string]$Target = '')
    $f = $env:AVALON_FAULT
    if (-not $f) { return }
    $parts = $f.Split(':')
    if ($parts[0] -ne $Name) { return }
    $n = 1
    if ($parts.Count -gt 1 -and $parts[1]) { $n = [int]$parts[1] }
    $mode = 'exit'
    if ($parts.Count -gt 2 -and $parts[2]) { $mode = $parts[2] }
    $cur = 0
    if ($script:FaultHits.ContainsKey($Name)) { $cur = $script:FaultHits[$Name] }
    $cur++
    $script:FaultHits[$Name] = $cur
    if ($cur -ne $n) { return }
    if ($mode -eq 'throw') { throw ('FAULT_INJECTION: ' + $Name) }
    if (@('delete', 'corrupt', 'truncate') -contains $mode) {
        if ($Target -and [System.IO.File]::Exists($Target)) {
            if ($mode -eq 'delete') { [System.IO.File]::Delete($Target) }
            else {
                $fs = New-Object System.IO.FileStream($Target, [System.IO.FileMode]::Open, [System.IO.FileAccess]::ReadWrite, [System.IO.FileShare]::None)
                try {
                    if ($mode -eq 'truncate') { $fs.SetLength($fs.Length - 1) }
                    else { $b0 = $fs.ReadByte(); $fs.Position = 0; $fs.WriteByte([byte]($b0 -bxor 1)) }
                }
                finally { $fs.Dispose() }
            }
        }
        return
    }
    [System.Environment]::Exit(99)
}

# ---------------------------------------------------------------------
# Trava, JSON atomico, journal e transacoes (usados por Apply-Update.ps1, Validate.ps1 e Checkpoint.ps1)
# ---------------------------------------------------------------------
function Get-ExclusiveLock {
    # Trava exclusiva liberada automaticamente pelo sistema se o processo morrer. Devolve o FileStream (dar Dispose).
    param([string]$LockFile)
    try {
        return (New-Object System.IO.FileStream($LockFile, [System.IO.FileMode]::OpenOrCreate, [System.IO.FileAccess]::ReadWrite, [System.IO.FileShare]::None))
    }
    catch { throw ('Outra execucao esta em andamento (ou o arquivo de trava esta bloqueado): ' + $LockFile) }
}

function Write-JsonAtomic {
    # Grava JSON de forma atomica: escreve <path>.new, forca o flush em disco e troca pelo arquivo final.
    # Se o processo morrer no meio, o arquivo final fica inteiro (versao antiga ou nova), nunca pela metade.
    param([string]$Path, $Object)
    $json = ConvertTo-Json -InputObject $Object -Depth 8
    $bytes = (New-Object System.Text.UTF8Encoding($false)).GetBytes($json + "`n")
    $tmp = $Path + '.new'
    $fs = New-Object System.IO.FileStream($tmp, [System.IO.FileMode]::Create, [System.IO.FileAccess]::Write, [System.IO.FileShare]::None)
    try { $fs.Write($bytes, 0, $bytes.Length); $fs.Flush($true) } finally { $fs.Dispose() }
    # File.Replace exige um caminho de backup valido no Windows PowerShell 5.1.
    # O backup exclusivo fica na mesma pasta e so e removido apos conferir o SHA-256 final.
    if (-not [System.IO.File]::Exists($Path)) { [System.IO.File]::Move($tmp, $Path); return }
    $bak = $Path + '.bak_' + [guid]::NewGuid().ToString('N').Substring(0, 8)
    while ([System.IO.File]::Exists($bak)) { $bak = $Path + '.bak_' + [guid]::NewGuid().ToString('N').Substring(0, 8) }
    try { [System.IO.File]::Replace($tmp, $Path, $bak) }
    catch {
        $err = $_.Exception.Message
        if ((-not [System.IO.File]::Exists($Path)) -and [System.IO.File]::Exists($bak)) {
            try { [System.IO.File]::Move($bak, $Path) }
            catch { throw ('Falha ao substituir {0} ({1}); a copia anterior esta preservada em {2}' -f $Path, $err, $bak) }
        }
        throw ('Falha ao substituir {0}: {1}' -f $Path, $err)
    }
    $sha = [System.Security.Cryptography.SHA256]::Create()
    try { $want = ConvertTo-Hex ($sha.ComputeHash($bytes)) } finally { $sha.Dispose() }
    if ((Get-FileSha256 $Path) -ne $want) { throw ('Gravacao de {0} nao confere com o esperado; a copia anterior esta preservada em {1}' -f $Path, $bak) }
    try { [System.IO.File]::Delete($bak) }
    catch { Write-Warn ('Nao foi possivel apagar o backup temporario (pode apaga-lo): ' + $bak) }
}

function Read-JsonFile {
    # Devolve o objeto ou $null se o arquivo nao existir ou estiver ilegivel/corrompido.
    # Recupera o backup mais novo se uma queda deixar o destino ausente durante File.Replace.
    param([string]$Path)
    $src = $Path
    if (-not [System.IO.File]::Exists($src)) {
        $src = $null
        $dir = [System.IO.Path]::GetDirectoryName($Path)
        if ($dir -and [System.IO.Directory]::Exists($dir)) {
            foreach ($b in [System.IO.Directory]::GetFiles($dir, [System.IO.Path]::GetFileName($Path) + '.bak_*')) {
                if (($null -eq $src) -or ([System.IO.File]::GetLastWriteTimeUtc($b) -gt [System.IO.File]::GetLastWriteTimeUtc($src))) { $src = $b }
            }
        }
        if ($null -eq $src) { return $null }
    }
    try { return ([System.IO.File]::ReadAllText($src) | ConvertFrom-Json) } catch { return $null }
}

function Add-JournalLine {
    # Acrescenta uma linha ao journal e forca o flush em disco ANTES de retornar (write-ahead).
    param([string]$JournalFile, [string]$Line)
    $bytes = (New-Object System.Text.UTF8Encoding($false)).GetBytes($Line + "`n")
    $fs = New-Object System.IO.FileStream($JournalFile, [System.IO.FileMode]::Append, [System.IO.FileAccess]::Write, [System.IO.FileShare]::Read)
    try { $fs.Write($bytes, 0, $bytes.Length); $fs.Flush($true) } finally { $fs.Dispose() }
}

function Read-JournalLines {
    # Linhas completas do journal. A ultima linha sem "\n" (possivelmente truncada por queda) e ignorada.
    param([string]$JournalFile)
    if (-not [System.IO.File]::Exists($JournalFile)) { return @() }
    $parts = [System.IO.File]::ReadAllText($JournalFile).Split("`n")
    $lines = @()
    for ($i = 0; $i -lt ($parts.Count - 1); $i++) {
        $l = $parts[$i].TrimEnd("`r")
        if ($l.Length -gt 0) { $lines += $l }
    }
    return @($lines)
}

function Get-TransactionRoot { param([string]$BackupRoot) return (Join-Path $BackupRoot 'transactions') }
function Get-TerminalTxStatuses { return @('committed', 'rolled_back', 'discarded') }

function Get-IncompleteTransactions {
    # Transacoes de atualizacao que nao terminaram (queda, erro ou rollback incompleto). Mais recentes primeiro.
    param([string]$BackupRoot, [string]$IgnoreId = '')
    $root = Get-TransactionRoot $BackupRoot
    if (-not [System.IO.Directory]::Exists($root)) { return @() }
    $res = New-Object System.Collections.ArrayList
    foreach ($d in [System.IO.Directory]::GetDirectories($root)) {
        $id = [System.IO.Path]::GetFileName($d)
        if ($id -notlike 'tx_*') { continue }
        if ($IgnoreId -and ($id -eq $IgnoreId)) { continue }
        $st = Read-JsonFile (Join-Path $d 'state.json')
        $status = 'sem-estado'
        $upd = ''
        if ($null -ne $st) {
            $names = @($st.PSObject.Properties.Name)
            if ($names -contains 'status') { $status = [string]$st.status }
            if ($names -contains 'updated') { $upd = [string]$st.updated }
        }
        if ((Get-TerminalTxStatuses) -contains $status) { continue }
        [void]$res.Add([pscustomobject]@{ Id = $id; Dir = $d; Status = $status; Updated = $upd })
    }
    return @($res | Sort-Object Id -Descending)
}
