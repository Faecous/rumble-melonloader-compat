#requires -Version 5.1
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$GameRoot,
    [Parameter(Mandatory)][string]$OutputDirectory,
    [string]$StockModUI
)
$ErrorActionPreference = 'Stop'
$stockHash = 'A331CEA6049D190C92CA6717536347F95BAF125B9D34D671798EEE6B06D3D01B'
$outputHash = '4C57596BA880B9B7CB29AE1D540FC9B6D45C892A7EDD91DA62FAB517F7B8D406'
$game = (Resolve-Path -LiteralPath $GameRoot).Path
if (!$StockModUI) { $StockModUI = Join-Path $game 'Mods/ModUI.dll' }
$stock = (Resolve-Path -LiteralPath $StockModUI).Path
if ((Get-FileHash -LiteralPath $stock).Hash -ne $stockHash) {
    throw 'The reference input must be the public Baumritter RumbleModUI 2.1.2 DLL.'
}
$wrappers = (Resolve-Path -LiteralPath (Join-Path $game 'MelonLoader/Il2CppAssemblies')).Path
$loader = (Resolve-Path -LiteralPath (Join-Path $game 'MelonLoader/net6')).Path
$cecil = (Resolve-Path -LiteralPath (Join-Path $loader 'Mono.Cecil.dll')).Path
$out = [IO.Path]::GetFullPath($OutputDirectory)
$destination = Join-Path $out 'ModUI.dll'
if (Test-Path -LiteralPath $destination) { throw "Destination already exists: $destination" }
$null = [IO.Directory]::CreateDirectory($out)
foreach ($name in 'Overlay','Transform') {
    $obj = Join-Path $out "$name/obj/"
    $bin = Join-Path $out "$name/bin/"
    & dotnet build (Join-Path $PSScriptRoot "$name.csproj") -c Release '-p:EnableSourceControlManagerQueries=false' '-p:IncludeSourceRevisionInInformationalVersion=false' "-p:WrapperRoot=$wrappers" "-p:LoaderRoot=$loader" "-p:CecilPath=$cecil" "-p:BaseIntermediateOutputPath=$obj" -o $bin --nologo
    if ($LASTEXITCODE) { throw "$name build failed" }
}
# Verify an intermediate file before writing the deliverable.
$built = Join-Path $out 'Transform/ModUI.candidate.dll'
& dotnet (Join-Path $out 'Transform/bin/Transform.dll') $stock (Join-Path $out 'Overlay/bin/Overlay.dll') $built
if ($LASTEXITCODE) { throw 'Managed provider transform failed' }
if ((Get-FileHash -LiteralPath $built).Hash -ne $outputHash) {
    throw 'The compiler or reference inputs produced a different provider. See README.md for the verified toolchain.'
}
[IO.File]::Copy($built, $destination, $false)
Get-FileHash -LiteralPath $destination

