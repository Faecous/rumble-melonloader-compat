#requires -Version 5.1
[CmdletBinding()]
param(
    [string]$GameRoot,
    [string]$ProfileHome,
    [string]$KitRoot = (Join-Path $PSScriptRoot '../..'),
    [string]$DownloadCache = (Join-Path $env:LOCALAPPDATA 'RumbleModding/Downloads'),
    [switch]$InstallForSteam,
    [switch]$PrepareOnly,
    [switch]$IncludeUniverseLib
)

$ErrorActionPreference = 'Stop'
$package = '0.7.3-rumble108.2-dev.14'
# Source-only developer launcher. KitRoot supplies the released payload and checksum manifest.
$compat = Split-Path -Parent $PSScriptRoot
. (Join-Path $compat 'RumbleBindingCache.ps1')
. (Join-Path $PSScriptRoot 'RumblePreparedBindings.ps1')
$steam = Get-ItemProperty -LiteralPath 'HKCU:/Software/Valve/Steam' -ErrorAction SilentlyContinue
if ($InstallForSteam) { Write-Host 'RUMBLE Patch Installer - locating the Steam game and checking its version.' }

if (!$GameRoot -and $steam.SteamPath) {
    $libraries = @($steam.SteamPath)
    $vdf = Join-Path $steam.SteamPath 'steamapps/libraryfolders.vdf'
    if (Test-Path -LiteralPath $vdf) {
        foreach ($line in Get-Content -LiteralPath $vdf) {
            if ($line -match '^\s*"path"\s+"([^"]+)"') { $libraries += $Matches[1].Replace('\\','\') }
        }
    }
    foreach ($library in ($libraries | Select-Object -Unique)) {
        if (![IO.Directory]::Exists($library)) { continue }
        $manifest = Join-Path $library 'steamapps/appmanifest_890550.acf'
        if (!(Test-Path -LiteralPath $manifest)) { continue }
        if ((Get-Content -Raw -LiteralPath $manifest) -match '"installdir"\s+"([^"]+)"') {
            $candidate = Join-Path $library ('steamapps/common/' + $Matches[1])
            if (Test-Path -LiteralPath (Join-Path $candidate 'RUMBLE.exe')) { $GameRoot = $candidate; break }
        }
    }
}
if (!$GameRoot) { $GameRoot = (Read-Host 'Enter the Steam game folder containing RUMBLE.exe').Trim().Trim('"') }
$GameRoot = (Resolve-Path -LiteralPath $GameRoot).Path
$gameExe = Join-Path $GameRoot 'RUMBLE.exe'
$core = Join-Path $GameRoot 'MelonLoader/net6/MelonLoader.dll'
if (!(Test-Path -LiteralPath $gameExe)) { throw "RUMBLE.exe was not found in $GameRoot" }
if (!(Test-Path -LiteralPath $core) -or (Get-Item -LiteralPath $core).VersionInfo.FileVersion -ne '0.7.3.0') {
    throw 'Install official MelonLoader 0.7.3 x64 in this game folder first. See README.md.'
}
$bootstrap = @(Get-ChildItem -LiteralPath $GameRoot -File -Filter '*.dll' | Where-Object {
    $_.VersionInfo.FileDescription -eq 'MelonLoader.Bootstrap' -and $_.VersionInfo.FileVersion -eq '0.7.3.0'
})
if (!$bootstrap.Count) { throw 'The MelonLoader 0.7.3 Windows bootstrap is missing beside RUMBLE.exe. See README.md.' }
$inputs = Get-RumbleGameInput $GameRoot
if (!$PrepareOnly -and (Get-Process RUMBLE -ErrorAction SilentlyContinue | Where-Object { !$InstallForSteam -or $_.Path -eq $gameExe })) { throw 'Close RUMBLE and try again.' }
$dotnet = Join-Path $env:ProgramW6432 'dotnet/dotnet.exe'
if (!(Test-Path -LiteralPath $dotnet)) { $dotnet = (Get-Command dotnet.exe -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1).Source }
if (!$dotnet -or !(@(& $dotnet --list-runtimes) -match '^Microsoft\.NETCore\.App 6\.')) { throw 'Install or expose the Windows x64 .NET 6 runtime. See README.md.' }
if ($InstallForSteam) {
    if ($PrepareOnly -or $ProfileHome) { throw 'The Steam installation uses the game folder. ProfileHome and PrepareOnly apply to isolated profiles.' }
    $tempRoot = [IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\','/')
    $stage = Join-Path $tempRoot ('RumbleSteamInstall-' + [guid]::NewGuid().ToString('N'))
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    Write-Host "Installing the loader patch in $GameRoot"
    Write-Host "Preparing bindings. Build logs are in $stage\build"
    & (Join-Path $compat 'New-Rumble06Profile.ps1') -GameRoot $GameRoot -OutputDirectory $stage -BinaryPayload (Join-Path $KitRoot 'payload') -DownloadCache $DownloadCache -IncludeUniverseLib:$IncludeUniverseLib
    & (Join-Path $compat 'Install-Rumble06Profile.ps1') -GameRoot $GameRoot -ProfileRoot (Join-Path $stage 'profile') -IncludeUniverseLib:$IncludeUniverseLib
    Write-Host 'Installed. You can now close this window and press Play in Steam.'
    $staged = Get-Item -LiteralPath $stage
    if ($staged.Parent.FullName -eq $tempRoot -and $staged.Name -match '^RumbleSteamInstall-[0-9a-f]{32}$' -and !($staged.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
        Remove-Item -LiteralPath $staged.FullName -Recurse -Force -ErrorAction Continue
    }
    return
}
if (!$ProfileHome) {
    $hash = [Security.Cryptography.SHA256]::Create()
    try { $pathKey = [BitConverter]::ToString($hash.ComputeHash([Text.Encoding]::UTF8.GetBytes($GameRoot.ToUpperInvariant()))).Replace('-','').Substring(0,8) }
    finally { $hash.Dispose() }
    $profiles = Join-Path $env:LOCALAPPDATA 'RumbleModding/TestProfiles'
    $family = $package -replace '-dev\.\d+$',''
    $ProfileHome = Join-Path $profiles ($family + '-' + $pathKey)
    if (!(Test-Path -LiteralPath (Join-Path $ProfileHome 'active-run.txt'))) {
        foreach ($version in @('dev.10','dev.9','dev.8','dev.7','dev.6','dev.5','dev.4','dev.3','dev.2')) {
            $previous = Join-Path $profiles ("$family-$version-" + $pathKey)
            if (Test-Path -LiteralPath (Join-Path $previous 'active-run.txt')) { $ProfileHome = $previous; break }
        }
    }
}
$ProfileHome = [IO.Path]::GetFullPath($ProfileHome).TrimEnd('\','/')
if ($ProfileHome -eq $GameRoot -or $ProfileHome.StartsWith($GameRoot + '\',[StringComparison]::OrdinalIgnoreCase)) { throw 'Choose a profile directory outside the game.' }
[void][IO.Directory]::CreateDirectory($ProfileHome)
$lockPath = Join-Path $ProfileHome 'setup.lock'
try { $lock = [IO.File]::Open($lockPath,[IO.FileMode]::OpenOrCreate,[IO.FileAccess]::Write,[IO.FileShare]::None) }
catch [IO.IOException] { throw "Another instance is preparing this test profile in $ProfileHome" }
try {
    $pointer = Join-Path $ProfileHome 'active-run.txt'
    $existing = Test-Path -LiteralPath $pointer
    $fresh = $false
    $payload = Join-Path $KitRoot 'payload'
    $managed = @('MelonLoader/net6/Il2CppInterop.Common.dll','MelonLoader/net6/Il2CppInterop.HarmonySupport.dll',
        'MelonLoader/net6/Il2CppInterop.Runtime.dll','MelonLoader/net6/Il2CppInterop.Generator.dll') + @((Get-RumbleSteamComponents).Keys)
    $explorer = 'Mods/UnityExplorer.ML.IL2CPP.CoreCLR.dll'
    $universe = 'UserLibs/UniverseLib.ML.IL2CPP.Interop.dll'
    $changes = [ordered]@{}
    if ($existing) {
        $run = (Get-Content -Raw -LiteralPath $pointer).Trim()
        if ($run -notmatch '^run-[a-fA-F0-9]{12}$') { throw "Invalid test profile pointer in $pointer" }
        $profileDir = Join-Path $ProfileHome "$run/profile"
        $cache = Get-RumbleBindingCache $profileDir
        $marker = Join-Path $profileDir 'binding-metadata.sha256'
        if ($cache.MetadataHash) { $lastMetadata = $cache.MetadataHash }
        elseif ([IO.File]::Exists($marker)) { $lastMetadata = [IO.File]::ReadAllText($marker).Trim() }
        else {
            $receipt = Get-Content -Raw -LiteralPath (Join-Path $profileDir 'generation.json') | ConvertFrom-Json
            # dev.2 prepared only Steam build 26953873 and recorded its native hash.
            $lastMetadata = $receipt.metadataSHA256
            if (!$lastMetadata -and $receipt.gameAssemblySHA512 -eq '01BA7079928AC1593732A17015E7B8E5B6B9A8194182E10546C78A727E9F8DA4AEEE7A6F1A9A8889923024D4CCC1171DD4D59961555C3FA96CE8FBF79776220B') {
                $lastMetadata = '0D892E808489A5646B02096013A678466755DFFEE5C56C40C2289CFE39A87274'
            }
        }
        $fresh = $cache.Complete -and $cache.Hash -eq $inputs.NativeHash -and $lastMetadata -eq $inputs.MetadataHash
        $explorerPath = Join-Path $profileDir $explorer
        $explorerHash = if ([IO.File]::Exists($explorerPath)) { (Get-FileHash -LiteralPath $explorerPath).Hash }
        # Upgrade the official RUMBLE Explorer and its previous packaged repair.
        $upstreamExplorer = 'C0B7A143999446A8B35CA55388E0CC547150B3AA5721C15CE652886ACB6E2A0E'
        $supportedExplorer = $false
        if ($explorerHash) {
            $patchedExplorer = (Get-FileHash -LiteralPath (Join-Path $payload ([IO.Path]::GetFileName($explorer))) -ErrorAction Stop).Hash
            $supportedExplorer = $explorerHash -in @($upstreamExplorer,'B8B7FC62C30016435D586C027F5A0CA6BA592472C796B0048F6969477A2BD823',$patchedExplorer)
            if ($explorerHash -in @($upstreamExplorer,'B8B7FC62C30016435D586C027F5A0CA6BA592472C796B0048F6969477A2BD823')) { $managed += $explorer }
        }
        if ($supportedExplorer -or $IncludeUniverseLib) {
            $universePath = Join-Path $profileDir $universe
            # The official Explorer package also supplies a UniverseLib. A custom library stays in place.
            if ($IncludeUniverseLib -or ![IO.File]::Exists($universePath) -or (Get-FileHash -LiteralPath $universePath -ErrorAction Stop).Hash -in @('039DEBED2E60EF308D47F36FAF88C37AE0D03AC8176A7FA5E6711D1B72CC59F2','54DE6F139F99B4E0F88CFF14FD265B59A0ECE2B99A2D8530D3F7C63E16F3A883','C7020555807FE90A4CD14262F32278E3B3559319632564AEC9486D2721372306')) { $managed += $universe }
        }
        foreach ($rel in $managed) {
            $name = [IO.Path]::GetFileName($rel)
            $expected = (Get-FileHash -LiteralPath (Join-Path $payload $name) -ErrorAction Stop).Hash
            $active = Join-Path $profileDir $rel
            $installedHash = if ([IO.File]::Exists($active)) { (Get-FileHash -LiteralPath $active -ErrorAction Stop).Hash }
            if ($installedHash -eq $expected) { continue }
            if ($rel -eq 'MelonLoader/net6/MelonLoader.dll' -and $installedHash -and !(Test-RumbleSupportedLoaderCore $installedHash)) {
                throw 'The isolated profile uses a custom MelonLoader core. Restore the official Windows x64 MelonLoader 0.7.3 core before upgrading this profile.'
            }
            $changes[$rel] = $expected
        }
        if ($PrepareOnly -and (!$fresh -or $changes.Count)) {
            $profilePath = (Get-Item -LiteralPath $profileDir).FullName
            $running = Get-CimInstance Win32_Process -Filter "Name='RUMBLE.exe'" | Where-Object { $_.CommandLine -and $_.CommandLine.IndexOf($profilePath,[StringComparison]::OrdinalIgnoreCase) -ge 0 }
            if ($running) { throw 'Close this RUMBLE profile before refreshing its bindings offline.' }
        }
    }
    if (!$existing -or $changes.Count -or ($PrepareOnly -and !$fresh)) {
        $newRun = 'run-' + [guid]::NewGuid().ToString('N').Substring(0,12)
        $out = Join-Path $ProfileHome $newRun
        [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
        Write-Host "Preparing RUMBLE bindings. Build logs are in $out\build"
        & (Join-Path $compat 'New-Rumble06Profile.ps1') -GameRoot $GameRoot -OutputDirectory $out -BinaryPayload $payload -DownloadCache $DownloadCache -IncludeUniverseLib:($IncludeUniverseLib -or $changes.Contains($universe))
        $newProfile = Join-Path $out 'profile'
        $cache = Get-RumbleBindingCache $newProfile
        $receipt = Get-Content -Raw -LiteralPath (Join-Path $newProfile 'generation.json') | ConvertFrom-Json
        if (!$cache.Complete -or $cache.Hash -ne $inputs.NativeHash -or $cache.MetadataHash -ne $inputs.MetadataHash -or
            $cache.Count -ne $receipt.generatedFiles -or $receipt.gameAssemblySHA512 -ne $inputs.NativeHash -or $receipt.metadataSHA256 -ne $inputs.MetadataHash) {
            throw 'The regenerated cache differs from the game inputs or file list.'
        }
        if ($existing) {
            # The developer's Explorer can exist only in the isolated profile. Select its repair using that profile's identity.
            if ($changes.Contains($explorer)) {
                $name = [IO.Path]::GetFileName($explorer)
                $manifest = Get-Content -LiteralPath (Join-Path $KitRoot 'SHA256SUMS.txt')
                $entry = $changes[$explorer] + '  payload/' + $name
                if ($manifest -notcontains $entry) { throw "Explorer payload differs from the kit manifest: $name" }
                [IO.File]::Copy((Join-Path $payload $name),(Join-Path $newProfile $explorer),$true)
                $explorerHash = $changes[$explorer]
            }
            foreach ($rel in $changes.Keys) {
                if ((Get-FileHash -LiteralPath (Join-Path $newProfile $rel) -ErrorAction Stop).Hash -ne $changes[$rel]) {
                    throw "Prepared profile differs from the kit payload: $rel"
                }
            }
            $receipt | Add-Member -NotePropertyName explorerSHA256 -NotePropertyValue $explorerHash -Force
            Write-RumbleText (Join-Path $newProfile 'generation.json') ($receipt | ConvertTo-Json -Depth 8)
            Set-RumblePreparedBindings $profileDir $newProfile @($changes.Keys)
        }
        else {
            $profileDir = $newProfile
            Write-RumbleText $pointer $newRun
        }
    } elseif (!$fresh) {
        # MelonLoader checks the native hash. Also invalidate for changed metadata or missing files.
        if ($cache.Hash -eq $inputs.NativeHash) {
            Write-RumbleText $cache.Path ([regex]::Replace($cache.Text,$cache.HashPattern,'GameAssemblyHash = ""'))
        }
        Write-Host 'MelonLoader will regenerate the bindings on this launch.'
    }
    $marker = Join-Path $profileDir 'binding-metadata.sha256'
    if (![IO.File]::Exists($marker) -or [IO.File]::ReadAllText($marker).Trim() -ne $inputs.MetadataHash) { Write-RumbleText $marker $inputs.MetadataHash }
    Write-Host "Test profile: $profileDir"
    Write-Host "Test mods go in: $profileDir\Mods"
    Write-Host "Test log: $profileDir\MelonLoader\Latest.log"
    if (!$PrepareOnly) {
        if (!$steam.SteamExe -or !(Test-Path -LiteralPath $steam.SteamExe)) { throw 'Steam must be installed and signed in to start RUMBLE.' }
        Start-Process -FilePath $steam.SteamExe -ArgumentList @('-applaunch','890550','--melonloader.basedir',('"' + $profileDir + '"')) -WindowStyle Hidden
    }
} finally { $lock.Dispose() }
