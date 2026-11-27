#requires -Version 5.1
[CmdletBinding()]
param(
    [string]$GameRoot = 'F:/Steam/steamapps/common/RUMBLE',
    [Parameter(Mandatory)][string]$OutputDirectory,
    [string]$DownloadCache = (Join-Path $env:LOCALAPPDATA 'RumbleModding/Downloads'),
    [switch]$BuildReaderFromSource,
    [string]$BinaryPayload,
    [switch]$IncludeUniverseLib
)
# Repository-only fixture builder, used by the developer launcher and integration tests.
$ErrorActionPreference = 'Stop'
& (Join-Path $PSScriptRoot 'Prepare-RumbleBindings.ps1') @PSBoundParameters
$out = (Resolve-Path -LiteralPath $OutputDirectory).Path
$prepared = Get-Item -LiteralPath (Join-Path $out 'prepared')
$profile = Join-Path $out 'profile'
if ($prepared.Parent.FullName -ne $out -or [IO.Path]::GetDirectoryName($profile) -ne $out -or
    ($prepared.Attributes -band [IO.FileAttributes]::ReparsePoint) -or (Test-Path -LiteralPath $profile)) { throw 'Unexpected developer output directory.' }
Move-Item -LiteralPath $prepared.FullName -Destination $profile

function Copy-MissingFile([string]$From,[string]$To) {
    if ([IO.File]::Exists($From) -and ![IO.File]::Exists($To)) {
        [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($To))
        [IO.File]::Copy($From,$To)
    }
}
$game = (Resolve-Path -LiteralPath $GameRoot).Path
$sourceLoader = Join-Path $game 'MelonLoader'
$loader = Join-Path $profile 'MelonLoader'
$generator = 'Dependencies/Il2CppAssemblyGenerator'
foreach ($dir in @('net6','net35','net472','Documentation','Dependencies')) {
    $source = Join-Path $sourceLoader $dir
    if (!(Test-Path -LiteralPath $source)) { continue }
    $parts = if ($dir -eq 'Dependencies') { Get-ChildItem -LiteralPath $source | Where-Object Name -ne 'Il2CppAssemblyGenerator' }
             else { Get-Item -LiteralPath $source }
    foreach ($part in $parts) {
        $files = if ($part.PSIsContainer) { Get-ChildItem -LiteralPath $part.FullName -Recurse -File }
                 else { $part }
        foreach ($file in $files) {
            $relative = $file.FullName.Substring($sourceLoader.Length+1)
            Copy-MissingFile $file.FullName (Join-Path $loader $relative)
        }
    }
}
foreach ($file in Get-ChildItem -LiteralPath (Join-Path $sourceLoader $generator) -File) {
    Copy-MissingFile $file.FullName (Join-Path "$loader/$generator" $file.Name)
}
foreach ($dir in @('Mods','Plugins','UserData','UserLibs',"MelonLoader/$generator/Il2CppInterop")) {
    [void][IO.Directory]::CreateDirectory((Join-Path $profile $dir))
}
$explorer = 'Mods/UnityExplorer.ML.IL2CPP.CoreCLR.dll'
if ([IO.File]::Exists((Join-Path $game $explorer))) {
    Copy-MissingFile (Join-Path $game $explorer) (Join-Path $profile $explorer)
    $library = 'UserLibs/UniverseLib.ML.IL2CPP.Interop.dll'
    Copy-MissingFile (Join-Path $game $library) (Join-Path $profile $library)
}
if (!$BinaryPayload) { Copy-MissingFile "$game/UserData/Loader.cfg" "$profile/UserData/Loader.cfg" }
Write-Output "Prepared developer profile in $profile"
