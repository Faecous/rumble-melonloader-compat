#requires -Version 5.1
[CmdletBinding()]
param(
    [string]$GameRoot = 'F:/Steam/steamapps/common/RUMBLE',
    [Parameter(Mandatory)][string]$OutputDirectory,
    [string]$DownloadCache = (Join-Path $env:LOCALAPPDATA 'RumbleModding/Downloads'),
    [switch]$BuildReaderFromSource,
    [string]$BinaryPayload
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
Add-Type -AssemblyName System.IO.Compression.FileSystem
if ($BinaryPayload) { $BinaryPayload = (Resolve-Path -LiteralPath $BinaryPayload).Path }
$GameRoot = (Resolve-Path -LiteralPath $GameRoot).Path
$OutputDirectory = [IO.Path]::GetFullPath($OutputDirectory)
if ((Test-Path -LiteralPath $OutputDirectory) -or $OutputDirectory.StartsWith($GameRoot + '\',[StringComparison]::OrdinalIgnoreCase)) {
    throw 'Choose a new output directory outside the installed game.'
}
$engine = (Get-Item -LiteralPath (Join-Path $GameRoot 'UnityPlayer.dll')).VersionInfo.ProductVersion
if ($engine -notmatch '^6000\.6\.6f1\b') { throw "This profile targets Unity 6000.6.6f1. Found $engine" }
$meta = [IO.BinaryReader]::new([IO.File]::OpenRead((Join-Path $GameRoot 'RUMBLE_Data/il2cpp_data/Metadata/global-metadata.dat')))
try { if ($meta.ReadUInt32().ToString('X8') -ne 'FAB11BAF' -or $meta.ReadInt32() -ne 108) { throw 'Expected metadata format 108.' } } finally { $meta.Dispose() }
$sourceLoader = Join-Path $GameRoot 'MelonLoader'
if ((Get-Item -LiteralPath "$sourceLoader/net6/MelonLoader.dll").VersionInfo.FileVersion -ne '0.7.3.0') { throw 'This profile targets MelonLoader 0.7.3.' }
$genRel = 'Dependencies/Il2CppAssemblyGenerator'
if ($BinaryPayload) {
    # MelonLoader 0.7.3 selects packages by these release tags. The supplied reader identifies its own dev build.
    $config = @('[Il2CppAssemblyGenerator]','GameAssemblyHash = ""','DeobfuscationRegex = ""','UnityVersion = ""',
        'DumperVersion = "2022.1.0-pre-release.21"','DumperSCRSVersion = "2022.1.0-pre-release.21"','OldFiles = []')
} else {
    $config = Get-Content -LiteralPath (Join-Path $sourceLoader "$genRel/Config.cfg")
}
$profileDir = Join-Path $OutputDirectory 'profile'
$work = Join-Path $OutputDirectory 'build'
$loader = Join-Path $profileDir 'MelonLoader'
$generator = Join-Path $loader $genRel
$cpp = Join-Path $generator 'Cpp2IL'
$bindings = Join-Path $loader 'Il2CppAssemblies'
$unity = Join-Path $generator 'UnityDependencies'
$patches = Join-Path $PSScriptRoot 'patches'
$DownloadCache = [IO.Path]::GetFullPath($DownloadCache)
foreach ($dir in @($work,$loader,$generator,$bindings,$unity,$cpp,"$cpp/Plugins",$DownloadCache,
        "$profileDir/Mods","$profileDir/UserLibs","$profileDir/UserData","$profileDir/Plugins")) { [void][IO.Directory]::CreateDirectory($dir) }

function Get-PinnedFile([string]$Name,[string]$Uri,[string]$Hash) {
    $path = Join-Path $DownloadCache $Name
    if ($BinaryPayload -and (Test-Path -LiteralPath (Join-Path $BinaryPayload $Name))) { $path = Join-Path $BinaryPayload $Name }
    if (!(Test-Path -LiteralPath $path)) {
        $temp = "$path.$([guid]::NewGuid()).download"
        try {
            Invoke-WebRequest -UseBasicParsing -Uri $Uri -OutFile $temp -TimeoutSec 180
            if ((Get-FileHash -LiteralPath $temp).Hash -ne $Hash) { throw "Download digest differs for $Name" }
            try { [IO.File]::Move($temp,$path) } catch [IO.IOException] { if (![IO.File]::Exists($path)) { throw } }
        } finally { if ([IO.File]::Exists($temp)) { [IO.File]::Delete($temp) } }
    }
    if ((Get-FileHash -LiteralPath $path).Hash -ne $Hash) { throw "Cache digest differs for $Name" }
    return $path
}

function Invoke-Logged([string]$Label,[string]$File,[string[]]$Arguments) {
    Write-Host $Label
    $log = Join-Path $work "$Label.log"
    & $File @Arguments *> $log
    if ($LASTEXITCODE) { throw "$Label failed. See $log" }
}

function Get-Source([string]$Name,[string]$Url,[string]$Commit) {
    $dir = Join-Path $work $Name
    Invoke-Logged "$Name-init" git @('init','--quiet',$dir)
    Invoke-Logged "$Name-fetch" git @('-C',$dir,'fetch','--quiet','--depth','1',$Url,$Commit)
    Invoke-Logged "$Name-checkout" git @('-C',$dir,'checkout','--quiet','--detach','FETCH_HEAD')
    if ((& git -C $dir rev-parse HEAD) -ne $Commit) { throw "Unexpected $Name revision" }
    return $dir
}

function Copy-Required([string]$From,[string]$To) {
    [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($To))
    [IO.File]::Copy($From,$To,$true)
}

$native = Join-Path $GameRoot 'GameAssembly.dll'
$nativeHash = (Get-FileHash -Algorithm SHA512 -LiteralPath $native).Hash
Write-Host 'Preparing the isolated loader and diagnostic mods'
foreach ($name in @('net6','net35','net472','Documentation')) {
    if (Test-Path -LiteralPath "$sourceLoader/$name") { Copy-Item -LiteralPath "$sourceLoader/$name" -Destination $loader -Recurse }
}
foreach ($part in Get-ChildItem -LiteralPath "$sourceLoader/Dependencies") {
    if ($part.Name -ne 'Il2CppAssemblyGenerator') { Copy-Item -LiteralPath $part.FullName -Destination "$loader/Dependencies" -Recurse }
}
foreach ($file in Get-ChildItem -LiteralPath "$sourceLoader/$genRel" -File) { Copy-Required $file.FullName "$generator/$($file.Name)" }
if (Test-Path -LiteralPath "$sourceLoader/$genRel/Il2CppInterop") { Copy-Item -LiteralPath "$sourceLoader/$genRel/Il2CppInterop" -Destination $generator -Recurse }
$modHashes = @{}
foreach ($name in @('RumbleProbe.dll','UnityExplorer.ML.IL2CPP.CoreCLR.dll')) {
    if ($BinaryPayload -and !(Test-Path -LiteralPath "$GameRoot/Mods/$name")) { continue }
    Copy-Required "$GameRoot/Mods/$name" "$profileDir/Mods/$name"
    $modHashes[$name] = (Get-FileHash -LiteralPath "$profileDir/Mods/$name").Hash
}
if (!$BinaryPayload -and (Test-Path -LiteralPath "$GameRoot/UserData/Loader.cfg")) { Copy-Required "$GameRoot/UserData/Loader.cfg" "$profileDir/UserData/Loader.cfg" }

$pluginVersion = '2022.1.0-development.1743'
$pkg = 'samboy063.cpp2il.plugin.strippedcoderegsupport'
$pluginZip = Get-PinnedFile 'upstream-plugin.nupkg' "https://nuget.samboy.dev/v3/package/$pkg/$pluginVersion/$pkg.$pluginVersion.nupkg" 'F059DFE7BA308E1EC99D82E2D93252CADA95CF0B2ACAACE3C0FCECF83656E000'
$unityZip = Get-PinnedFile 'unity-6000.6.6-managed.zip' 'https://github.com/LavaGang/MelonLoader.UnityDependencies/releases/download/6000.6.6/Managed.zip' '5B088D32314CE08307E47CD2159D7AA4E9CA91EF03E54DEA8BDBD68E11139E23'
[IO.Compression.ZipFile]::ExtractToDirectory($unityZip,$unity)
[IO.Compression.ZipFile]::ExtractToDirectory($pluginZip,"$work/plugin")
Copy-Required "$work/plugin/lib/net10.0/Cpp2IL.Plugin.StrippedCodeRegSupport.dll" "$cpp/Plugins/Cpp2IL.Plugin.StrippedCodeRegSupport.dll"
if ($BuildReaderFromSource) {
    $readerSource = Get-Source 'Cpp2IL-source' 'https://github.com/SamboyCoding/Cpp2IL.git' 'b5ad444b82267cb1e4b88b8b373c008105bdea52'
    Invoke-Logged 'publish-reader' dotnet @('publish',"$readerSource/Cpp2IL/Cpp2IL.csproj",'-c','Release','-f','net10.0','-r','win-x64','--self-contained','true','-p:PublishSingleFile=true','-p:VersionSuffix=development.1743','-o',"$work/reader")
    Copy-Required "$work/reader/Cpp2IL.exe" "$cpp/Cpp2IL.exe"
} else {
    $readerZip = Get-PinnedFile 'Cpp2IL-upstream-win-x64.zip' 'https://nightly.link/SamboyCoding/Cpp2IL/actions/runs/34694167702/Cpp2IL-net9-win-x64.zip' 'C7568016465827312C20979B6B004EAED8742CE14EA0E03878A4DEEA66B9F1EA'
    [IO.Compression.ZipFile]::ExtractToDirectory($readerZip,$cpp)
}

Write-Host 'Reading metadata 108 from the installed RUMBLE build'
Push-Location -LiteralPath $cpp
try {
    '' | & "$cpp/Cpp2IL.exe" --game-path $GameRoot --exe-name RUMBLE --output-as dummydll --use-processor attributeanalyzer attributeinjector *> "$work/reader.log"
    if ($LASTEXITCODE -or !(Select-String -LiteralPath "$work/reader.log" -Quiet -SimpleMatch 'Using actual IL2CPP Metadata version 108')) { throw "Reader failed. See $work/reader.log" }
} finally { Pop-Location }
$cliZip = Get-PinnedFile 'il2cppinterop.cli.1.5.3.nupkg' 'https://api.nuget.org/v3-flatcontainer/il2cppinterop.cli/1.5.3/il2cppinterop.cli.1.5.3.nupkg' '12250D07A03BF4FEF0B0C83681E4D347454B65D3A38C86EEABFA054B6B42E810'
[IO.Compression.ZipFile]::ExtractToDirectory($cliZip,"$work/cli")
$cli = "$work/cli/tools/net6.0/any"
$dotnetHost = Join-Path $env:ProgramW6432 'dotnet/dotnet.exe'
if (!(Test-Path -LiteralPath $dotnetHost)) { $dotnetHost = (Get-Command dotnet.exe -CommandType Application | Select-Object -First 1).Source }
Invoke-Logged 'generate-bindings' $dotnetHost @("$cli/Il2CppInterop.CLI.dll",'generate','--input',"$cpp/cpp2il_out",'--output',$bindings,'--unity',$unity,'--game-assembly',$native,'--obf-regex','[A-Z]{11}','--dont-add-prefix-to','UnityEngine','--dont-add-prefix-to','Unity.')
foreach ($name in @('Il2CppRUMBLE.Runtime.dll','Il2Cppmscorlib.dll','UnityEngine.CoreModule.dll','MethodAddressToToken.db','MethodXrefScanCache.db')) {
    if (!(Test-Path -LiteralPath "$bindings/$name" -PathType Leaf)) { throw "Missing generated output $name" }
}

Copy-Required "$cli/Il2CppInterop.Generator.dll" "$loader/net6/Il2CppInterop.Generator.dll"
if ($BinaryPayload) {
    $binaries = [ordered]@{
        'Il2CppInterop.Common.dll'='CD9F943EC991747BC8812833A636038B22A5EAA23CBA7EACDE289F1DD0947595'
        'Il2CppInterop.HarmonySupport.dll'='3C772306CB7B016B97D0D2EB574127B3848EF7A395B275B91587AA841BA59EA3'
        'Il2CppInterop.Runtime.dll'='8C88E739A5DA428A70DB3C33EF025B783C29C141DECA55A0BEB17B37AD8874C8'
        'UniverseLib.ML.IL2CPP.Interop.dll'='C24789A9B086E44BF1115BEEFDF05265F488E129D4A0438D1E597DB6DF240C89'
    }
    foreach ($name in $binaries.Keys) {
        $file = Join-Path $BinaryPayload $name
        if ((Get-FileHash -LiteralPath $file).Hash -ne $binaries[$name]) { throw "Tested binary digest differs for $name" }
        $target = if ($name -like 'UniverseLib.*') { "$profileDir/UserLibs/$name" } else { "$loader/net6/$name" }
        Copy-Required $file $target
    }
    $terraZip = Get-PinnedFile 'terrafx.interop.windows.10.0.22621.2.nupkg' 'https://api.nuget.org/v3-flatcontainer/terrafx.interop.windows/10.0.22621.2/terrafx.interop.windows.10.0.22621.2.nupkg' '34BD80810E9EA4728830D0565C9603AC62912C97F4401B9CA6945233974CFE9B'
    $zip = [IO.Compression.ZipFile]::OpenRead($terraZip)
    try { [IO.Compression.ZipFileExtensions]::ExtractToFile($zip.GetEntry('lib/net6.0/TerraFX.Interop.Windows.dll'),"$loader/net6/TerraFX.Interop.Windows.dll",$true) } finally { $zip.Dispose() }
} else {
    $community = Get-PinnedFile 'community-6000.6.patch' 'https://raw.githubusercontent.com/itsRevela/Moon-Sweeper-Mahjong/9693fee5b8c58880b312c48882c21469580a3ea2/patches/il2cppinterop-unity-6000.6.patch' '870E55E7090465EFD95CEEEC6326CEA9FE1C090B8FEFB11CD97537D438EAAB0B'
    $interop = Get-Source 'Il2CppInterop' 'https://github.com/BepInEx/Il2CppInterop.git' '81a6f78c8b653e0da4a3420ac4cd00819e8b6292'
    Invoke-Logged 'apply-community-layouts' git @('-C',$interop,'apply',$community)
    Invoke-Logged 'apply-enum-opt-out' git @('-C',$interop,'apply',"$patches/respect-native-enums.patch")
    Invoke-Logged 'build-interop-runtime' dotnet @('build',"$interop/Il2CppInterop.HarmonySupport/Il2CppInterop.HarmonySupport.csproj",'-c','Release','-p:VersionPrefix=1.5.3','-p:VersionSuffix=rumble108.2')
    foreach ($name in @('Il2CppInterop.Common.dll','Il2CppInterop.HarmonySupport.dll','Il2CppInterop.Runtime.dll')) {
        Copy-Required "$interop/bin/Il2CppInterop.HarmonySupport/net6.0/$name" "$loader/net6/$name"
    }
    $assets = Get-Content -Raw -LiteralPath "$interop/Il2CppInterop.Runtime/obj/project.assets.json" | ConvertFrom-Json
    $terra = @($assets.packageFolders.PSObject.Properties.Name | ForEach-Object { Join-Path $_ 'terrafx.interop.windows/10.0.22621.2/lib/net6.0/TerraFX.Interop.Windows.dll' } | Where-Object { [IO.File]::Exists($_) })[0]
    if (!$terra) { throw 'TerraFX.Interop.Windows 10.0.22621.2 was missing after restore.' }
    Copy-Required $terra "$loader/net6/TerraFX.Interop.Windows.dll"
    $universe = Get-Source 'UniverseLib' 'https://github.com/blankochan/UniverseLib-Rumble.git' '9c422939d5863c3b52113dc917c6dc15b63fde40'
    Invoke-Logged 'apply-public-scene-api' git @('-C',$universe,'apply',"$patches/unity-6000.6-scene-roots.patch")
    Invoke-Logged 'build-universelib' dotnet @('build',"$universe/src/UniverseLib.csproj",'-c','Release_IL2CPP_Interop_ML')
    Copy-Required "$universe/Release/UniverseLib.Il2Cpp.Interop/UniverseLib.ML.IL2CPP.Interop.dll" "$profileDir/UserLibs/UniverseLib.ML.IL2CPP.Interop.dll"
}

$runtimeconfig = "$loader/net6/MelonLoader.runtimeconfig.json"
$options = Get-Content -Raw -LiteralPath $runtimeconfig | ConvertFrom-Json
$options.runtimeOptions.configProperties | Add-Member -MemberType NoteProperty -Name 'Il2CppInterop.DisableEnumInjection' -Value $true -Force
[IO.File]::WriteAllText($runtimeconfig,($options | ConvertTo-Json -Depth 20))
$outputs = @(Get-ChildItem -LiteralPath $bindings -File | Sort-Object Name | ForEach-Object Name)
$settings = [ordered]@{GameAssemblyHash='"' + $nativeHash + '"'; UnityVersion='"6000.6.6"'; DeobfuscationRegex='"[A-Z]{11}"'; OldFiles='[ ' + (($outputs | ForEach-Object { '"' + $_ + '"' }) -join ', ') + ' ]'}
foreach ($key in $settings.Keys) {
    if (@($config -match "^$key\s*=").Count -ne 1) { throw "Missing or ambiguous existing generator key $key" }
    $config = @($config | ForEach-Object { if ($_ -match "^$key\s*=") { "$key = $($settings[$key])" } else { $_ } })
}
if ((Get-FileHash -Algorithm SHA512 -LiteralPath $native).Hash -ne $nativeHash) { throw 'GameAssembly.dll changed during generation. Discard this build.' }
[IO.File]::WriteAllLines("$generator/Config.cfg",[string[]]$config)
[ordered]@{unity=$engine; metadata=108; gameAssemblySHA512=$nativeHash; readerSHA256=(Get-FileHash -LiteralPath "$cpp/Cpp2IL.exe").Hash
    runtimeDumpSHA256=(Get-FileHash -LiteralPath "$cpp/cpp2il_out/RUMBLE.Runtime.dll").Hash; generatedFiles=$outputs.Count
    probeSHA256=$modHashes['RumbleProbe.dll']; explorerSHA256=$modHashes['UnityExplorer.ML.IL2CPP.CoreCLR.dll']
} | ConvertTo-Json | Set-Content -LiteralPath "$profileDir/generation.json" -Encoding utf8
Write-Output "Prepared $($outputs.Count) binding files. Profile: $profileDir"
