#requires -Version 5.1
[CmdletBinding()]
param([Parameter(Mandatory,Position=0)][string]$Zip)

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.IO.Compression.FileSystem
Add-Type -AssemblyName System.IO.Compression
$archiveFile = Get-Item -LiteralPath $Zip
if ($archiveFile.Name -notmatch '^RUMBLE-MelonLoader-(?<tag>[0-9A-Za-z.\-]+?)-win-x64(?<small>-small)?\.zip$') {
    throw 'Use the original filename from the GitHub release.'
}
$tag = $Matches.tag
$edition = if ($Matches.small) { 'small' } else { 'bundled' }
$launcherText = [IO.File]::ReadAllText((Join-Path $PSScriptRoot 'Compatibility/RumblePatch.ps1'))
$checkedOutVersion = [regex]::Match($launcherText,"(?m)^\x24package = '([^']+)'").Groups[1].Value
if ($tag -cne $checkedOutVersion) { throw "To compare this ZIP to its published source, check out tag v$tag and run its verifier." }
$receiptDir = Join-Path $PSScriptRoot "manifests/$tag"

function Read-Manifest([string]$Path) {
    $map = [Collections.Generic.Dictionary[string,string]]::new([StringComparer]::Ordinal)
    foreach ($line in [IO.File]::ReadAllLines($Path)) {
        if ($line -notmatch '^([A-Fa-f0-9]{64})  (.+)$') { throw "Invalid checksum line in $Path" }
        $map.Add($Matches[2],$Matches[1].ToUpperInvariant())
    }
    return ,$map
}

function Get-StreamHash([IO.Stream]$Stream) {
    $algorithm = [Security.Cryptography.SHA256]::Create()
    try { return [BitConverter]::ToString($algorithm.ComputeHash($Stream)).Replace('-','') }
    finally { $algorithm.Dispose() }
}

function Check-File([string]$Path,[string]$Expected) {
    if ((Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash -ne $Expected) { throw "File differs: $Path" }
}

function Check-Source($Entry,[string]$Tree) {
    $base = (Resolve-Path -LiteralPath $Tree).Path
    $paths = [Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    foreach ($file in (Get-ChildItem -LiteralPath $base -Recurse -File -Force)) {
        $relative = $file.FullName.Substring($base.Length+1).Replace('\','/')
        [void]$paths.Add($relative)
    }
    $stream = $Entry.Open()
    try {
        $source = [IO.Compression.ZipArchive]::new($stream,[IO.Compression.ZipArchiveMode]::Read,$true)
        try {
            foreach ($part in $source.Entries) {
                if (!$paths.Remove($part.FullName)) { throw "Unexpected source entry: $($part.FullName)" }
                $bytes = $part.Open()
                try { Check-File (Join-Path $base $part.FullName) (Get-StreamHash $bytes) } finally { $bytes.Dispose() }
            }
            if ($paths.Count) { throw "Missing source entries in $($Entry.FullName)" }
            return $source.Entries.Count
        } finally { $source.Dispose() }
    } finally { $stream.Dispose() }
}

$release = Read-Manifest (Join-Path $receiptDir 'SHA256SUMS.txt')
if (!$release.ContainsKey($archiveFile.Name)) { throw "Unlisted archive for $tag" }
Check-File $archiveFile.FullName $release[$archiveFile.Name]
$manifest = Join-Path $receiptDir "contents-$edition.txt"
$expected = Read-Manifest $manifest
$expected.Add('SHA256SUMS.txt',(Get-FileHash -LiteralPath $manifest).Hash)
$total = $expected.Count
$sourceCount = 0
$archive = [IO.Compression.ZipFile]::OpenRead($archiveFile.FullName)
try {
    foreach ($entry in $archive.Entries) {
        $path = $entry.FullName
        if (!$expected.ContainsKey($path)) { throw "Unexpected or duplicate entry: $path" }
        $stream = $entry.Open()
        try { $hash = Get-StreamHash $stream } finally { $stream.Dispose() }
        if ($hash -ne $expected[$path]) { throw "Archive entry differs: $path" }
        [void]$expected.Remove($path)
        if ($path -in @('README.md','SOURCES.md','Install RUMBLE Patch.cmd')) {
            Check-File (Join-Path $PSScriptRoot "Compatibility/TestKit/$path") $hash
        } elseif ($path -match '^(Compatibility|docs|licenses)/') {
            Check-File (Join-Path $PSScriptRoot $path) $hash
        } elseif ($path -ceq 'source/Il2CppInterop-patched.zip') {
            $sourceCount += Check-Source $entry (Join-Path $PSScriptRoot 'source/Il2CppInterop')
        } elseif ($path -ceq 'source/UniverseLib-Rumble-patched.zip') {
            $sourceCount += Check-Source $entry (Join-Path $PSScriptRoot 'source/UniverseLib')
        } elseif ($path -ceq 'source/UnityExplorer-Rumble-patched.zip') {
            $sourceCount += Check-Source $entry (Join-Path $PSScriptRoot 'source/UnityExplorer')
        } elseif ($path -ceq 'source/BindingGenerator-patched.zip') {
            $sourceCount += Check-Source $entry (Join-Path $PSScriptRoot 'source/BindingGenerator')
        }
    }
    if ($expected.Count) { throw "Archive entries missing: $($expected.Keys -join ', ')" }
} finally { $archive.Dispose() }
Write-Output "Verified $($archiveFile.Name), $total archive entries and $sourceCount library source files."
