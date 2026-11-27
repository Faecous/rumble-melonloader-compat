#requires -Version 5.1
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$OutputDirectory,
    [Parameter(Mandatory)][string]$GameRoot,
    [string]$StockUiFramework,
    [string]$UiFrameworkSource
)

$ErrorActionPreference = 'Stop'
$sourceRevision = '630a0c20e970eaa817c15e766a8813c2b906b582'
$sourceUrl = 'https://github.com/Reverb-And-Spice/UIFramework.git'
$stockHash = '9604AA73250154B5A4E8943A7A823E48D315C7C76A175FA31B538A5616085E2C'
$patchedHash = '2D2611EC3B8736E70C21666E481A32DA423E814313FD697A1820E42015E977CE'

$game = (Resolve-Path -LiteralPath $GameRoot).Path
if (!$StockUiFramework) {
    $StockUiFramework = Join-Path $game 'Mods/UIFramework.dll'
}
$stock = (Resolve-Path -LiteralPath $StockUiFramework).Path
if ((Get-FileHash -LiteralPath $stock).Hash -ne $stockHash) {
    throw 'This build requires the stock UIFramework 0.10.3 DLL. Supply it with -StockUiFramework if the installed provider is customized.'
}
if ($UiFrameworkSource) {
    $UiFrameworkSource = (Resolve-Path -LiteralPath $UiFrameworkSource).Path
}

$out = [IO.Path]::GetFullPath($OutputDirectory)
if (Test-Path -LiteralPath $out) {
    throw 'Choose a new output directory.'
}
[void][IO.Directory]::CreateDirectory($out)
Push-Location -LiteralPath $out
try {
    $sdk = dotnet --version
    if ($LASTEXITCODE -or $sdk -ne '9.0.318') { throw "Expected .NET SDK 9.0.318. Selected SDK is $sdk." }

    if (!$UiFrameworkSource) {
        $UiFrameworkSource = Join-Path $out 'upstream'
        git init --quiet $UiFrameworkSource
        if ($LASTEXITCODE) { throw 'Could not initialize the source checkout.' }
        git -C $UiFrameworkSource fetch --quiet --depth 1 $sourceUrl $sourceRevision
        if ($LASTEXITCODE) { throw 'Could not fetch the pinned UIFramework source.' }
    }
    $archive = Join-Path $out 'source.zip'
    git -c core.autocrlf=false -c core.eol=lf -C $UiFrameworkSource archive --format=zip "--output=$archive" $sourceRevision -- src
    if ($LASTEXITCODE) { throw 'Could not read the pinned UIFramework revision.' }
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    [IO.Compression.ZipFile]::ExtractToDirectory($archive, $out)
    git -c core.autocrlf=false apply --no-index --whitespace=error (Join-Path $PSScriptRoot 'uif-0.10.3-custom-entries.patch')
    if ($LASTEXITCODE) { throw 'Could not apply the custom-entry source patch.' }

    git -c core.autocrlf=false apply --no-index --whitespace=error (Join-Path $PSScriptRoot 'uif-screen-input-and-numbers.patch')
    if ($LASTEXITCODE) { throw 'Could not apply the screen input and numeric formatting patch.' }
    [IO.File]::Copy((Join-Path $PSScriptRoot 'MenuScreenInput.cs'), (Join-Path $out 'src/_CoreMod/MenuScreenInput.cs'))

    $refs = [IO.Directory]::CreateDirectory((Join-Path $out 'refs')).FullName
    $loader = Join-Path $game 'MelonLoader'
    $loaderRefs = 'MelonLoader','Il2CppInterop.Runtime','Il2CppInterop.Common','Tomlet','AssetsTools.NET','MonoMod.Utils'
    $gameRefs = 'Il2Cppmscorlib','Il2CppRUMBLE.Runtime','Unity.Collections','Unity.InputSystem','Unity.TextMeshPro',
        'UnityEngine.CoreModule','UnityEngine.UIModule','UnityEngine.UI','UnityEngine.AssetBundleModule',
        'UnityEngine.CrashReportingModule','UnityEngine.InputLegacyModule','UnityEngine.IdentifiersModule'
    foreach ($name in $loaderRefs) {
        [IO.File]::Copy((Join-Path $loader "net6/$name.dll"),(Join-Path $refs "$name.dll"))
    }
    foreach ($name in $gameRefs) {
        [IO.File]::Copy((Join-Path $loader "Il2CppAssemblies/$name.dll"),(Join-Path $refs "$name.dll"))
    }

    $transform = [IO.Directory]::CreateDirectory((Join-Path $out 'transform')).FullName
    foreach ($file in 'Program.cs','StockTransform.csproj') {
        [IO.File]::Copy((Join-Path $PSScriptRoot "StockTransform/$file"),(Join-Path $transform $file))
    }
    dotnet build (Join-Path $transform 'StockTransform.csproj') -c Release --nologo
    if ($LASTEXITCODE) { throw 'Could not build the stock-module transform.' }
    $tool = Join-Path $transform 'bin/Release/net6.0/StockTransform.dll'
    dotnet $tool extract-bundle $stock (Join-Path $out 'UIFramework.Assets.uiframework')
    if ($LASTEXITCODE) { throw 'Could not read the embedded asset bundle.' }

    [IO.File]::Copy((Join-Path $PSScriptRoot 'Provider.csproj'),(Join-Path $out 'Provider.csproj'))
    dotnet build (Join-Path $out 'Provider.csproj') -c Release --nologo
    if ($LASTEXITCODE) { throw 'Could not compile the custom-entry compatibility code.' }
    $output = Join-Path $out 'UIFramework.dll'
    dotnet $tool $stock (Join-Path $out 'bin/Release/net6.0/UIFramework.dll') $output
    if ($LASTEXITCODE) { throw 'Could not build the verified UIFramework module.' }
    $digest = Get-FileHash -LiteralPath $output
    if ($digest.Hash -ne $patchedHash) { throw 'The resulting DLL differs from the verified build.' }
    $digest
} finally {
    Pop-Location
}
