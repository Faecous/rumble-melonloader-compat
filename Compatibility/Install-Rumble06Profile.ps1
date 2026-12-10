#requires -Version 5.1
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
. (Join-Path $PSScriptRoot 'RumbleSteamEdition.ps1')
. (Join-Path $PSScriptRoot 'RumbleRollback.ps1')
. (Join-Path $PSScriptRoot 'RumbleProviderPatch.ps1')
$GameRoot = (Resolve-Path -LiteralPath $GameRoot).Path
if ($PSCmdlet.ParameterSetName -eq 'Install') { Assert-RumbleFullGame $GameRoot }
$gameExe = Join-Path $GameRoot 'RUMBLE.exe'
if (!(Test-Path -LiteralPath $gameExe)) { throw "Missing $gameExe" }
$algorithm = [Security.Cryptography.SHA256]::Create()
try { $lockKey = [BitConverter]::ToString($algorithm.ComputeHash([Text.Encoding]::UTF8.GetBytes($GameRoot.ToUpperInvariant()))).Replace('-','') }
finally { $algorithm.Dispose() }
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
$components = Get-RumbleSteamComponents
$explorer = 'Mods/UnityExplorer.ML.IL2CPP.CoreCLR.dll'
$menuRepairs = @{
    'Mods/UIFramework.dll' = @{
        Name = 'UiF 0.10.3'
        Reason = 'Restoring screen input, custom controls and numeric editing.'
        Patched = '2D2611EC3B8736E70C21666E481A32DA423E814313FD697A1820E42015E977CE'
        Inputs = @{
            '9604AA73250154B5A4E8943A7A823E48D315C7C76A175FA31B538A5616085E2C' = 'UiFramework/UiF-0.10.3-compat.delta.json'
            'CCFDEBD5B45BD5AED55F35F978CED84FFE2E50F3418836E7767A19068AD78503' = 'UiFramework/UiF-dev5-to-dev6.delta.json'
        }
    }
    'Mods/ModUI.dll' = @{
        Name = 'RumbleModUI 2.1.2'
        Reason = 'Restoring the settings window and pointer input in the Gym.'
        Patched = '4C57596BA880B9B7CB29AE1D540FC9B6D45C892A7EDD91DA62FAB517F7B8D406'
        Inputs = @{ 'A331CEA6049D190C92CA6717536347F95BAF125B9D34D671798EEE6B06D3D01B' = 'ModUI/ModUI-2.1.2-screen-overlay.delta.json' }
    }
}
$fixed = @($components.Keys) + @($menuRepairs.Keys) + @($explorer,"$generator/Cpp2IL/Cpp2IL.exe","$generator/Cpp2IL/Plugins/Cpp2IL.Plugin.StrippedCodeRegSupport.dll",
    "$runtime/Il2CppInterop.Common.dll","$runtime/Il2CppInterop.Runtime.dll","$runtime/Il2CppInterop.HarmonySupport.dll",
    "$runtime/Il2CppInterop.Generator.dll","$runtime/TerraFX.Interop.Windows.dll","$runtime/MelonLoader.runtimeconfig.json",
    'UserLibs/UniverseLib.ML.IL2CPP.Interop.dll',"$generator/Config.cfg")

function Get-Destination([string]$Relative,$ExplorerRow) {
    $Relative = $Relative.Replace('\','/')
    $dir = [IO.Path]::GetDirectoryName($Relative).Replace('\','/')
    $name = [IO.Path]::GetFileName($Relative)
    if ($ExplorerRow) {
        $component = [string]$ExplorerRow.component
        $expected = $components["MelonLoader/Dependencies/RumbleExplorer/$component.dll"]
        if (!$expected -or $ExplorerRow.after -cne $expected -or
            $Relative -notmatch '^(Mods|UserLibs|Plugins)/' -or $name -notlike '*.dll' -or
            $Relative -match '(^|/)(\.{1,2}|[^/]*[.: ]|)(/|$)|[:*?"<>|]') {
            throw "Invalid Explorer backup destination: $Relative"
        }
        $path = [IO.Path]::GetFullPath((Join-Path $GameRoot $Relative))
        for ($part = $path; $part -ne $GameRoot; $part = [IO.Path]::GetDirectoryName($part)) {
            if (Test-Path -LiteralPath $part) {
                if ((Get-Item -Force -LiteralPath $part).Attributes -band [IO.FileAttributes]::ReparsePoint) { throw "Linked Explorer restore path: $part" }
            }
        }
        return $path
    }
    if ($Relative -notin $fixed -and !(($dir -in @($assemblies,$dummies,$unity)) -and $name -match '^[\w. -]+\.(dll|db)$')) {
        throw "Unexpected loader path $Relative"
    }
    return Join-Path $GameRoot $Relative
}

function Get-Digest([string]$Path) {
    if ([IO.File]::Exists($Path)) { return (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash }
    return $null
}

function Read-ReceiptDigest($Value) {
    if ($null -eq $Value) { return $null }
    if ($Value -is [string] -and $Value -match '^[0-9a-fA-F]{64}$') { return $Value.ToUpperInvariant() }
    # Windows PowerShell 5.1 wrote an absent pipeline result as {} in earlier receipts.
    if ($Value -is [pscustomobject] -and @($Value.PSObject.Properties).Count -eq 0) { return $null }
    throw 'The backup receipt contains an invalid SHA-256 digest.'
}

function Set-File([string]$From,[string]$To) {
    if (!$From) {
        if ([IO.File]::Exists($To)) { [IO.File]::Delete($To) }
        return
    }
    [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($To))
    $temp = New-RumbleSiblingTempFile $To
    try {
        [IO.File]::Copy($From,$temp,$true)
        if ([IO.File]::Exists($To)) { [IO.File]::Replace($temp,$To,[System.Management.Automation.Language.NullString]::Value) }
        else { [IO.File]::Move($temp,$To) }
    } finally {
        if ([IO.File]::Exists($temp)) { [IO.File]::Delete($temp) }
    }
}

function Restore-Files($Receipt,[string]$Backup) {
    if ($Receipt.gameRoot -ne $GameRoot) { throw 'This backup belongs to a different game folder.' }
    foreach ($row in $Receipt.files) {
        $row.before = Read-ReceiptDigest $row.before
        $row.after = Read-ReceiptDigest $row.after
        $dest = Get-Destination $row.path $(if ($Receipt.kind -eq 'explorer-launch') { $row })
        $current = Get-Digest $dest
        if ($current -ne $row.before -and $current -ne $row.after) {
            $sameConfig = $false
            if ($current -and $row.after -and $row.path.Replace('\','/') -ceq "$generator/Config.cfg") {
                $prepared = Join-Path $Backup 'prepared-generator.cfg'
                if ((Get-Digest $prepared) -eq $row.after) {
                    $recorded = Get-RumbleGeneratorConfigSignature $prepared
                    $sameConfig = $null -ne $recorded -and [string]::Equals(
                        $recorded,(Get-RumbleGeneratorConfigSignature $dest),[StringComparison]::Ordinal)
                }
            }
            if (!$sameConfig) { throw "File was independently changed: $($row.path)" }
        }
        if ($row.before -and (Get-Digest (Get-RumbleBackupOriginal $Backup $row)) -ne $row.before) { throw "Backup mismatch: $($row.path)" }
    }
    foreach ($row in $Receipt.files) {
        $dest = Get-Destination $row.path $(if ($Receipt.kind -eq 'explorer-launch') { $row })
        if ((Get-Digest $dest) -eq $row.before) { continue }
        $from = if ($row.before) { Get-RumbleBackupOriginal $Backup $row }
        Set-File $from $dest
    }
}

$backupRoot = Initialize-RumbleRollbackFolder $GameRoot
if ($RestoreBackup) {
    $requested = [IO.Path]::GetFullPath($RestoreBackup).TrimEnd('\','/')
    $legacyRoot = [IO.Path]::GetFullPath((Join-Path $env:LOCALAPPDATA 'RumbleModding/Backups'))
    if ([IO.Path]::GetDirectoryName($requested) -eq $legacyRoot) {
        $record = Join-Path $backupRoot ('imports/' + [IO.Path]::GetFileName($requested) + '.json')
        if ([IO.File]::Exists($record)) {
            $import = Get-Content -Raw -LiteralPath $record | ConvertFrom-Json
            if ($import.source -eq $requested -and $import.folder -match '^steam06-\d{8}-\d{6}-[a-f\d]{8}(?:-import-[a-f\d]{32})?$') {
                $RestoreBackup = Join-Path $backupRoot $import.folder
            }
        }
    }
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
$manifest = Join-Path $ProfileRoot 'generation.json'
$generation = if (Test-Path -LiteralPath $manifest) { Get-Content -Raw -LiteralPath $manifest | ConvertFrom-Json }
$marker = Join-Path $ProfileRoot 'binding-metadata.sha256'
$metadata = $cache.MetadataHash
if (!$metadata -and [IO.File]::Exists($marker)) { $metadata = [IO.File]::ReadAllText($marker).Trim() }
if (!$metadata -and $generation.gameAssemblySHA512 -eq $nativeHash) { $metadata = $generation.metadataSHA256 }
if ($metadata -and $metadata -ne $inputs.MetadataHash) { throw 'The profile was prepared for different metadata. Refresh it before installing.' }
$dumpHash = Get-Digest (Join-Path $DummyDirectory 'RUMBLE.Runtime.dll')
$useDump = [bool]$dumpHash
if ($generation -and $generation.gameAssemblySHA512 -eq $nativeHash -and $generation.runtimeDumpSHA256 -and $generation.runtimeDumpSHA256 -ne $dumpHash) { $useDump = $false }
if ($explicitDump -and !$useDump) { throw 'The explicitly selected Cpp2IL dump is missing or differs from its generation receipt.' }
if (!$explicitDump -and !$useDump) {
    Write-Verbose 'Installing verified bindings without the optional intermediate Cpp2IL dump.'
}
$cfg = Get-Content -LiteralPath (Join-Path $ProfileRoot "$generator/Config.cfg")
$expectedUnityConfig = 'UnityVersion = "{0}"' -f $inputs.UnityDependenciesVersion
if ($cfg -notcontains $expectedUnityConfig) { throw 'Prepared profile has a different Unity dependency version.' }
$options = Get-Content -Raw -LiteralPath (Join-Path $ProfileRoot "$runtime/MelonLoader.runtimeconfig.json") | ConvertFrom-Json
if ($options.runtimeOptions.configProperties.'Il2CppInterop.DisableEnumInjection' -ne $true) { throw 'Expected the tested native enum extension opt-out.' }

$backup = Join-Path $backupRoot ('steam06-' + (Get-Date -Format 'yyyyMMdd-HHmmss') + '-' + [guid]::NewGuid().ToString('N').Substring(0,8))
[void][IO.Directory]::CreateDirectory($backup)
foreach ($name in @('reader.log','generate-bindings.log')) {
    $sourceLog = Join-Path (Split-Path -Parent $ProfileRoot) "build/$name"
    if ([IO.File]::Exists($sourceLog)) {
        [void][IO.Directory]::CreateDirectory((Join-Path $backup 'logs'))
        Copy-Item -LiteralPath $sourceLog -Destination (Join-Path $backup "logs/$name")
    }
}
$sources = @{}
$installedExplorer = Get-Digest (Get-Destination $explorer)
$useUniverseLib = $IncludeUniverseLib -or [bool]$installedExplorer
$menuInputHashes = @{}
foreach ($rel in $fixed) {
    if ($useUniverseLib -and $rel -in @($explorer,'UserLibs/UniverseLib.ML.IL2CPP.Interop.dll')) {
        $link = $null
        for ($part = Get-Destination $rel; $part -and $part -ne $GameRoot; $part = [IO.Path]::GetDirectoryName($part)) {
            $entry = Get-Item -Force -LiteralPath $part -ErrorAction SilentlyContinue
            if ($entry -and ($entry.Attributes -band [IO.FileAttributes]::ReparsePoint)) { $link = $part; break }
        }
        if ($link) {
            Write-Host "Keeping the linked mod path $link. MelonLoader will select the verified Explorer files at launch."
            continue
        }
    }
    if ($menuRepairs.ContainsKey($rel)) {
        $repair = $menuRepairs[$rel]
        $installedPath = Get-Destination $rel
        $installedHash = Get-Digest $installedPath
        if (!$installedHash -or $installedHash -eq $repair.Patched) { continue }
        if (!$repair.Inputs.ContainsKey($installedHash)) {
            if ($installedHash -eq '33CD5BCBA792E8D941F0BF7BD3A531F5D4F0406EBEB6BE3B54B38705F755C2F2') {
                Write-Host "Found UiF 0.10.2. Install the author's UiF 0.10.3 and run this installer to repair menu controls."
            } else { Write-Host "Keeping $rel. This $($repair.Name) build has a different checksum." }
            continue
        }
        $prepared = Join-Path $backup ('prepared-' + [IO.Path]::GetFileName($rel))
        $menuInputHashes[$rel] = $installedHash
        Write-RumbleProviderDll -Original $installedPath -Destination $prepared -ExpectedInput $installedHash `
            -ExpectedOutput $repair.Patched -Recipe (Join-Path $PSScriptRoot $repair.Inputs[$installedHash])
        Write-Host "$($repair.Name) found. $($repair.Reason)"
        $sources[$rel] = $prepared
        continue
    }
    if ($rel -eq 'UserLibs/UniverseLib.ML.IL2CPP.Interop.dll') {
        if (!$useUniverseLib) { continue }
    }
    if ($rel -eq $explorer) {
        $installed = $installedExplorer
        if (!$installed -or $installed -eq '900474FEF3A032210BB8C79E175818F240E75B8FB89FC73E51C7B699676AA916') { continue }
        Write-Host 'Backing up and repairing the installed UnityExplorer for RUMBLE.'
        $from = Join-Path $PSScriptRoot '../payload/UnityExplorer.ML.IL2CPP.CoreCLR.dll'
        if (![IO.File]::Exists($from)) { $from = Join-Path $ProfileRoot $explorer }
        if ((Get-Digest $from) -ne '900474FEF3A032210BB8C79E175818F240E75B8FB89FC73E51C7B699676AA916') { throw 'The prepared Explorer fix differs from the release hash.' }
        $sources[$rel] = $from
        continue
    }
    if ($components.Contains($rel)) {
        $from = Join-Path $PSScriptRoot ('../payload/' + [IO.Path]::GetFileName($rel))
        if (![IO.File]::Exists($from)) { $from = Join-Path $ProfileRoot $rel }
        if ((Get-Digest $from) -ne $components[$rel]) { throw "The prepared loader component differs from the release checksum: $rel" }
        if ($rel -eq "$runtime/MelonLoader.dll" -and !(Test-RumbleSupportedLoaderCore (Get-Digest (Get-Destination $rel)))) {
            throw 'The installed MelonLoader core is a custom build. This patch supports the official Windows x64 MelonLoader 0.7.3 core.'
        }
        $sources[$rel] = $from
        continue
    }
    $sources[$rel] = (Get-Item -LiteralPath (Join-Path $ProfileRoot $rel)).FullName
}
# Merge the two settings files with the user's own options.
$destCfgPath = Get-Destination "$generator/Config.cfg"
$oldCfg = if ([IO.File]::Exists($destCfgPath)) { [IO.File]::ReadAllLines($destCfgPath) }
if (!($cfg -match '^RumbleMetadataHash\s*=')) { $cfg = @($cfg) + ('RumbleMetadataHash = "' + $metadata + '"') }
$mergedConfig = Merge-RumbleGeneratorSettings $cfg $oldCfg
$sources["$generator/Config.cfg"] = Join-Path $backup 'prepared-generator.cfg'
[IO.File]::WriteAllLines($sources["$generator/Config.cfg"],[string[]]$mergedConfig.Lines)
$optionsPath = "$runtime/MelonLoader.runtimeconfig.json"
$destOptions = Get-Content -Raw -LiteralPath (Get-Destination $optionsPath) | ConvertFrom-Json
$enumSetting = $destOptions.runtimeOptions.configProperties.'Il2CppInterop.DisableEnumInjection'
if ($enumSetting -is [bool] -and $enumSetting) {
    $sources.Remove($optionsPath)
} else {
    if ($null -eq $destOptions.runtimeOptions.configProperties) {
        $destOptions.runtimeOptions | Add-Member -MemberType NoteProperty -Name configProperties -Value ([pscustomobject]@{}) -Force
    }
    $destOptions.runtimeOptions.configProperties | Add-Member -MemberType NoteProperty -Name 'Il2CppInterop.DisableEnumInjection' -Value $true -Force
    $sources[$optionsPath] = Join-Path $backup 'prepared-runtimeconfig.json'
    Write-RumbleText $sources[$optionsPath] ($destOptions | ConvertTo-Json -Depth 20)
}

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
$newNames = $cache.Names
$wrapperNames = @($sources.Keys | Where-Object { $_.StartsWith("$assemblies/") } | ForEach-Object { [IO.Path]::GetFileName($_) })
if (Compare-Object ($newNames | Sort-Object) ($wrapperNames | Sort-Object)) { throw 'Generated file list differs from the prepared cache receipt.' }
foreach ($name in $mergedConfig.OldFiles) {
    $rel = "$assemblies/$name"
    [void](Get-Destination $rel)
    if (!$sources.ContainsKey($rel)) { $sources[$rel] = $null }
}
$files = [Collections.Generic.List[object]]::new()
$checked = 0
Write-RumbleFileProgress 'Checking installed loader and binding files' 0 $sources.Count
foreach ($rel in ($sources.Keys | Sort-Object)) {
    $dest = Get-Destination $rel
    $before = Get-Digest $dest
    if ($menuInputHashes.ContainsKey($rel) -and $before -ne $menuInputHashes[$rel]) { throw "$rel changed during preparation. Run the installer again." }
    $after = $null
    if ($sources[$rel]) { $after = Get-Digest $sources[$rel] }
    Write-RumbleFileProgress 'Checking installed loader and binding files' (++$checked) $sources.Count
    if ($before -eq $after) { continue }
    $row = [ordered]@{path=$rel; before=$before; after=$after}
    if ($before) {
        # Leave room for an 8.3 sibling even with legacy Windows path handling.
        if ("$backup/original/$rel".Length -ge 248) {
            $row.originalFile = 'f{0:x8}.bak' -f $files.Count
        }
        $saved = Get-RumbleBackupOriginal $backup $row
        try {
            Set-File $dest $saved
            if ((Get-Digest $saved) -ne $before) { throw 'The saved copy differs from the installed file.' }
        } catch {
            throw "Could not back up '$rel'. The installer stopped before replacing any loader or mod files. $($_.Exception.GetBaseException().Message)"
        }
    }
    $files.Add($row)
}
$receipt = [ordered]@{gameRoot=$GameRoot; gameAssemblySHA512=$nativeHash; utc=[DateTimeOffset]::UtcNow.ToString('o'); files=$files}
$receipt | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath (Join-Path $backup 'receipt.json') -Encoding utf8
$appliedFiles = [Collections.Generic.List[object]]::new()
try {
    $applied = 0
    Write-RumbleFileProgress 'Installing and verifying changed files' 0 $files.Count
    foreach ($row in $files) {
        $dest = Get-Destination $row.path
        if ((Get-Digest $dest) -ne $row.before) { throw "File changed since backup: $($row.path)" }
        Set-File $sources[$row.path] $dest
        $appliedFiles.Add($row)
        if ((Get-Digest $dest) -ne $row.after) { throw "Verification failed: $($row.path)" }
        Write-RumbleFileProgress 'Installing and verifying changed files' (++$applied) $files.Count
    }
} catch {
    Restore-Files @{gameRoot=$GameRoot; files=$appliedFiles} $backup
    throw
}
Write-Output "Installed and verified $($files.Count) changed files. Backup: $backup"
} finally {
    $lock.ReleaseMutex()
    $lock.Dispose()
}
