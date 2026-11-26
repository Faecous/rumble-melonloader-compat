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
$package = '0.7.3-rumble108.2-dev.2'
$nativeHash = '01BA7079928AC1593732A17015E7B8E5B6B9A8194182E10546C78A727E9F8DA4AEEE7A6F1A9A8889923024D4CCC1171DD4D59961555C3FA96CE8FBF79776220B'
$metadataHash = '0D892E808489A5646B02096013A678466755DFFEE5C56C40C2289CFE39A87274'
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
if ((Get-FileHash -LiteralPath (Join-Path $GameRoot 'GameAssembly.dll') -Algorithm SHA512).Hash -ne $nativeHash -or
    (Get-FileHash -LiteralPath (Join-Path $GameRoot 'RUMBLE_Data/il2cpp_data/Metadata/global-metadata.dat')).Hash -ne $metadataHash) {
    throw 'The game files differ from Steam RUMBLE 0.6 build 26953873. This test kit targets that specific build.'
}
if (!$PrepareOnly -and (Get-Process RUMBLE -ErrorAction SilentlyContinue)) { throw 'Close the running RUMBLE session before starting the test profile.' }
$dotnet = Join-Path $env:ProgramW6432 'dotnet/dotnet.exe'
if (!(Test-Path -LiteralPath $dotnet)) { $dotnet = (Get-Command dotnet.exe -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1).Source }
if (!$dotnet -or !(@(& $dotnet --list-runtimes) -match '^Microsoft\.NETCore\.App 6\.')) { throw 'Install or expose the Windows x64 .NET 6 runtime. See README.md.' }
if (!$ProfileHome) {
    $hash = [Security.Cryptography.SHA256]::Create()
    try { $pathKey = [BitConverter]::ToString($hash.ComputeHash([Text.Encoding]::UTF8.GetBytes($GameRoot.ToUpperInvariant()))).Replace('-','').Substring(0,8) }
    finally { $hash.Dispose() }
    $ProfileHome = Join-Path $env:LOCALAPPDATA "RumbleModding/TestProfiles/$package-$pathKey"
}
$ProfileHome = [IO.Path]::GetFullPath($ProfileHome).TrimEnd('\','/')
if ($ProfileHome -eq $GameRoot -or $ProfileHome.StartsWith($GameRoot + '\',[StringComparison]::OrdinalIgnoreCase)) { throw 'Choose a profile directory outside the game.' }
[void][IO.Directory]::CreateDirectory($ProfileHome)
$lockPath = Join-Path $ProfileHome 'setup.lock'
try { $lock = [IO.File]::Open($lockPath,[IO.FileMode]::OpenOrCreate,[IO.FileAccess]::Write,[IO.FileShare]::None) }
catch [IO.IOException] { throw "Another instance is preparing this test profile in $ProfileHome" }
try {
    $pointer = Join-Path $ProfileHome 'active-run.txt'
    if (Test-Path -LiteralPath $pointer) {
        $run = (Get-Content -Raw -LiteralPath $pointer).Trim()
        if ($run -notmatch '^run-[a-fA-F0-9]{12}$') { throw "Invalid test profile pointer in $pointer" }
        $profileDir = Join-Path $ProfileHome "$run/profile"
        $receipt = Get-Content -Raw -LiteralPath (Join-Path $profileDir 'generation.json') | ConvertFrom-Json
        if ($receipt.gameAssemblySHA512 -ne $nativeHash -or $receipt.generatedFiles -ne 183) { throw "Existing profile has different inputs in $profileDir" }
    } else {
        $run = 'run-' + [guid]::NewGuid().ToString('N').Substring(0,12)
        $out = Join-Path $ProfileHome $run
        [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
        Write-Host "Preparing a separate RUMBLE profile. Build logs are in $out\build"
        & (Join-Path $PSScriptRoot 'Compatibility/New-Rumble06Profile.ps1') -GameRoot $GameRoot -OutputDirectory $out -BinaryPayload (Join-Path $PSScriptRoot 'payload') -DownloadCache $DownloadCache -IncludeUniverseLib:$IncludeUniverseLib
        $profileDir = Join-Path $out 'profile'
        $receipt = Get-Content -Raw -LiteralPath (Join-Path $profileDir 'generation.json') | ConvertFrom-Json
        if ($receipt.generatedFiles -ne 183 -or $receipt.gameAssemblySHA512 -ne $nativeHash) { throw 'Profile generation produced unexpected output.' }
        $temp = "$pointer.$([guid]::NewGuid()).tmp"
        [IO.File]::WriteAllText($temp,$run)
        [IO.File]::Move($temp,$pointer)
    }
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
