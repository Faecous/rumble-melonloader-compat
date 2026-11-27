#requires -Version 5.1

# Receipts through dev.9 and most new entries mirror the original game path.
function Get-RumbleBackupOriginal([string]$Backup,$Row) {
    $name = $Row.path
    if ($null -ne $Row.originalFile) {
        if ($Row.originalFile -isnot [string] -or $Row.originalFile -cnotmatch '\Af[0-9a-f]{8}\.bak\z') {
            throw 'The backup receipt contains an invalid original filename.'
        }
        $name = $Row.originalFile
    }
    return Join-Path (Join-Path $Backup 'original') $name
}

# Existing backups can be on another drive. Collect the complete tree, including
# empty folders, and reject junctions before copying or removing anything.
function Get-RumbleBackupTree([string]$Root) {
    $dir = Get-Item -Force -LiteralPath $Root
    $rows = @{}
    $pending = [Collections.Generic.Stack[IO.DirectoryInfo]]::new()
    $pending.Push($dir)
    while ($pending.Count) {
        $current = $pending.Pop()
        if ($current.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw "Backup contains a link: $($current.FullName)" }
        foreach ($entry in $current.EnumerateFileSystemInfos()) {
            if ($entry.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw "Backup contains a link: $($entry.FullName)" }
            $rel = $entry.FullName.Substring($dir.FullName.Length + 1)
            if ($entry -is [IO.DirectoryInfo]) { $rows[$rel] = '/'; $pending.Push($entry) }
            else { $rows[$rel] = (Get-FileHash -LiteralPath $entry.FullName -Algorithm SHA256).Hash }
        }
    }
    return $rows
}

function Test-RumbleBackupTree($Expected,$Actual,[switch]$AllowExtra) {
    if (!$AllowExtra -and $Expected.Count -ne $Actual.Count) { return $false }
    foreach ($name in $Expected.Keys) {
        if (!$Actual.ContainsKey($name) -or $Actual[$name] -ne $Expected[$name]) { return $false }
    }
    return $true
}

function Get-RumbleBackupFingerprint($Tree) {
    $names = [string[]]@($Tree.Keys)
    [array]::Sort($names,[StringComparer]::Ordinal)
    $list = [Text.StringBuilder]::new()
    foreach ($name in $names) { [void]$list.Append($name.Length).Append(':').Append($name).Append('=').AppendLine($Tree[$name]) }
    $hash = [Security.Cryptography.SHA256]::Create()
    try { return [BitConverter]::ToString($hash.ComputeHash([Text.Encoding]::UTF8.GetBytes($list.ToString()))).Replace('-','') }
    finally { $hash.Dispose() }
}

function Move-RumbleOwnedBackup([IO.DirectoryInfo]$Source,[string]$LegacyRoot,[string]$DestinationRoot) {
    $oldBase = (Get-Item -LiteralPath $LegacyRoot).FullName
    $base = (Get-Item -LiteralPath $DestinationRoot).FullName
    if ($Source.Parent.FullName -ne $oldBase -or $Source.FullName.StartsWith($base+'\',[StringComparison]::OrdinalIgnoreCase) -or
        $Source.Name -notmatch '^(steam06-\d{8}-\d{6}-[a-f\d]{8}|before-metadata108-\d{8}-\d{6})$') { throw 'Unexpected legacy backup location.' }
    $files = Get-RumbleBackupTree $Source.FullName
    $imports = Join-Path $base 'imports'
    [void][IO.Directory]::CreateDirectory($imports)
    if ((Get-Item -Force -LiteralPath $imports).Attributes -band [IO.FileAttributes]::ReparsePoint) { throw "Unexpected link at $imports" }
    $record = Join-Path $imports ($Source.Name + '.json')
    if ([IO.File]::Exists($record)) {
        $previous = Get-Content -Raw -LiteralPath $record | ConvertFrom-Json
        if ($previous.source -ne $Source.FullName -or $previous.folder -notmatch ('^'+[regex]::Escape($Source.Name)+'(?:-import-[a-f\d]{32})?$')) {
            throw "Unexpected backup transfer receipt in $record"
        }
        $dest = Join-Path $base $previous.folder
        $archived = Get-RumbleBackupTree $dest
        if ((Get-RumbleBackupFingerprint $archived) -ne $previous.digest -or !(Test-RumbleBackupTree $files $archived -AllowExtra)) {
            throw "The old and centralized backup differ. Check $dest before retrying."
        }
    } else {
        $dest = Join-Path $base $Source.Name
        if ([IO.Directory]::Exists($dest) -and !(Test-RumbleBackupTree $files (Get-RumbleBackupTree $dest))) {
            $dest += '-import-' + [guid]::NewGuid().ToString('N')
        }
        if (![IO.Directory]::Exists($dest)) {
            $incoming = Join-Path $base ('.incoming-' + $Source.Name)
            [void][IO.Directory]::CreateDirectory($incoming)
            $staged = Get-RumbleBackupTree $incoming
            foreach ($name in $files.Keys) {
                $path = Join-Path $incoming $name
                if ($files[$name] -eq '/') { [void][IO.Directory]::CreateDirectory($path); continue }
                if ($staged[$name] -eq $files[$name]) { continue }
                [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($path))
                [IO.File]::Copy((Join-Path $Source.FullName $name),$path,$true)
            }
            if (!(Test-RumbleBackupTree $files (Get-RumbleBackupTree $incoming))) { throw "Incomplete backup transfer to $incoming" }
            if ([IO.Path]::GetDirectoryName($incoming) -ne $base -or [IO.Path]::GetDirectoryName($dest) -ne $base) { throw 'Invalid backup transfer destination.' }
            [IO.Directory]::Move($incoming,$dest)
        }
        Write-RumbleText $record (([ordered]@{source=$Source.FullName;folder=[IO.Path]::GetFileName($dest);digest=(Get-RumbleBackupFingerprint $files)}) | ConvertTo-Json)
    }
    # Re-read the original before retiring it. A crash here is retryable using the central receipt.
    if (!(Test-RumbleBackupTree $files (Get-RumbleBackupTree $Source.FullName)) -or
        (Get-Item -Force -LiteralPath $Source.FullName).Parent.FullName -ne $oldBase -or [IO.Path]::GetDirectoryName($dest) -ne $base) { throw 'Backup changed during transfer.' }
    Remove-Item -LiteralPath $Source.FullName -Recurse -Force -ErrorAction Stop
    Write-Host "Collected an earlier backup in $dest"
}

function Initialize-RumbleRollbackFolder([string]$GameRoot) {
    $game = (Resolve-Path -LiteralPath $GameRoot).Path
    $base = Join-Path $game 'backups for rollback'
    [void][IO.Directory]::CreateDirectory($base)
    if ((Get-Item -Force -LiteralPath $base).Attributes -band [IO.FileAttributes]::ReparsePoint) { throw "Unexpected link at $base" }
    $old = Join-Path $env:LOCALAPPDATA 'RumbleModding/Backups'
    if ([IO.Directory]::Exists($old)) {
        if ((Get-Item -Force -LiteralPath $old).Attributes -band [IO.FileAttributes]::ReparsePoint) { throw "Unexpected link at $old" }
        foreach ($dir in (Get-ChildItem -LiteralPath $old -Directory -Filter 'steam06-*')) {
            if ($dir.Name -notmatch '^steam06-\d{8}-\d{6}-[a-f\d]{8}$') { continue }
            $receipt = Join-Path $dir.FullName 'receipt.json'
            $record = Join-Path $base ('imports/' + $dir.Name + '.json')
            if (![IO.File]::Exists($record)) {
                if (![IO.File]::Exists($receipt)) { continue }
                try { $owner = (Get-Content -Raw -LiteralPath $receipt | ConvertFrom-Json -ErrorAction Stop).gameRoot }
                catch { continue } # An unreadable receipt cannot identify its installation.
                if (!$owner -or [IO.Path]::GetFullPath($owner).TrimEnd('\','/') -ne $game.TrimEnd('\','/')) { continue }
            }
            Move-RumbleOwnedBackup $dir $old $base
        }
        # The first reader-only pilot recorded ownership in an install-history
        # report instead of an install receipt inside its backup.
        $reports = Join-Path $env:LOCALAPPDATA 'RumbleModding/Reports'
        if ([IO.Directory]::Exists($reports)) {
            foreach ($reportDir in Get-ChildItem -LiteralPath $reports -Directory) {
                $file = Join-Path $reportDir.FullName 'install-history.json'
                if (![IO.File]::Exists($file)) { continue }
                try { $history = Get-Content -Raw -LiteralPath $file | ConvertFrom-Json -ErrorAction Stop }
                catch { continue }
                if ($history.game -ne $game -or !$history.originalReaderBackup) { continue }
                $reader = [IO.Path]::GetFullPath($history.originalReaderBackup)
                if ([IO.Path]::GetDirectoryName($reader) -ne $old -or [IO.Path]::GetFileName($reader) -notmatch '^before-metadata108-\d{8}-\d{6}$') { continue }
                if ([IO.Directory]::Exists($reader)) { Move-RumbleOwnedBackup (Get-Item -LiteralPath $reader) $old $base }
            }
        }
    }
    return $base
}
