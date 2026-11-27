#requires -Version 5.1
# Runs without the game under both Windows PowerShell and PowerShell 7.
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '../Compatibility/RumbleBindingCache.ps1')
. (Join-Path $PSScriptRoot '../Compatibility/TestKit/RumblePreparedBindings.ps1')

$oldCore = 'F9C06EE84AC19728D42652B333EADB61494A29926A73ACF8257BDB2D644F0717'
$currentCore = (Get-RumbleSteamComponents)['MelonLoader/net6/MelonLoader.dll']
if (!(Test-RumbleSupportedLoaderCore $oldCore) -or !(Test-RumbleSupportedLoaderCore $currentCore) -or
    (Test-RumbleSupportedLoaderCore ('0' * 64))) { throw 'Incorrect loader core upgrade selection.' }

$area = [IO.Path]::GetFullPath([IO.Path]::GetTempPath())
$id = 'RumbleBindings-Test-' + [guid]::NewGuid().ToString('N')
$root = Join-Path $area $id
$originalLocalAppData = $env:LOCALAPPDATA
$generator = 'MelonLoader/Dependencies/Il2CppAssemblyGenerator'
$names = @('Il2CppRUMBLE.Runtime.dll','Il2Cppmscorlib.dll','UnityEngine.CoreModule.dll','MethodAddressToToken.db','MethodXrefScanCache.db')

function New-SampleProfile([string]$Run,[string]$Hash,[string]$Parent=$root) {
    $dir = Join-Path $Parent "$Run/profile"
    $bindings = Join-Path $dir 'MelonLoader/Il2CppAssemblies'
    [void][IO.Directory]::CreateDirectory($bindings)
    [void][IO.Directory]::CreateDirectory((Join-Path $dir $generator))
    foreach ($name in $names) { [IO.File]::WriteAllText((Join-Path $bindings $name),$Run) }
    $files = '[ "' + ($names -join '", "') + '", ]'
    $lines = @('[Il2CppAssemblyGenerator]',"GameAssemblyHash = ""$Hash""","OldFiles = $files",'UnityVersion = "6000.6.6"','DeobfuscationRegex = ""',"Extra = ""$Run""")
    [IO.File]::WriteAllLines((Join-Path $dir "$generator/Config.cfg"),$lines)
    [IO.File]::WriteAllText((Join-Path $dir 'generation.json'),('{"test":"' + $Run + '"}'))
    return $dir
}

function Write-SampleFile([string]$Path,[string]$Text) {
    [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($Path))
    [IO.File]::WriteAllText($Path,$Text)
}

# Stock MelonLoader can persist dumper settings before it records a successful generation.
function Test-PartialGeneratorSettings {
    $section = '[Il2CppAssemblyGenerator]'
    $stock = @($section, 'UnityVersion = "6000.6.6"', 'DumperVersion = "2022.1.0-pre-release.21"',
        'DumperSCRSVersion = "2022.1.0-pre-release.21"', 'OldFiles = [ ]')
    $prepared = @($section, 'GameAssemblyHash = "native"', 'RumbleMetadataHash = "metadata"',
        'DeobfuscationRegex = ""', 'UnityVersion = "6000.6.6"', 'OldFiles = [ "Current.dll", ]')
    foreach ($old in @(@{lines=$stock}, @{lines=@()}, @{lines=@('')}, @{lines=@('[Other]', 'UnityVersion = "keep"')})) {
        $merged = Merge-RumbleGeneratorSettings $prepared $old.lines
        foreach ($setting in $prepared) {
            if (@($merged.Lines -ceq $setting).Count -ne 1) { throw "Lost or repeated setting $setting." }
        }
        if ($merged.OldFiles.Count -or (@($old.lines -like 'Dumper*').Count -ne @($merged.Lines -like 'Dumper*').Count)) {
            throw 'Partial stock config lost a dumper setting or supplied a spurious old file.'
        }
        $again = Merge-RumbleGeneratorSettings $prepared $merged.Lines
        if (Compare-Object $merged.Lines $again.Lines -SyncWindow 0) { throw 'Second config merge changed the result.' }
    }
    $old = @('[Other]', 'OldFiles = [ "DoNotRemove.dll" ]', '# comment', $section,
        'OldFiles = [', '  "First.dll", # generated', "  'Second.db',", ']')
    $merged = Merge-RumbleGeneratorSettings $prepared $old
    if (($merged.OldFiles -join ',') -cne 'First.dll,Second.db' -or
        ($merged.Lines[0..2] -join '|') -cne ($old[0..2] -join '|')) { throw 'Incorrect stored files or other-table handling.' }
    foreach ($bad in @(@{lines=@($section, 'OldFiles = [ "../bad.dll" ]')},
        @{lines=@($section, 'GameAssemblyHash = ""', 'GameAssemblyHash = ""')}, @{lines=@($section,$section)})) {
        $rejected = $false
        try { $null = Merge-RumbleGeneratorSettings $prepared $bad.lines } catch { $rejected=$true }
        if (!$rejected) { throw 'Ambiguous or unsafe old configuration was accepted.' }
    }
    Write-Output 'Partial stock config, missing config, multi-table config, multiline file list and repeated installation passed.'
}

function Test-SteamRestore {
    $entry = Get-Command (Join-Path $PSScriptRoot '../Compatibility/RumblePatch.ps1')
    foreach ($selector in @('ProfileHome','PrepareOnly','IsolatedProfile','InstallForSteam')) {
        if ($entry.Parameters.ContainsKey($selector)) { throw "Unexpected mode selector in the Steam installer: $selector" }
    }
    $install = Join-Path $PSScriptRoot '../Compatibility/Install-Rumble06Profile.ps1'
    $game = Join-Path $root 'Stock game'
    $backup = Join-Path $root 'Steam backup'
    $newRel = 'UserLibs/UniverseLib.ML.IL2CPP.Interop.dll'
    $oldRel = 'MelonLoader/net6/MelonLoader.dll'
    $newFile = Join-Path $game $newRel
    $oldFile = Join-Path $game $oldRel
    $saved = Join-Path "$backup/original" $oldRel
    Write-SampleFile (Join-Path $game 'RUMBLE.exe') 'unused'
    Write-SampleFile $saved 'original'
    $before = (Get-FileHash -LiteralPath $saved).Hash
    foreach ($absent in @([pscustomobject]@{},$null)) {
        Write-SampleFile $newFile 'added by the installer'
        Write-SampleFile $oldFile 'installed'
        $rows = @(@{path=$newRel;before=$absent;after=(Get-FileHash -LiteralPath $newFile).Hash},
            @{path=$oldRel;before=$before;after=(Get-FileHash -LiteralPath $oldFile).Hash})
        $receipt = Join-Path $backup 'receipt.json'
        Write-SampleFile $receipt (@{gameRoot=$game;files=$rows} | ConvertTo-Json -Depth 5)
        & $install -GameRoot $game -RestoreBackup $backup | Out-Null
        if ([IO.File]::Exists($newFile) -or [IO.File]::ReadAllText($oldFile) -ne 'original') { throw 'Restoring an absent-file receipt failed.' }
    }
    Write-SampleFile $newFile 'added by the installer'
    $rows[1].before = @{bad='digest'}
    Write-SampleFile $receipt (@{gameRoot=$game;files=$rows} | ConvertTo-Json -Depth 5)
    try { & $install -GameRoot $game -RestoreBackup $backup | Out-Null; throw 'Invalid digest accepted.' }
    catch { if ($_.Exception.Message -notlike '*invalid SHA-256 digest*') { throw } }
    if (![IO.File]::Exists($newFile) -or [IO.File]::ReadAllText($oldFile) -ne 'original') { throw 'A malformed receipt changed files.' }
    Write-Output 'Steam restore passed with legacy empty-object and current null digests. Malformed receipts preserved every file.'

    $rel = "$generator/Cpp2IL/cpp2il_out/AYellowpaper.SerializedCollections.dll"
    $live = Join-Path $game $rel
    $compact = 'f00000001.bak'
    $original = Join-Path "$backup/original" $compact
    Write-SampleFile $original 'original DLL'
    Write-SampleFile $live 'patched DLL'
    $tempFile = New-RumbleSiblingTempFile $live
    try {
        if ([IO.Path]::GetDirectoryName($tempFile) -ne [IO.Path]::GetDirectoryName($live) -or
            [IO.Path]::GetFileName($tempFile) -notmatch '^[a-z0-9]{8}\.tmp$' -or ![IO.File]::Exists($tempFile)) {
            throw 'Expected a reserved, short temporary file beside the destination.'
        }
    } finally { [IO.File]::Delete($tempFile) }
    $row = @{path=$rel;before=(Get-FileHash -LiteralPath $original).Hash;after=(Get-FileHash -LiteralPath $live).Hash;originalFile='../escape'}
    Write-SampleFile $receipt (@{gameRoot=$game;files=@($row)} | ConvertTo-Json -Depth 5)
    try { & $install -GameRoot $game -RestoreBackup $backup | Out-Null; throw 'Invalid original filename accepted.' }
    catch { if ($_.Exception.Message -notlike '*invalid original filename*') { throw } }
    if ([IO.File]::ReadAllText($live) -ne 'patched DLL') { throw 'An invalid backup filename changed the game file.' }
    $row.originalFile = $compact
    Write-SampleFile $receipt (@{gameRoot=$game;files=@($row)} | ConvertTo-Json -Depth 5)
    & $install -GameRoot $game -RestoreBackup $backup | Out-Null
    if ((Get-FileHash -LiteralPath $live).Hash -ne $row.before) { throw 'Failed to restore the compact original.' }
    Write-Output 'Short sibling staging and compact backup receipt restoration passed.'
}

function Test-ProfileMigration {
    # Run the launcher's actual isolated-profile branch. Replace the game preflight, builder
    # and Steam process with fixtures so both launch modes can run without a game or Steam.
    $kit = Join-Path $root 'kit'
    $kitRoot = $kit
    $compat = Join-Path $kit 'Compatibility'
    $launcher = Join-Path $kit 'Compatibility/TestKit/Start-RumbleTest.ps1'
    $original = [IO.File]::ReadAllText((Join-Path $PSScriptRoot '../Compatibility/TestKit/Start-RumbleTest.ps1'))
    $offset = $original.IndexOf('if (!$ProfileHome) {',[StringComparison]::Ordinal)
    if ($offset -lt 0) { throw 'Could not locate the isolated profile entry point.' }
    Write-SampleFile $launcher $original.Substring($offset)
    $fixtures = [ordered]@{
        'MelonLoader/net6/Il2CppInterop.Common.dll'='common'
        'MelonLoader/net6/Il2CppInterop.HarmonySupport.dll'='harmony'
        'MelonLoader/net6/Il2CppInterop.Runtime.dll'='runtime'
        'MelonLoader/net6/Il2CppInterop.Generator.dll'='binding-generator'
        'MelonLoader/net6/MelonLoader.dll'='core'
        "$generator/Il2CppAssemblyGenerator.dll"='module'
        "$generator/RumbleStartupCompatibility.dll"='helper'
        'MelonLoader/Dependencies/RumbleExplorer/UnityExplorer.ML.IL2CPP.CoreCLR.dll'='patched-explorer'
        'MelonLoader/Dependencies/RumbleExplorer/UniverseLib.ML.IL2CPP.Interop.dll'='tested-universe'
    }
    $explorerRel = 'Mods/UnityExplorer.ML.IL2CPP.CoreCLR.dll'
    $universeRel = 'UserLibs/UniverseLib.ML.IL2CPP.Interop.dll'
    foreach ($rel in $fixtures.Keys) { Write-SampleFile (Join-Path "$kit/payload" ([IO.Path]::GetFileName($rel))) $fixtures[$rel] }
    $explorerName = [IO.Path]::GetFileName($explorerRel)
    Write-SampleFile "$kit/payload/$explorerName" 'patched-explorer'
    Write-SampleFile (Join-Path "$kit/payload" ([IO.Path]::GetFileName($universeRel))) 'tested-universe'
    $kitExplorer = (Microsoft.PowerShell.Utility\Get-FileHash -LiteralPath "$kit/payload/$explorerName").Hash
    Write-SampleFile "$kit/SHA256SUMS.txt" "$kitExplorer  payload/$explorerName"
    $builder = @'
param($GameRoot,$OutputDirectory,$BinaryPayload,$DownloadCache,[switch]$IncludeUniverseLib)
$stage = New-SampleProfile ([IO.Path]::GetFileName($OutputDirectory)) $inputs.NativeHash ([IO.Path]::GetDirectoryName($OutputDirectory))
[void][IO.Directory]::CreateDirectory((Join-Path $stage "$generator/Cpp2IL/cpp2il_out"))
[void][IO.Directory]::CreateDirectory((Join-Path $stage 'Mods'))
foreach ($rel in $fixtures.Keys) { Write-SampleFile (Join-Path $stage $rel) $fixtures[$rel] }
if ($badStaging) { Write-SampleFile (Join-Path $stage $badStaging) 'wrong-stage-output' }
if ($IncludeUniverseLib) { Write-SampleFile (Join-Path $stage $universeRel) 'tested-universe' }
[IO.File]::AppendAllText((Join-Path $stage "$generator/Config.cfg"),('RumbleMetadataHash = "' + $inputs.MetadataHash + '"' + [Environment]::NewLine))
Write-SampleFile (Join-Path $stage 'generation.json') (@{generatedFiles=$names.Count; metadataSHA256=$inputs.MetadataHash; gameAssemblySHA512=$inputs.NativeHash} | ConvertTo-Json)
$events.Add('build')
'@
    Write-SampleFile "$kit/Compatibility/New-Rumble06Profile.ps1" $builder
    function Get-FileHash {
        [CmdletBinding()]param([string]$LiteralPath,[string]$Algorithm='SHA256')
        # Represent the two known third-party binaries without bundling DLLs.
        switch ([IO.File]::ReadAllText($LiteralPath)) {
            'upstream-explorer' { return @{Hash='C0B7A143999446A8B35CA55388E0CC547150B3AA5721C15CE652886ACB6E2A0E'} }
            'upstream-universe' { return @{Hash='039DEBED2E60EF308D47F36FAF88C37AE0D03AC8176A7FA5E6711D1B72CC59F2'} }
            'official-core' { return @{Hash='BDD43DC0F3893C208C95389B863AB61C967AE14204DA0DD8051647E754C8709B'} }
        }
        Microsoft.PowerShell.Utility\Get-FileHash -LiteralPath $LiteralPath -Algorithm $Algorithm
    }
    function Get-CimInstance { param($ClassName,$Filter) if ($simulateRunning) { [pscustomobject]@{CommandLine='--melonloader.basedir "' + $profile + '"'} } }
    function Start-Process {
        param($FilePath,$ArgumentList,$WindowStyle)
        if ($FilePath -ne $launcher -or $ArgumentList[-1].Trim('"') -ne $profile) { throw 'Incorrect isolated launch path.' }
        $events.Add('launch')
    }
    $GameRoot = Join-Path $root 'no-steam-mods'
    $ProfileHome = Join-Path $root 'existing-profile-home'
    $runId = 'run-012345abcdef'
    $events = [Collections.Generic.List[string]]::new()
    $inputs = @{ NativeHash=('A' * 128); MetadataHash=('B' * 64) }
    $steam = @{SteamExe=$launcher}
    $profile = New-SampleProfile $runId $inputs.NativeHash $ProfileHome
    $pointer = Join-Path $ProfileHome 'active-run.txt'
    Write-SampleFile $pointer $runId
    Write-SampleFile (Join-Path $profile 'binding-metadata.sha256') $inputs.MetadataHash
    $oldFiles = [ordered]@{ 'Mods/User.dll'='my-mod'; 'Plugins/User.dll'='my-plugin'; 'UserData/prefs.cfg'='my-settings'; 'UserLibs/User.dll'='my-library'; 'MelonLoader/Logs/old.log'='my-log' }
    foreach ($rel in $oldFiles.Keys) { Write-SampleFile (Join-Path $profile $rel) $oldFiles[$rel] }
    foreach ($rel in $fixtures.Keys) {
        if ($fixtures[$rel] -eq 'helper') { continue }
        $oldValue = if ($fixtures[$rel] -eq 'core') { 'official-core' } else { 'previous-' + $fixtures[$rel] }
        Write-SampleFile (Join-Path $profile $rel) $oldValue
    }
    Write-SampleFile (Join-Path $profile $explorerRel) 'upstream-explorer'
    Write-SampleFile (Join-Path $profile $universeRel) 'upstream-universe'
    $receiptPath = Join-Path $profile 'generation.json'
    $snapshot = @{}
    foreach ($f in Get-ChildItem -LiteralPath $profile -Recurse -File) { $snapshot[$f.FullName] = (Microsoft.PowerShell.Utility\Get-FileHash -LiteralPath $f.FullName).Hash }
    $PrepareOnly = $true
    $badStaging = "$generator/RumbleStartupCompatibility.dll"
    try { & $launcher; throw 'Mismatched staged helper was accepted.' } catch { if ($_.Exception.Message -notlike 'Prepared profile differs from the kit payload*') { throw } }
    $badStaging = $null
    $events.Clear()
    $failed = $false
    # This lock fails the receipt replacement after the files, new helper and bindings have been installed.
    $hold = [IO.File]::Open($receiptPath,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::Read)
    try { try { & $launcher } catch { if ($_.Exception.ToString() -notmatch 'Replace') { throw }; $failed = $true } } finally { $hold.Dispose() }
    if (!$failed -or ($events -join ',') -ne 'build') { throw 'The expected installation failure was not exercised.' }
    $after = @(Get-ChildItem -LiteralPath $profile -Recurse -File)
    if ($after.Count -ne $snapshot.Count) { throw 'Rollback left new files in the original profile.' }
    foreach ($f in $after) { if ((Microsoft.PowerShell.Utility\Get-FileHash -LiteralPath $f.FullName).Hash -ne $snapshot[$f.FullName]) { throw "Rollback changed $($f.Name)." } }
    $PrepareOnly = $false
    & $launcher
    if (($events -join ',') -ne 'build,build,launch') { throw 'Normal launch failed to upgrade the old profile first.' }
    foreach ($rel in $fixtures.Keys) { if ([IO.File]::ReadAllText((Join-Path $profile $rel)) -ne $fixtures[$rel]) { throw "Upgrade missed $rel." } }
    if ([IO.File]::ReadAllText((Join-Path $profile $explorerRel)) -ne 'patched-explorer' -or
        [IO.File]::ReadAllText((Join-Path $profile $universeRel)) -ne 'tested-universe' -or
        (Get-Content -Raw -LiteralPath $receiptPath | ConvertFrom-Json).explorerSHA256 -ne $kitExplorer) { throw 'Profile-only Explorer or UniverseLib upgrade failed.' }
    $resolved = Get-RumbleBindingCache $profile
    if ([IO.File]::ReadAllText($pointer) -ne $runId -or !$resolved.Complete -or !$resolved.Text.Contains(('Extra = "' + $runId + '"'))) { throw 'Migration lost the active path, bindings or generator settings.' }
    foreach ($rel in $oldFiles.Keys) { if ([IO.File]::ReadAllText((Join-Path $profile $rel)) -ne $oldFiles[$rel]) { throw "Migration lost user file $rel." } }
    $events.Clear()
    $PrepareOnly = $true
    & $launcher
    if ($events.Count) { throw 'Preparing an up-to-date profile repeated migration.' }
    [IO.File]::Delete((Join-Path $profile $universeRel))
    & $launcher
    if (($events -join ',') -ne 'build' -or [IO.File]::ReadAllText((Join-Path $profile $universeRel)) -ne 'tested-universe') { throw 'Missing Explorer dependency was not installed.' }
    Write-SampleFile (Join-Path $profile $explorerRel) 'custom-explorer'
    Write-SampleFile (Join-Path $profile $universeRel) 'custom-universe'
    foreach ($rel in @("MelonLoader/net6/Il2CppInterop.Generator.dll","$generator/Il2CppAssemblyGenerator.dll","$generator/RumbleStartupCompatibility.dll")) {
        Write-SampleFile (Join-Path $profile $rel) 'stale'
        $events.Clear()
        & $launcher
        if (($events -join ',') -ne 'build' -or [IO.File]::ReadAllText((Join-Path $profile $rel)) -ne $fixtures[$rel]) { throw "PrepareOnly missed stale $rel." }
    }
    if ([IO.File]::ReadAllText((Join-Path $profile $explorerRel)) -ne 'custom-explorer' -or [IO.File]::ReadAllText((Join-Path $profile $universeRel)) -ne 'custom-universe') {
        throw 'Migration overwrote a custom Explorer or UniverseLib.'
    }
    [IO.File]::Delete((Join-Path $profile $universeRel))
    $events.Clear()
    & $launcher
    if ($events.Count -or [IO.File]::Exists((Join-Path $profile $universeRel))) { throw 'A custom Explorer picked up an unrequested library.' }
    Write-SampleFile (Join-Path $profile $universeRel) 'custom-universe'
    $IncludeUniverseLib = $true
    & $launcher
    if (($events -join ',') -ne 'build' -or [IO.File]::ReadAllText((Join-Path $profile $universeRel)) -ne 'tested-universe') { throw 'Explicit UniverseLib override failed.' }
    $IncludeUniverseLib = $false
    $originalHome = $ProfileHome
    $originalLocal = $env:LOCALAPPDATA
    $hash = [Security.Cryptography.SHA256]::Create()
    try { $key = [BitConverter]::ToString($hash.ComputeHash([Text.Encoding]::UTF8.GetBytes($GameRoot.ToUpperInvariant()))).Replace('-','').Substring(0,8) }
    finally { $hash.Dispose() }
    $package = '0.7.3-rumble108.2-dev.10'
    try {
        foreach ($version in @('dev.2','dev.3','dev.4','dev.5','dev.6','dev.7','dev.8','dev.9')) {
            $env:LOCALAPPDATA = Join-Path $root $version
            $legacy = Join-Path $env:LOCALAPPDATA ("RumbleModding/TestProfiles/0.7.3-rumble108.2-$version-$key")
            [void][IO.Directory]::CreateDirectory((Join-Path $legacy $runId))
            Copy-Item -LiteralPath (Join-Path $originalHome "$runId/profile") -Destination (Join-Path $legacy $runId) -Recurse
            $profile = Join-Path $legacy "$runId/profile"
            Write-SampleFile (Join-Path $legacy 'active-run.txt') $runId
            $corePath = Join-Path $profile 'MelonLoader/net6/MelonLoader.dll'
            Write-SampleFile $corePath 'official-core'
            $ProfileHome = $null
            $events.Clear()
            $simulateRunning = $true
            try { & $launcher; throw 'A running profile was modified.' } catch { if ($_.Exception.Message -notlike 'Close this RUMBLE profile*') { throw } }
            $simulateRunning = $false
            & $launcher
            if (($events -join ',') -ne 'build' -or [IO.File]::ReadAllText($corePath) -ne 'core' -or [IO.File]::ReadAllText((Join-Path $legacy 'active-run.txt')) -ne $runId) {
                throw "Default $version path discovery or in-place core upgrade failed."
            }
        }
    } finally { $env:LOCALAPPDATA = $originalLocal }
    Write-Output 'Isolated dev.2 through dev.9 path discovery, normal-launch migration, offline repair, running profile check, idempotence, custom mods and byte-for-byte rollback passed.'
}

try {
    $env:LOCALAPPDATA = Join-Path $root 'Local app data'
    $old = New-SampleProfile 'run-old' ('A' * 128)
    $next = New-SampleProfile 'run-new' ('B' * 128)
    $nextConfig = Join-Path $next "$generator/Config.cfg"
    [IO.File]::AppendAllText($nextConfig,('RumbleMetadataHash = "' + ('C' * 64) + '"' + [Environment]::NewLine))
    $cache = Get-RumbleBindingCache $old
    if (!$cache.Complete -or $cache.Count -ne $names.Count) { throw 'Could not read the native TOML array with a trailing comma.' }
    $removed = Join-Path $old ('MelonLoader/Il2CppAssemblies/' + $names[0])
    [IO.File]::Delete($removed)
    if ((Get-RumbleBindingCache $old).Complete) { throw 'A missing DLL was reported as current.' }
    [IO.File]::WriteAllText($removed,'run-old')

    $dump = "$generator/Cpp2IL/cpp2il_out"
    [void][IO.Directory]::CreateDirectory((Join-Path $old $dump))
    $oldReceipt = [IO.File]::ReadAllText((Join-Path $old 'generation.json'))
    $failed = $false
    try { Set-RumblePreparedBindings $old $next } catch { $failed = $true }
    if (!$failed -or [IO.File]::ReadAllText($removed) -ne 'run-old' -or !(Test-Path -LiteralPath (Join-Path $old $dump)) -or
        [IO.File]::ReadAllText((Join-Path $old 'generation.json')) -ne $oldReceipt -or (Get-RumbleBindingCache $old).Hash -ne $cache.Hash) {
        throw 'An interrupted directory replacement failed to restore the active cache.'
    }

    [void][IO.Directory]::CreateDirectory((Join-Path $next $dump))
    Set-RumblePreparedBindings $old $next
    $installed = Get-RumbleBindingCache $old
    if (!$installed.Complete -or $installed.Hash -ne ('B' * 128) -or $installed.MetadataHash -ne ('C' * 64) -or !$installed.Text.Contains('Extra = "run-old"') -or [IO.File]::ReadAllText($removed) -ne 'run-new') {
        throw 'Refreshing a profile lost a setting or left the old bindings active.'
    }
    Write-Output 'Binding cache parsing, missing-file detection, rollback and refresh passed.'
    Test-PartialGeneratorSettings
    Test-SteamRestore
    Test-ProfileMigration
} finally {
    $env:LOCALAPPDATA = $originalLocalAppData
    $resolved = [IO.Path]::GetFullPath($root)
    if ([IO.Directory]::GetParent($resolved).FullName.TrimEnd('\','/') -ne $area.TrimEnd('\','/') -or [IO.Path]::GetFileName($resolved) -ne $id) { throw 'Unexpected test cleanup path.' }
    if ([IO.Directory]::Exists($resolved)) { [IO.Directory]::Delete($resolved,$true) }
}
