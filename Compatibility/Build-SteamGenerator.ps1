#requires -Version 5.1
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$OutputDirectory,
    [string]$MelonLoaderSource,
    [string]$StockZip
)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.IO.Compression.FileSystem
$out = [IO.Path]::GetFullPath($OutputDirectory)
if (Test-Path -LiteralPath $out) { throw 'Choose a new output directory.' }
[void][IO.Directory]::CreateDirectory($out)
$revision = '982ed9981ac5b0619648a2e79bcc02fd8861db33'
if (!$MelonLoaderSource) {
    $MelonLoaderSource = Join-Path $out 'upstream'
    git init --quiet $MelonLoaderSource
    if ($LASTEXITCODE) { throw 'Unable to initialize the source checkout.' }
    git -C $MelonLoaderSource fetch --quiet --depth 1 https://github.com/LavaGang/MelonLoader.git $revision
    if ($LASTEXITCODE) { throw 'Unable to fetch MelonLoader 0.7.3.' }
}
$sources = Join-Path $out 'sources.zip'
git -c core.autocrlf=false -c core.eol=lf -C $MelonLoaderSource archive --format=zip "--output=$sources" $revision -- Directory.Build.props MelonLoader Dependencies/Il2CppAssemblyGenerator MelonLoader.Bootstrap/Logging/ColorARGB.cs MelonLoader.Bootstrap/SharedDelegates.cs
if ($LASTEXITCODE) { throw 'Unable to read the pinned MelonLoader sources.' }
$tree = Join-Path $out 'source'
[IO.Compression.ZipFile]::ExtractToDirectory($sources,$tree)
Push-Location -LiteralPath $tree
try {
    git -c core.autocrlf=false apply --no-index --whitespace=error (Join-Path $PSScriptRoot 'patches/steam-binding-cache.patch')
    if ($LASTEXITCODE) { throw 'MelonLoader source patch failed.' }
    git -c core.autocrlf=false apply --no-index --whitespace=error (Join-Path $PSScriptRoot 'patches/preferences-create-parent.patch')
    if ($LASTEXITCODE) { throw 'MelonLoader preferences source patch failed.' }
    git -c core.autocrlf=false apply --no-index --whitespace=error (Join-Path $PSScriptRoot 'patches/mod-load-isolation.patch')
    if ($LASTEXITCODE) { throw 'MelonLoader mod load isolation source patch failed.' }
    git -c core.autocrlf=false apply --no-index --whitespace=error (Join-Path $PSScriptRoot 'patches/explorer-selection.patch')
    if ($LASTEXITCODE) { throw 'MelonLoader Explorer selection patch failed.' }
    [IO.File]::Copy((Join-Path $PSScriptRoot 'SteamGenerator/RumbleExplorerSelection.cs'),(Join-Path $tree 'MelonLoader/Melons/RumbleExplorerSelection.cs'))
} finally { Pop-Location }
$project = Join-Path $tree 'Dependencies/Il2CppAssemblyGenerator'
foreach ($file in @('Il2CppAssemblyGenerator.csproj','RumbleBindingCache.cs')) {
    [IO.File]::Copy((Join-Path "$PSScriptRoot/SteamGenerator" $file),(Join-Path $project $file),$true)
}
if (!$StockZip) {
    $StockZip = Join-Path $out 'MelonLoader.x64.zip'
    Invoke-WebRequest -UseBasicParsing -Uri 'https://github.com/LavaGang/MelonLoader/releases/download/v0.7.3/MelonLoader.x64.zip' -OutFile $StockZip -TimeoutSec 180
}
if ((Get-FileHash -LiteralPath $StockZip).Hash -ne '5B2B2F3D1CD42B59EC886C5BDC2663EDAE87A0097A4F4A8F58C0965A99DDA416') { throw 'The stock MelonLoader archive differs from the pinned release.' }
$refs = Join-Path $project 'refs'
[void][IO.Directory]::CreateDirectory($refs)
$zip = [IO.Compression.ZipFile]::OpenRead((Resolve-Path -LiteralPath $StockZip).Path)
try {
    foreach ($name in @('MelonLoader','AssetRipper.Primitives','Iced','AsmResolver','AsmResolver.DotNet','AsmResolver.PE',
        'AsmResolver.PE.File','Il2CppInterop.Common','Il2CppInterop.Generator','Il2CppInterop.Runtime','Mono.Cecil','Microsoft.Extensions.Logging.Abstractions',
        'System.Diagnostics.DiagnosticSource','Tomlet')) {
        $entry = $zip.GetEntry("MelonLoader/net6/$name.dll")
        if (!$entry) { throw "Missing stock reference $name" }
        [IO.Compression.ZipFileExtensions]::ExtractToFile($entry,(Join-Path $refs "$name.dll"))
    }
} finally { $zip.Dispose() }
Push-Location -LiteralPath $out
try {
    $sdk = & dotnet --version
    if ($LASTEXITCODE -or $sdk -ne '9.0.318') { throw "The pinned release build uses .NET SDK 9.0.318. Selected SDK is $sdk." }
    $sourceRoot = $tree.Replace('\','/') + '/'
    $bin = Join-Path $out 'bin'
    $main = Join-Path $tree 'MelonLoader/MelonLoader.csproj'
    $coreArgs = @('build',$main,'-c','Release','-f','net6.0','-r','win-x64',"-p:SolutionDir=$sourceRoot",
        '-p:Platform=x64','-p:TargetFrameworks=net6.0','-p:DotNetTarget=net6.0','-p:RuntimeIdentifiers=win-x64',
        "-p:PathMap=$tree=/_/MelonLoader",'-p:DebugType=embedded','-p:ContinuousIntegrationBuild=true',
        '-p:NuGetAudit=false','-p:GeneratePackageOnBuild=false','--nologo')
    & dotnet @coreArgs
    if ($LASTEXITCODE) { throw 'Could not build the early-start MelonLoader core.' }
    $generator = Join-Path $project 'Il2CppAssemblyGenerator.csproj'
    & dotnet build $generator -c Release -p:ImportDirectoryBuildProps=false -p:NuGetAudit=false -o $bin --nologo
    if ($LASTEXITCODE) { throw 'Could not build the Steam generator module.' }
    [IO.File]::Copy((Join-Path $tree 'Output/Release/win-x64/MelonLoader/net6.0/MelonLoader.dll'),
        (Join-Path $bin 'MelonLoader.dll'))
} finally { Pop-Location }
Get-FileHash -LiteralPath (Join-Path $bin 'MelonLoader.dll'),(Join-Path $bin 'Il2CppAssemblyGenerator.dll')
