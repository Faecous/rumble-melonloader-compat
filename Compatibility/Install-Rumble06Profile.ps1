#requires -Version 7.2
[CmdletBinding(DefaultParameterSetName='Install')]
param(
    [string]$GameRoot = 'F:/Steam/steamapps/common/RUMBLE',
    [Parameter(Mandatory,ParameterSetName='Install')][string]$ProfileRoot,
    [Parameter(ParameterSetName='Install')][string]$DummyDirectory,
    [Parameter(ParameterSetName='Install')][switch]$IncludeUniverseLib,
    [Parameter(Mandatory,ParameterSetName='Restore')][string]$RestoreBackup
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'RumbleBindingCache.ps1')
$GameRoot = (Resolve-Path -LiteralPath $GameRoot).Path
$gameExe = Join-Path $GameRoot 'RUMBLE.exe'
if (!(Test-Path -LiteralPath $gameExe)) { throw "Missing $gameExe" }
$lockKey = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes($GameRoot.ToUpperInvariant())))
$lock = [Threading.Mutex]::new($false,"Local\RumbleModding-$lockKey")
try { $acquired = $lock.WaitOne(0) } catch [Threading.AbandonedMutexException] { $acquired = $true }
if (!$acquired) { $lock.Dispose(); throw 'Another loader install or restore is in progress in this game folder.' }
try {
if (Get-Process RUMBLE -ErrorAction SilentlyContinue | Where-Object Path -eq $gameExe) {
    throw 'Close RUMBLE before replacing loader files.'
}
$generator = 'MelonLoader/Dependencies/Il2CppAssemblyGenerator'
$runtime = 'MelonLoader/net6'
$assemblies = 'MelonLoader/Il2CppAssemblies'
$dummies = "$generator/Cpp2IL/cpp2il_out"
$unity = "$generator/UnityDependencies"
$fixed = @("$generator/Cpp2IL/Cpp2IL.exe","$generator/Cpp2IL/Plugins/Cpp2IL.Plugin.StrippedCodeRegSupport.dll",
    "$runtime/Il2CppInterop.Common.dll","$runtime/Il2CppInterop.Runtime.dll","$runtime/Il2CppInterop.HarmonySupport.dll",
    "$runtime/Il2CppInterop.Generator.dll","$runtime/TerraFX.Interop.Windows.dll","$runtime/MelonLoader.runtimeconfig.json",
    'UserLibs/UniverseLib.ML.IL2CPP.Interop.dll',"$generator/Config.cfg")

function Get-Destination([string]$Relative) {
    $Relative = $Relative.Replace('\','/')
    $dir = [IO.Path]::GetDirectoryName($Relative).Replace('\','/')
    $name = [IO.Path]::GetFileName($Relative)
    if ($Relative -notin $fixed -and !(($dir -in @($assemblies,$dummies,$unity)) -and $name -match '^[\w. -]+\.(dll|db)$')) {
        throw "Unexpected loader path $Relative"
    }
    return Join-Path $GameRoot $Relative
}

function Get-Digest([string]$Path) {
    if ([IO.File]::Exists($Path)) { return (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash }
}

function Set-File([string]$From,[string]$To) {
    if (!$From) {
        if ([IO.File]::Exists($To)) { [IO.File]::Delete($To) }
        return
    }
    [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($To))
    $temp = "$To.$([guid]::NewGuid()).tmp"
    try {
        [IO.File]::Copy($From,$temp)
        [IO.File]::Move($temp,$To,$true)
    } finally { if ([IO.File]::Exists($temp)) { [IO.File]::Delete($temp) } }
}

function Restore-Files($Receipt,[string]$Backup) {
    if ($Receipt.gameRoot -ne $GameRoot) { throw 'This backup belongs to a different game folder.' }
    foreach ($row in $Receipt.files) {
        $dest = Get-Destination $row.path
        $current = Get-Digest $dest
        if ($current -ne $row.before -and $current -ne $row.after) { throw "File was independently changed: $($row.path)" }
        if ($row.before -and (Get-Digest (Join-Path "$Backup/original" $row.path)) -ne $row.before) { throw "Backup mismatch: $($row.path)" }
    }
    foreach ($row in $Receipt.files) {
        $dest = Get-Destination $row.path
        if ((Get-Digest $dest) -eq $row.before) { continue }
        $from = if ($row.before) { Join-Path "$Backup/original" $row.path }
        Set-File $from $dest
    }
}

if ($RestoreBackup) {
    $receipt = Get-Content -Raw -LiteralPath (Join-Path $RestoreBackup 'receipt.json') | ConvertFrom-Json
    Restore-Files $receipt $RestoreBackup
    Write-Output "Restored the loader files recorded in $RestoreBackup"
    return
}

$ProfileRoot = (Resolve-Path -LiteralPath $ProfileRoot).Path
if ($ProfileRoot -eq $GameRoot) { throw 'Select a separate prepared profile.' }
$explicitDump = $PSBoundParameters.ContainsKey('DummyDirectory')
if (!$explicitDump) { $DummyDirectory = Join-Path $ProfileRoot $dummies }
foreach ($base in @($GameRoot,$ProfileRoot)) {
    if ((Get-Item -LiteralPath (Join-Path $base "$runtime/MelonLoader.dll")).VersionInfo.FileVersion -ne '0.7.3.0') { throw "Expected MelonLoader 0.7.3 in $base" }
}
$inputs = Get-RumbleGameInput $GameRoot
$nativeHash = $inputs.NativeHash
$cache = Get-RumbleBindingCache $ProfileRoot
if (!$cache.Complete -or $cache.Hash -ne $nativeHash) { throw 'Prepare current binding files for this game before installing.' }
$marker = Join-Path $ProfileRoot 'binding-metadata.sha256'
if ([IO.File]::Exists($marker) -and [IO.File]::ReadAllText($marker).Trim() -ne $inputs.MetadataHash) { throw 'The profile was prepared for different metadata. Refresh it before installing.' }
$manifest = Join-Path $ProfileRoot 'generation.json'
$generation = if (Test-Path -LiteralPath $manifest) { Get-Content -Raw -LiteralPath $manifest | ConvertFrom-Json }
$dumpHash = Get-Digest (Join-Path $DummyDirectory 'RUMBLE.Runtime.dll')
$useDump = [bool]$dumpHash
if ($generation -and $generation.gameAssemblySHA512 -eq $nativeHash -and $generation.runtimeDumpSHA256 -and $generation.runtimeDumpSHA256 -ne $dumpHash) { $useDump = $false }
if ($explicitDump -and !$useDump) { throw 'The explicitly selected Cpp2IL dump is missing or differs from its generation receipt.' }
if (!$explicitDump -and !$useDump) {
    Write-Verbose 'Installing verified bindings without the optional intermediate Cpp2IL dump.'
}
$cfg = Get-Content -LiteralPath (Join-Path $ProfileRoot "$generator/Config.cfg")
if ($cfg -notcontains 'UnityVersion = "6000.6.6"') { throw 'Prepared profile has a different Unity dependency version.' }
$options = Get-Content -Raw -LiteralPath (Join-Path $ProfileRoot "$runtime/MelonLoader.runtimeconfig.json") | ConvertFrom-Json
if ($options.runtimeOptions.configProperties.'Il2CppInterop.DisableEnumInjection' -ne $true) { throw 'Expected the tested native enum extension opt-out.' }

$backup = Join-Path $env:LOCALAPPDATA ('RumbleModding/Backups/steam06-' + (Get-Date -Format 'yyyyMMdd-HHmmss') + '-' + [guid]::NewGuid().ToString('N').Substring(0,8))
[void][IO.Directory]::CreateDirectory($backup)
$sources = @{}
$useUniverseLib = $IncludeUniverseLib -or (Test-Path -LiteralPath (Join-Path $GameRoot 'Mods/UnityExplorer.ML.IL2CPP.CoreCLR.dll'))
foreach ($rel in $fixed) {
    if ($rel -eq 'UserLibs/UniverseLib.ML.IL2CPP.Interop.dll' -and !$useUniverseLib) { continue }
    $sources[$rel] = (Get-Item -LiteralPath (Join-Path $ProfileRoot $rel)).FullName
}
# Merge the two settings files with the user's own options.
$destCfgPath = Get-Destination "$generator/Config.cfg"
$oldCfg = if ([IO.File]::Exists($destCfgPath)) { Get-Content -LiteralPath $destCfgPath }
$destCfg = if ($oldCfg) { $oldCfg } else { $cfg }
foreach ($key in @('GameAssemblyHash','OldFiles','UnityVersion','DeobfuscationRegex')) {
    $pattern = "^$key\s*="
    $line = @($cfg -match $pattern)
    if ($line.Count -ne 1 -or @($destCfg -match $pattern).Count -ne 1) { throw "Missing or ambiguous generator setting $key" }
    $destCfg = @($destCfg | ForEach-Object { if ($_ -match $pattern) { $line[0] } else { $_ } })
}
$sources["$generator/Config.cfg"] = Join-Path $backup 'prepared-generator.cfg'
$destCfg | Set-Content -LiteralPath $sources["$generator/Config.cfg"] -Encoding utf8
$destOptions = Get-Content -Raw -LiteralPath (Get-Destination "$runtime/MelonLoader.runtimeconfig.json") | ConvertFrom-Json -AsHashtable
$destOptions.runtimeOptions.configProperties['Il2CppInterop.DisableEnumInjection'] = $true
$sources["$runtime/MelonLoader.runtimeconfig.json"] = Join-Path $backup 'prepared-runtimeconfig.json'
$destOptions | ConvertTo-Json -Depth 20 | Set-Content -LiteralPath $sources["$runtime/MelonLoader.runtimeconfig.json"] -Encoding utf8

$directories = @(@($assemblies,(Join-Path $ProfileRoot $assemblies)),@($unity,(Join-Path $ProfileRoot $unity)))
if ($useDump) { $directories += ,@($dummies,$DummyDirectory) }
foreach ($pair in $directories) {
    $relDir,$sourceDir = $pair
    foreach ($item in (Get-ChildItem -LiteralPath $sourceDir -File | Where-Object Extension -in '.dll','.db')) { $sources["$relDir/$($item.Name)"] = $item.FullName }
}
foreach ($rel in @("$assemblies/Il2CppRUMBLE.Runtime.dll","$assemblies/Il2Cppmscorlib.dll","$assemblies/UnityEngine.CoreModule.dll",
        "$assemblies/MethodAddressToToken.db","$assemblies/MethodXrefScanCache.db","$unity/UnityEngine.CoreModule.dll")) {
    if (!$sources.ContainsKey($rel)) { throw "Missing prepared output $rel" }
}
$newNames = @((($cfg -match '^OldFiles\s*=')[0] -replace '^OldFiles\s*=\s*','') | ConvertFrom-Json)
$wrapperNames = @($sources.Keys | Where-Object { $_.StartsWith("$assemblies/") } | ForEach-Object { [IO.Path]::GetFileName($_) })
if (Compare-Object ($newNames | Sort-Object) ($wrapperNames | Sort-Object)) { throw 'Generated file list differs from the prepared cache receipt.' }
$oldNames = if ($oldCfg) { (($oldCfg -match '^OldFiles\s*=')[0] -replace '^OldFiles\s*=\s*','') | ConvertFrom-Json }
foreach ($name in $oldNames) {
    $rel = "$assemblies/$name"
    [void](Get-Destination $rel)
    if (!$sources.ContainsKey($rel)) { $sources[$rel] = $null }
}
$files = [Collections.Generic.List[object]]::new()
foreach ($rel in ($sources.Keys | Sort-Object)) {
    $dest = Get-Destination $rel
    $before = Get-Digest $dest
    $after = if ($sources[$rel]) { Get-Digest $sources[$rel] }
    if ($before -eq $after) { continue }
    if ($before) { Set-File $dest (Join-Path "$backup/original" $rel) }
    $files.Add([ordered]@{path=$rel; before=$before; after=$after})
}
$receipt = [ordered]@{gameRoot=$GameRoot; gameAssemblySHA512=$nativeHash; utc=[DateTimeOffset]::UtcNow.ToString('o'); files=$files}
$receipt | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath (Join-Path $backup 'receipt.json') -Encoding utf8
try {
    foreach ($row in $files) {
        $dest = Get-Destination $row.path
        Set-File $sources[$row.path] $dest
        if ((Get-Digest $dest) -ne $row.after) { throw "Verification failed: $($row.path)" }
    }
} catch { Restore-Files $receipt $backup; throw }
Write-Output "Installed and verified $($files.Count) changed files. Backup: $backup"
} finally {
    $lock.ReleaseMutex()
    $lock.Dispose()
}
