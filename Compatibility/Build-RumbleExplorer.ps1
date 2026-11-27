#requires -Version 5.1
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$OutputDirectory,
    [Parameter(Mandatory)][string]$UniverseLib,
    [string]$ExplorerSource
)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.IO.Compression.FileSystem
if ((Get-FileHash -LiteralPath $UniverseLib).Hash -ne 'C7020555807FE90A4CD14262F32278E3B3559319632564AEC9486D2721372306') { throw 'Use the UniverseLib DLL from this kit.' }
$out = [IO.Path]::GetFullPath($OutputDirectory)
if (Test-Path -LiteralPath $out) { throw 'Choose a new build directory.' }
[void][IO.Directory]::CreateDirectory($out)
$rev = '90126c3112e2df569c0eec4a408a93f8f7d30b31'
if (!$ExplorerSource) {
    $ExplorerSource = Join-Path $out 'upstream'
    git init --quiet $ExplorerSource
    if ($LASTEXITCODE) { throw 'Unable to initialize the source checkout.' }
    git -C $ExplorerSource fetch --quiet --depth 1 https://github.com/blankochan/UnityExplorer-Rumble.git $rev
    if ($LASTEXITCODE) { throw 'Unable to fetch the pinned UnityExplorer source.' }
}
$zip = Join-Path $out 'source.zip'
git -C $ExplorerSource archive --format=zip "--output=$zip" $rev -- src lib
if ($LASTEXITCODE) { throw 'Unable to archive the pinned Explorer source and references.' }
$tree = Join-Path $out 'source'
[IO.Compression.ZipFile]::ExtractToDirectory($zip,$tree)
$libDir = Join-Path $tree 'UniverseLib/Release/UniverseLib.Il2Cpp.Interop'
[void][IO.Directory]::CreateDirectory($libDir)
[IO.File]::Copy((Resolve-Path -LiteralPath $UniverseLib).Path,(Join-Path $libDir 'UniverseLib.ML.IL2CPP.Interop.dll'))
Push-Location -LiteralPath $tree
try {
    git apply --no-index --whitespace=nowarn (Join-Path $PSScriptRoot 'patches/unityexplorer-persistent-scene.patch')
    if ($LASTEXITCODE) { throw 'The Explorer source patch failed.' }
    git apply --no-index --whitespace=nowarn (Join-Path $PSScriptRoot 'patches/unityexplorer-manual-audio-properties.patch')
    if ($LASTEXITCODE) { throw 'The Explorer audio inspector patch failed.' }
    dotnet build src/UnityExplorer.csproj -c ML_Cpp_CoreCLR -p:DebugType=none -p:DebugSymbols=false -p:Deterministic=true "-p:PathMap=$tree=/_/UnityExplorer" --nologo
    if ($LASTEXITCODE) { throw 'The Explorer build failed.' }
    # The C# console is part of the upstream release DLL. Using a deterministic
    # ILRepack keeps that distribution layout and produces verifiable builds.
    $toolPackage = Join-Path $out 'ilrepack.2.0.48.nupkg'
    Invoke-WebRequest -UseBasicParsing -Uri 'https://api.nuget.org/v3-flatcontainer/ilrepack/2.0.48/ilrepack.2.0.48.nupkg' -OutFile $toolPackage
    if ((Get-FileHash -LiteralPath $toolPackage).Hash -ne '799017B829A6ED69FAC0D4FC0A874A4A6A9951F46D73A3CCE20BA016796B949F') { throw 'The ILRepack package differs from the pinned build tool.' }
    $tool = Join-Path $out 'ilrepack'
    [IO.Compression.ZipFile]::ExtractToDirectory($toolPackage,$tool)
    $release = Join-Path $tree 'Release/UnityExplorer.MelonLoader.IL2CPP.CoreCLR'
    $file = 'UnityExplorer.ML.IL2CPP.CoreCLR.dll'
    $merged = Join-Path $out 'merged'
    [void][IO.Directory]::CreateDirectory($merged)
    & "$tool/tools/ILRepack.exe" /target:library /ndebug "/lib:$tree/lib/net6" "/lib:$tree/lib/interop" "/lib:$release" /internalize "/out:$merged/$file" "$release/$file" "$release/mcs.dll"
    if ($LASTEXITCODE) { throw 'Embedding the Explorer C# console failed.' }
    [IO.File]::Copy("$merged/$file","$release/$file",$true)
} finally { Pop-Location }
Get-FileHash -LiteralPath (Join-Path $tree 'Release/UnityExplorer.MelonLoader.IL2CPP.CoreCLR/UnityExplorer.ML.IL2CPP.CoreCLR.dll')
