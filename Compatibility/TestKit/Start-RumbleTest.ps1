#requires -Version 5.1
[CmdletBinding()]
param(
    [string]$GameRoot,
    [string]$ProfileHome,
    [string]$DownloadCache = (Join-Path $env:LOCALAPPDATA 'RumbleModding/Downloads'),
    [switch]$PrepareOnly,
    [switch]$IncludeUniverseLib
)

$ErrorActionPreference = 'Stop'
$package = '0.7.3-rumble108.2-dev.3'
. (Join-Path $PSScriptRoot 'Compatibility/RumbleBindingCache.ps1')
$steam = Get-ItemProperty -LiteralPath 'HKCU:/Software/Valve/Steam' -ErrorAction SilentlyContinue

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
if (!$PrepareOnly -and (Get-Process RUMBLE -ErrorAction SilentlyContinue)) { throw 'Close the running RUMBLE session before starting the test profile.' }
$dotnet = Join-Path $env:ProgramW6432 'dotnet/dotnet.exe'
if (!(Test-Path -LiteralPath $dotnet)) { $dotnet = (Get-Command dotnet.exe -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1).Source }
if (!$dotnet -or !(@(& $dotnet --list-runtimes) -match '^Microsoft\.NETCore\.App 6\.')) { throw 'Install or expose the Windows x64 .NET 6 runtime. See README.md.' }
if (!$ProfileHome) {
    $hash = [Security.Cryptography.SHA256]::Create()
    try { $pathKey = [BitConverter]::ToString($hash.ComputeHash([Text.Encoding]::UTF8.GetBytes($GameRoot.ToUpperInvariant()))).Replace('-','').Substring(0,8) }
    finally { $hash.Dispose() }
    $profiles = Join-Path $env:LOCALAPPDATA 'RumbleModding/TestProfiles'
    $family = $package -replace '-dev\.\d+$',''
    $ProfileHome = Join-Path $profiles ($family + '-' + $pathKey)
    $previous = Join-Path $profiles ("0.7.3-rumble108.2-dev.2-" + $pathKey)
    if (!(Test-Path -LiteralPath (Join-Path $ProfileHome 'active-run.txt')) -and (Test-Path -LiteralPath (Join-Path $previous 'active-run.txt'))) { $ProfileHome = $previous }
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
    if ($existing) {
        $run = (Get-Content -Raw -LiteralPath $pointer).Trim()
        if ($run -notmatch '^run-[a-fA-F0-9]{12}$') { throw "Invalid test profile pointer in $pointer" }
        $profileDir = Join-Path $ProfileHome "$run/profile"
        $cache = Get-RumbleBindingCache $profileDir
        $marker = Join-Path $profileDir 'binding-metadata.sha256'
        if ([IO.File]::Exists($marker)) { $lastMetadata = [IO.File]::ReadAllText($marker).Trim() }
        else {
            $receipt = Get-Content -Raw -LiteralPath (Join-Path $profileDir 'generation.json') | ConvertFrom-Json
            # dev.2 prepared only Steam build 26953873 and recorded its native hash.
            $lastMetadata = $receipt.metadataSHA256
            if (!$lastMetadata -and $receipt.gameAssemblySHA512 -eq '01BA7079928AC1593732A17015E7B8E5B6B9A8194182E10546C78A727E9F8DA4AEEE7A6F1A9A8889923024D4CCC1171DD4D59961555C3FA96CE8FBF79776220B') {
                $lastMetadata = '0D892E808489A5646B02096013A678466755DFFEE5C56C40C2289CFE39A87274'
            }
        }
        $fresh = $cache.Complete -and $cache.Hash -eq $inputs.NativeHash -and $lastMetadata -eq $inputs.MetadataHash
        if ($PrepareOnly -and !$fresh) {
            $profilePath = (Get-Item -LiteralPath $profileDir).FullName
            $running = Get-CimInstance Win32_Process -Filter "Name='RUMBLE.exe'" | Where-Object { $_.CommandLine -and $_.CommandLine.IndexOf($profilePath,[StringComparison]::OrdinalIgnoreCase) -ge 0 }
            if ($running) { throw 'Close this RUMBLE profile before refreshing its bindings offline.' }
        }
    }
    if (!$existing -or ($PrepareOnly -and !$fresh)) {
        $newRun = 'run-' + [guid]::NewGuid().ToString('N').Substring(0,12)
        $out = Join-Path $ProfileHome $newRun
        [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
        Write-Host "Preparing RUMBLE bindings. Build logs are in $out\build"
        & (Join-Path $PSScriptRoot 'Compatibility/New-Rumble06Profile.ps1') -GameRoot $GameRoot -OutputDirectory $out -BinaryPayload (Join-Path $PSScriptRoot 'payload') -DownloadCache $DownloadCache -IncludeUniverseLib:$IncludeUniverseLib
        $newProfile = Join-Path $out 'profile'
        $cache = Get-RumbleBindingCache $newProfile
        $receipt = Get-Content -Raw -LiteralPath (Join-Path $newProfile 'generation.json') | ConvertFrom-Json
        if (!$cache.Complete -or $cache.Hash -ne $inputs.NativeHash -or $cache.Count -ne $receipt.generatedFiles -or $receipt.metadataSHA256 -ne $inputs.MetadataHash) { throw 'The regenerated cache differs from the game inputs or file list.' }
        if ($existing) { Set-RumblePreparedBindings $profileDir $newProfile }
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
    # An Explorer DLL may have been added to this test profile after the initial setup.
    $universeName = 'UniverseLib.ML.IL2CPP.Interop.dll'
    $universeDest = Join-Path "$profileDir/UserLibs" $universeName
    if (($IncludeUniverseLib -or (Test-Path -LiteralPath "$profileDir/Mods/UnityExplorer.ML.IL2CPP.CoreCLR.dll")) -and !(Test-Path -LiteralPath $universeDest)) {
        $supplied = Join-Path "$PSScriptRoot/payload" $universeName
        if ((Get-FileHash -LiteralPath $supplied).Hash -ne '54DE6F139F99B4E0F88CFF14FD265B59A0ECE2B99A2D8530D3F7C63E16F3A883') { throw 'UniverseLib differs from the release hash.' }
        [IO.File]::Copy($supplied,$universeDest)
    }
    Write-Host "Test profile: $profileDir"
    Write-Host "Test mods go in: $profileDir\Mods"
    Write-Host "Test log: $profileDir\MelonLoader\Latest.log"
    if (!$PrepareOnly) {
        if (!$steam.SteamExe -or !(Test-Path -LiteralPath $steam.SteamExe)) { throw 'Steam must be installed and signed in to start RUMBLE.' }
        Start-Process -FilePath $steam.SteamExe -ArgumentList @('-applaunch','890550','--melonloader.basedir',('"' + $profileDir + '"')) -WindowStyle Hidden
    }
} finally { $lock.Dispose() }
