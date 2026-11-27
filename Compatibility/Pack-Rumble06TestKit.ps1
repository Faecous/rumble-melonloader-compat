#requires -Version 7.2
[CmdletBinding()]
param(
    [Alias('GameRoot')][Parameter(Mandatory)][string]$BinaryRoot,
    [Parameter(Mandatory)][string]$InteropSource,
    [Parameter(Mandatory)][string]$UniverseSource,
    [Parameter(Mandatory)][string]$Cpp2ILSource,
    [string]$DownloadCache = (Join-Path $env:LOCALAPPDATA 'RumbleModding/Downloads'),
    [string]$OutputFile,
    [switch]$DownloadReader
)

$ErrorActionPreference = 'Stop'
if (!$OutputFile) {
    $suffix = if ($DownloadReader) { '-small' } else { '' }
    $OutputFile = Join-Path $PSScriptRoot "RUMBLE-MelonLoader-0.7.3-rumble108.2-dev.3-win-x64$suffix.zip"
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
    'MelonLoader/net6/Il2CppInterop.Runtime.dll'='E2809E3D9E29B8D6C59BD9C91CA50487BA64B2F416635CD485C85AED96C5FBB2'
    'MelonLoader/net6/Il2CppInterop.HarmonySupport.dll'='F4CDF454EBF299E2B45B02DE86FBC70BE43D1C97791603DD294AA6D20BF9BB61'
    'UserLibs/UniverseLib.ML.IL2CPP.Interop.dll'='54DE6F139F99B4E0F88CFF14FD265B59A0ECE2B99A2D8530D3F7C63E16F3A883'
}
foreach ($rel in $payloadFiles.Keys) {
    Copy-Pinned (Join-Path $BinaryRoot $rel) ('payload/' + [IO.Path]::GetFileName($rel)) $payloadFiles[$rel]
}
if (!$DownloadReader) {
    Copy-Pinned "$DownloadCache/Cpp2IL-upstream-win-x64.zip" 'payload/Cpp2IL-upstream-win-x64.zip' 'C7568016465827312C20979B6B004EAED8742CE14EA0E03878A4DEEA66B9F1EA'
}
Copy-Pinned "$DownloadCache/upstream-plugin.nupkg" 'payload/upstream-plugin.nupkg' 'F059DFE7BA308E1EC99D82E2D93252CADA95CF0B2ACAACE3C0FCECF83656E000'
Copy-Pinned "$PSScriptRoot/patches/il2cppinterop-unity-6000.6.patch" 'Compatibility/patches/il2cppinterop-unity-6000.6.patch' '870E55E7090465EFD95CEEEC6326CEA9FE1C090B8FEFB11CD97537D438EAAB0B'
foreach ($name in @('Start RUMBLE Test.cmd','Start-RumbleTest.ps1','SOURCES.md','README.md')) { Copy-Item -LiteralPath "$PSScriptRoot/TestKit/$name" -Destination $kit }
foreach ($name in @('Build-RumbleLibraries.ps1','New-Rumble06Profile.ps1','Install-Rumble06Profile.ps1','RumbleBindingCache.ps1')) { Copy-Item -LiteralPath "$PSScriptRoot/$name" -Destination "$kit/Compatibility" }
foreach ($name in @('respect-native-enums.patch','unity-6000.6-scene-roots.patch')) { Copy-Item -LiteralPath "$PSScriptRoot/patches/$name" -Destination "$kit/Compatibility/patches" }
foreach ($name in @('ThirdPartyChanges.md','Installation.md','AutomaticBindings.md')) { Copy-Item -LiteralPath "$PSScriptRoot/../docs/$name" -Destination "$kit/docs" }
[void][IO.Directory]::CreateDirectory("$kit/docs/evidence")
Copy-Item -LiteralPath "$PSScriptRoot/../docs/evidence/automatic-bindings-26953873.json" -Destination "$kit/docs/evidence"

Write-SourceArchive $InteropSource '81a6f78c8b653e0da4a3420ac4cd00819e8b6292' 'Il2CppInterop-patched' @(
    'Il2CppInterop.Common','Il2CppInterop.Runtime','Il2CppInterop.HarmonySupport','Directory.Build.props','global.json','logo','README.md','LICENSE'
) @('Il2CppInterop.Runtime/Runtime/VersionSpecific/Assembly/Assembly_108_0.cs','Il2CppInterop.Runtime/Runtime/VersionSpecific/Class/Class_108_0.cs')
Write-SourceArchive $UniverseSource '9c422939d5863c3b52113dc917c6dc15b63fde40' 'UniverseLib-Rumble-patched' @('src','build.ps1','LICENSE','README.md')
foreach ($license in @(@($InteropSource,'Il2CppInterop-LGPL-3.0.txt'),@($UniverseSource,'UniverseLib-LGPL-2.1.txt'),@($Cpp2ILSource,'Cpp2IL-MIT.txt'))) {
    Copy-Item -LiteralPath (Join-Path $license[0] 'LICENSE') -Destination (Join-Path "$kit/licenses" $license[1])
}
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
