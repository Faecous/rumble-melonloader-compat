#requires -Version 5.1
[CmdletBinding()]
param(
    [string]$GameRoot,
    [string]$DownloadCache = (Join-Path $env:LOCALAPPDATA 'RumbleModding/Downloads'),
    [switch]$IncludeUniverseLib,
    [switch]$Proton
)

$ErrorActionPreference = 'Stop'
$package = '0.7.3-rumble108.2-dev.14'
. (Join-Path $PSScriptRoot 'RumbleBindingCache.ps1')
$steam = Get-ItemProperty -LiteralPath 'HKCU:/Software/Valve/Steam' -ErrorAction SilentlyContinue
Write-Host 'RUMBLE Patch Installer - locating Steam and checking the installed game.'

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
if ($Proton) {
    # Wine can report its own version.dll resources for the official proxy on disk.
    $proxy = Join-Path $GameRoot 'version.dll'
    if (!(Test-Path -LiteralPath $proxy -PathType Leaf) -or
        (Get-FileHash -LiteralPath $proxy).Hash -ne '0CE7A4E530C7F83F172A2C44AED45EEDB3BDCF06B83760F143A0FBA6885FA929') {
        throw 'RUMBLE needs version.dll from the official Windows x64 MelonLoader 0.7.3 ZIP beside RUMBLE.exe.'
    }
} else {
    $bootstrap = @(Get-ChildItem -LiteralPath $GameRoot -File -Filter '*.dll' | Where-Object {
        $_.VersionInfo.FileDescription -eq 'MelonLoader.Bootstrap' -and $_.VersionInfo.FileVersion -eq '0.7.3.0'
    })
    if (!$bootstrap.Count) { throw 'The MelonLoader 0.7.3 Windows bootstrap is missing beside RUMBLE.exe. See README.md.' }
}
if (Get-Process RUMBLE -ErrorAction SilentlyContinue | Where-Object Path -eq $gameExe) { throw 'Close RUMBLE and run the installer again.' }
$dotnet = Join-Path $env:ProgramW6432 'dotnet/dotnet.exe'
if (!(Test-Path -LiteralPath $dotnet)) { $dotnet = (Get-Command dotnet.exe -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1).Source }
if (!$dotnet -or !(@(& $dotnet --list-runtimes) -match '^Microsoft\.NETCore\.App 6\.')) { throw 'Install the Windows x64 .NET 6 runtime. See README.md.' }
$tempRoot = [IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\','/')
$stage = Join-Path $tempRoot ('RumbleSteamInstall-' + [guid]::NewGuid().ToString('N'))
$payload = Join-Path (Split-Path -Parent $PSScriptRoot) 'payload'
[Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
Write-Host "Installing the patch for Steam in $GameRoot"
try {
    & (Join-Path $PSScriptRoot 'Prepare-RumbleBindings.ps1') -GameRoot $GameRoot -OutputDirectory $stage -BinaryPayload $payload -DownloadCache $DownloadCache -IncludeUniverseLib:$IncludeUniverseLib
    & (Join-Path $PSScriptRoot 'Install-Rumble06Profile.ps1') -GameRoot $GameRoot -ProfileRoot (Join-Path $stage 'prepared') -IncludeUniverseLib:$IncludeUniverseLib
} catch {
    if (Test-Path -LiteralPath (Join-Path $stage 'build')) {
        $logs = Join-Path $GameRoot ('backups for rollback/install-logs/' + [IO.Path]::GetFileName($stage))
        [void][IO.Directory]::CreateDirectory($logs)
        Get-ChildItem -LiteralPath (Join-Path $stage 'build') -File -Filter '*.log' | Copy-Item -Destination $logs
        Write-Host "Installation logs are in $logs"
    }
    throw
} finally {
    if (Test-Path -LiteralPath $stage) {
        $staged = Get-Item -LiteralPath $stage
        if ($staged.Parent.FullName -eq $tempRoot -and $staged.Name -match '^RumbleSteamInstall-[0-9a-f]{32}$' -and !($staged.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
            Remove-Item -LiteralPath $staged.FullName -Recurse -Force -ErrorAction Continue
        }
    }
}
Write-Host 'Installed. Close this window and press Play in Steam.'
