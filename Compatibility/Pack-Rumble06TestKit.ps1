#requires -Version 7.2
[CmdletBinding()]
param(
    [Alias('GameRoot')][Parameter(Mandatory)][string]$BinaryRoot,
    [Parameter(Mandatory)][string]$InteropSource,
    [Parameter(Mandatory)][string]$UniverseSource,
    [Parameter(Mandatory)][string]$Cpp2ILSource,
    [string]$SteamGenerator,
    [Parameter(Mandatory)][string]$SteamCore,
    [Parameter(Mandatory)][string]$StartupCompatibility,
    [Parameter(Mandatory)][string]$ExplorerSource,
    [Parameter(Mandatory)][string]$ExplorerBinary,
    [Parameter(Mandatory)][string]$GeneratorSource,
    [Parameter(Mandatory)][string]$GeneratorBinary,
    [string]$DownloadCache = (Join-Path $env:LOCALAPPDATA 'RumbleModding/Downloads'),
    [string]$OutputFile,
    [switch]$DownloadReader
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'RumbleBindingCache.ps1')
if (!$OutputFile) {
    $suffix = if ($DownloadReader) { '-small' } else { '' }
    $OutputFile = Join-Path $PSScriptRoot "RUMBLE-MelonLoader-0.7.3-rumble108.2-dev.18.1-win-x64$suffix.zip"
}
$OutputFile = [IO.Path]::GetFullPath($OutputFile)
$scratch = Join-Path ([IO.Path]::GetTempPath()) ('RumbleKit-' + [guid]::NewGuid().ToString('N'))
$kit = Join-Path $scratch 'kit'
foreach ($dir in @($kit,"$kit/payload","$kit/source","$kit/licenses","$kit/docs","$kit/Compatibility/patches")) {
    [void][IO.Directory]::CreateDirectory($dir)
}

function Copy-Pinned([string]$File,[string]$Name,[string]$Hash) {
    if ((Get-FileHash -LiteralPath $File).Hash -ne $Hash) { throw "Tested digest differs for $File" }
    [IO.File]::Copy($File,(Join-Path $kit $Name))
}

function Write-SourceArchive([string]$Tree,[string]$Commit,[string]$Name,[string[]]$Paths,[string[]]$Extra=@()) {
    if ((& git -C $Tree rev-parse HEAD) -ne $Commit) { throw "Unexpected $Name baseline" }
    $pathsToCopy = @(& git -C $Tree ls-files -- @Paths)
    if ($LASTEXITCODE -or !$pathsToCopy.Count) { throw "Missing $Name source files" }
    $zip = [IO.Compression.ZipFile]::Open("$kit/source/$Name.zip",[IO.Compression.ZipArchiveMode]::Create)
    try {
        foreach ($path in (@($pathsToCopy + $Extra) | Sort-Object -Unique)) {
            # Fetch upstream binary reference assemblies from their pinned revisions when rebuilding.
            if ($path -match '(?i)(^|/)libs?/|\.exe$|\.dll$') { continue }
            [void][IO.Compression.ZipFileExtensions]::CreateEntryFromFile($zip,(Join-Path $Tree $path),$path,[IO.Compression.CompressionLevel]::Optimal)
        }
    } finally { $zip.Dispose() }
}

$payloadFiles = [ordered]@{
    'MelonLoader/net6/Il2CppInterop.Common.dll'='AFCF3F33C51893A870AC6D6C9C99CC89D736301F5B5971C2F5BC7DC2A396149E'
    'MelonLoader/net6/Il2CppInterop.Runtime.dll'='3AD26F87E01168F57BE4D62A7977D137A7322239BE5C95A5947349AE156AFF25'
    'MelonLoader/net6/Il2CppInterop.HarmonySupport.dll'='6151844F4EB0F55F7356F129F06F8A1B72ABC7FBB17ACC42B584CD30345BFEA3'
}
foreach ($rel in $payloadFiles.Keys) {
    Copy-Pinned (Join-Path $BinaryRoot $rel) ('payload/' + [IO.Path]::GetFileName($rel)) $payloadFiles[$rel]
}
if (!$SteamGenerator) { $SteamGenerator = Join-Path $BinaryRoot 'MelonLoader/Dependencies/Il2CppAssemblyGenerator/Il2CppAssemblyGenerator.dll' }
$steamFiles = @{'MelonLoader.dll'=$SteamCore; 'Il2CppAssemblyGenerator.dll'=$SteamGenerator; 'RumbleStartupCompatibility.dll'=$StartupCompatibility
    'UnityExplorer.ML.IL2CPP.CoreCLR.dll'=$ExplorerBinary; 'UniverseLib.ML.IL2CPP.Interop.dll'=(Join-Path $BinaryRoot 'UserLibs/UniverseLib.ML.IL2CPP.Interop.dll')}
$components = Get-RumbleSteamComponents
foreach ($rel in $components.Keys) {
    $name = [IO.Path]::GetFileName($rel)
    Copy-Pinned $steamFiles[$name] "payload/$name" $components[$rel]
}
Copy-Pinned $GeneratorBinary 'payload/Il2CppInterop.Generator.dll' '3C73310C47DDEEECF504790FA71B0002A1DCC1CB796360744376FAB48F5C56E8'
if (!$DownloadReader) {
    Copy-Pinned "$DownloadCache/Cpp2IL-upstream-win-x64.zip" 'payload/Cpp2IL-upstream-win-x64.zip' 'C7568016465827312C20979B6B004EAED8742CE14EA0E03878A4DEEA66B9F1EA'
}
Copy-Pinned "$DownloadCache/upstream-plugin.nupkg" 'payload/upstream-plugin.nupkg' 'F059DFE7BA308E1EC99D82E2D93252CADA95CF0B2ACAACE3C0FCECF83656E000'
Copy-Pinned "$PSScriptRoot/patches/il2cppinterop-unity-6000.6.patch" 'Compatibility/patches/il2cppinterop-unity-6000.6.patch' '870E55E7090465EFD95CEEEC6326CEA9FE1C090B8FEFB11CD97537D438EAAB0B'
foreach ($name in @('Install RUMBLE Patch.cmd','SOURCES.md','README.md')) { Copy-Item -LiteralPath "$PSScriptRoot/TestKit/$name" -Destination $kit }
foreach ($name in @('Build-RumbleLibraries.ps1','Build-BindingGenerator.ps1','Build-RumbleExplorer.ps1','Build-SteamGenerator.ps1','Prepare-RumbleBindings.ps1','Install-Rumble06Profile.ps1','RumbleBindingCache.ps1','RumbleSteamEdition.ps1','RumblePatch.ps1','RumbleRollback.ps1','RumbleProviderPatch.ps1')) { Copy-Item -LiteralPath "$PSScriptRoot/$name" -Destination "$kit/Compatibility" }
[void][IO.Directory]::CreateDirectory("$kit/Compatibility/UiFramework/StockTransform")
foreach ($name in @('Build-RumbleUiFramework.ps1','Provider.csproj','uif-0.10.3-custom-entries.patch',
        'MenuScreenInput.cs','uif-screen-input-and-numbers.patch','make-delta.py','UiF-0.10.3-compat.delta.json','UiF-dev5-to-dev6.delta.json','StockTransform/Program.cs','StockTransform/StockTransform.csproj')) {
    Copy-Item -LiteralPath "$PSScriptRoot/UiFramework/$name" -Destination "$kit/Compatibility/UiFramework/$name"
}
[void][IO.Directory]::CreateDirectory("$kit/Compatibility/ModUI")
foreach ($name in @('Build-RumbleModUI.ps1','ModUI-2.1.2-screen-overlay.delta.json','ModUiOverlaySource.cs',
        'Overlay.csproj','README.md','Transform.cs','Transform.csproj')) {
    Copy-Item -LiteralPath "$PSScriptRoot/ModUI/$name" -Destination "$kit/Compatibility/ModUI/$name"
}
[void][IO.Directory]::CreateDirectory("$kit/Compatibility/SteamGenerator")
[void][IO.Directory]::CreateDirectory("$kit/Compatibility/StartupCompatibility")
Get-ChildItem -LiteralPath "$PSScriptRoot/StartupCompatibility" -File | Copy-Item -Destination "$kit/Compatibility/StartupCompatibility"
foreach ($name in @('Il2CppAssemblyGenerator.csproj','RumbleBindingCache.cs','RumbleExplorerSelection.cs')) { Copy-Item -LiteralPath "$PSScriptRoot/SteamGenerator/$name" -Destination "$kit/Compatibility/SteamGenerator" }
foreach ($name in @('respect-native-enums.patch','unity-6000.6-scene-roots.patch','unityexplorer-persistent-scene.patch','unityexplorer-manual-audio-properties.patch','steam-binding-cache.patch','preferences-create-parent.patch','mod-load-isolation.patch','explorer-selection.patch','validate-injected-signatures.patch','injected-type-names.patch','live-generic-method-context.patch','binding-generator.patch')) { Copy-Item -LiteralPath "$PSScriptRoot/patches/$name" -Destination "$kit/Compatibility/patches" }
foreach ($name in @('ThirdPartyChanges.md','Installation.md','SteamPlay.md','MenuCompatibility.md')) { Copy-Item -LiteralPath "$PSScriptRoot/../docs/$name" -Destination "$kit/docs" }
[void][IO.Directory]::CreateDirectory("$kit/docs/evidence")
foreach ($name in @('automatic-bindings-26953873.json','steam-play-26953873.json','menu-coverage-26953873.csv','menu-actions-26953873.csv','mod-load-isolation-26953873.json','dev9-inspector-26953873.json','dev11-explorer-26953873.json','dev11-ddol-26953873.png','dev13-span-26984129.json','dev13-ddol-26984129.png')) {
    Copy-Item -LiteralPath "$PSScriptRoot/../docs/evidence/$name" -Destination "$kit/docs/evidence"
}

Write-SourceArchive $InteropSource '81a6f78c8b653e0da4a3420ac4cd00819e8b6292' 'Il2CppInterop-patched' @(
    'Il2CppInterop.Common','Il2CppInterop.Runtime','Il2CppInterop.HarmonySupport','Directory.Build.props','global.json','logo','README.md','LICENSE'
) @('Il2CppInterop.Runtime/Runtime/VersionSpecific/Assembly/Assembly_108_0.cs','Il2CppInterop.Runtime/Runtime/VersionSpecific/Class/Class_108_0.cs','Il2CppInterop.Runtime/Injection/Hooks/GlobalMetadata_GetTypeNameInfoFromType_Hook.cs')
Write-SourceArchive $UniverseSource '9c422939d5863c3b52113dc917c6dc15b63fde40' 'UniverseLib-Rumble-patched' @('src','build.ps1','LICENSE','README.md')
Write-SourceArchive $ExplorerSource '90126c3112e2df569c0eec4a408a93f8f7d30b31' 'UnityExplorer-Rumble-patched' @('src','build.ps1','LICENSE','README.md','THIRDPARTY_LICENSES.md')
Write-SourceArchive $GeneratorSource 'dbda1cb353b0f4253345dc45136d170b9e50a5a0' 'BindingGenerator-patched' @('Il2CppInterop.Common','Il2CppInterop.Generator','Directory.Build.props','global.json','logo','LICENSE','README.md') @('Il2CppInterop.Generator/Passes/RumbleGuiStyleConstructor.cs','Il2CppInterop.Generator/Utils/NativeSpanPinning.cs')
foreach ($license in @(@($InteropSource,'Il2CppInterop-LGPL-3.0.txt'),@($UniverseSource,'UniverseLib-LGPL-2.1.txt'),@($Cpp2ILSource,'Cpp2IL-MIT.txt'))) {
    Copy-Item -LiteralPath (Join-Path $license[0] 'LICENSE') -Destination (Join-Path "$kit/licenses" $license[1])
}
foreach ($name in @('MelonLoader-Apache-2.0.txt','MelonLoader-NOTICE.txt')) { Copy-Item -LiteralPath "$PSScriptRoot/../licenses/$name" -Destination "$kit/licenses" }
Copy-Item -LiteralPath "$ExplorerSource/LICENSE" -Destination "$kit/licenses/UnityExplorer-GPL-3.0.txt"
Copy-Item -LiteralPath "$ExplorerSource/THIRDPARTY_LICENSES.md" -Destination "$kit/licenses/UnityExplorer-third-party.md"
$extraNotices = @(
    @('itsRevela-GPL-3.0.txt','https://raw.githubusercontent.com/itsRevela/Moon-Sweeper-Mahjong/9693fee5b8c58880b312c48882c21469580a3ea2/LICENSE','D0495053051967EBE76FB1FACD287D79D1ED800DA1BE75CF501A556BC39A0472'),
    @('TerraFX-MIT.txt','https://raw.githubusercontent.com/terrafx/terrafx.interop.windows/fadce5a41fa5e6f0282e80e96f033d0a2c130991/LICENSE.md','71944BCABB09FB14B05C63DD4C10EDC4C3C323C2ED9A701D5EF3C28CA1A1B56D')
)
foreach ($notice in $extraNotices) {
    $file = Join-Path $scratch $notice[0]
    Invoke-WebRequest -UseBasicParsing -Uri $notice[1] -OutFile $file -TimeoutSec 30
    Copy-Pinned $file ('licenses/' + $notice[0]) $notice[2]
}
$files = Get-ChildItem -LiteralPath $kit -Recurse -File | Sort-Object FullName
$lines = foreach ($f in $files) {
    $rel = [IO.Path]::GetRelativePath($kit,$f.FullName).Replace('\','/')
    (Get-FileHash -LiteralPath $f.FullName).Hash + '  ' + $rel
}
[IO.File]::WriteAllLines("$kit/SHA256SUMS.txt",[string[]]$lines)
[void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($OutputFile))
$tempZip = "$OutputFile.$([guid]::NewGuid()).tmp"
try {
    [IO.Compression.ZipFile]::CreateFromDirectory($kit,$tempZip,[IO.Compression.CompressionLevel]::Optimal,$false)
    [IO.File]::Move($tempZip,$OutputFile,$true)
} finally { if ([IO.File]::Exists($tempZip)) { [IO.File]::Delete($tempZip) } }
Get-Item -LiteralPath $OutputFile | Select-Object FullName,Length,@{n='SHA256';e={(Get-FileHash -LiteralPath $_.FullName).Hash}}
