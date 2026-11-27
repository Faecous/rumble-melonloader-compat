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

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
Add-Type -AssemblyName System.IO.Compression.FileSystem
. (Join-Path $PSScriptRoot 'RumbleBindingCache.ps1')
if ($BinaryPayload) { $BinaryPayload = (Resolve-Path -LiteralPath $BinaryPayload).Path }
$GameRoot = (Resolve-Path -LiteralPath $GameRoot).Path
$OutputDirectory = [IO.Path]::GetFullPath($OutputDirectory)
if ((Test-Path -LiteralPath $OutputDirectory) -or $OutputDirectory.StartsWith($GameRoot + '\',[StringComparison]::OrdinalIgnoreCase)) {
    throw 'Choose a new output directory outside the installed game.'
}
$inputs = Get-RumbleGameInput $GameRoot
$sourceLoader = Join-Path $GameRoot 'MelonLoader'
if ((Get-Item -LiteralPath "$sourceLoader/net6/MelonLoader.dll").VersionInfo.FileVersion -ne '0.7.3.0') { throw 'Install MelonLoader 0.7.3 to use this patch.' }
$genRel = 'Dependencies/Il2CppAssemblyGenerator'
if ($BinaryPayload) {
    # MelonLoader 0.7.3 selects packages by these release tags. The supplied reader identifies its own dev build.
    $config = @('[Il2CppAssemblyGenerator]','GameAssemblyHash = ""','DeobfuscationRegex = ""','UnityVersion = ""',
        'DumperVersion = "2022.1.0-pre-release.21"','DumperSCRSVersion = "2022.1.0-pre-release.21"','OldFiles = []')
} else {
    $config = Get-Content -LiteralPath (Join-Path $sourceLoader "$genRel/Config.cfg")
}
$prepared = Join-Path $OutputDirectory 'prepared'
$work = Join-Path $OutputDirectory 'build'
$loader = Join-Path $prepared 'MelonLoader'
$generator = Join-Path $loader $genRel
$cpp = Join-Path $generator 'Cpp2IL'
$bindings = Join-Path $loader 'Il2CppAssemblies'
$unity = Join-Path $generator 'UnityDependencies'
$DownloadCache = [IO.Path]::GetFullPath($DownloadCache)
foreach ($dir in @($work,$loader,$generator,$bindings,$unity,$cpp,"$cpp/Plugins",$DownloadCache)) { [void][IO.Directory]::CreateDirectory($dir) }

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
    $log = Join-Path $work "$Label.log"
    Write-Verbose "Running $Label. Full output goes to $log"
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
$nativeHash = $inputs.NativeHash
Write-Host '[1/3] Preparing MelonLoader and checking its dependencies.'
Copy-Required "$sourceLoader/net6/MelonLoader.runtimeconfig.json" "$loader/net6/MelonLoader.runtimeconfig.json"
$explorer = 'UnityExplorer.ML.IL2CPP.CoreCLR.dll'
$explorerHash = $null
if (Test-Path -LiteralPath "$GameRoot/Mods/$explorer") {
    Copy-Required "$GameRoot/Mods/$explorer" "$prepared/Mods/$explorer"
    $explorerHash = (Get-FileHash -LiteralPath "$prepared/Mods/$explorer").Hash
    if ($BinaryPayload -and $explorerHash -in @('C0B7A143999446A8B35CA55388E0CC547150B3AA5721C15CE652886ACB6E2A0E','B8B7FC62C30016435D586C027F5A0CA6BA592472C796B0048F6969477A2BD823', '900474FEF3A032210BB8C79E175818F240E75B8FB89FC73E51C7B699676AA916')) {
        $supplied = Join-Path $BinaryPayload $explorer
        $explorerHash = (Get-FileHash -LiteralPath $supplied).Hash
        if ($explorerHash -ne '900474FEF3A032210BB8C79E175818F240E75B8FB89FC73E51C7B699676AA916') { throw 'The Explorer repair differs from the release hash.' }
        Copy-Required $supplied "$prepared/Mods/$explorer"
    }
}
$supportedExplorer = $explorerHash -in @(
    'C0B7A143999446A8B35CA55388E0CC547150B3AA5721C15CE652886ACB6E2A0E',
    'B8B7FC62C30016435D586C027F5A0CA6BA592472C796B0048F6969477A2BD823', '900474FEF3A032210BB8C79E175818F240E75B8FB89FC73E51C7B699676AA916')
$useUniverseLib = $IncludeUniverseLib -or $supportedExplorer
$installedUniverse = Join-Path $GameRoot 'UserLibs/UniverseLib.ML.IL2CPP.Interop.dll'
if (!$IncludeUniverseLib -and $explorerHash -and [IO.File]::Exists($installedUniverse)) {
    $installedHash = (Get-FileHash -LiteralPath $installedUniverse).Hash
    if (!$supportedExplorer -or $installedHash -notin @(
        '039DEBED2E60EF308D47F36FAF88C37AE0D03AC8176A7FA5E6711D1B72CC59F2',
        '54DE6F139F99B4E0F88CFF14FD265B59A0ECE2B99A2D8530D3F7C63E16F3A883', 'C7020555807FE90A4CD14262F32278E3B3559319632564AEC9486D2721372306')) {
        Copy-Required $installedUniverse "$prepared/UserLibs/UniverseLib.ML.IL2CPP.Interop.dll"
        $useUniverseLib = $false
    }
}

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

Write-Host '[2/3] Reading the installed game files (IL2CPP metadata 108).'
Push-Location -LiteralPath $cpp
try {
    '' | & "$cpp/Cpp2IL.exe" --game-path $GameRoot --exe-name RUMBLE --output-as dummydll --use-processor attributeanalyzer attributeinjector *> "$work/reader.log"
    if ($LASTEXITCODE -or !(Select-String -LiteralPath "$work/reader.log" -Quiet -SimpleMatch 'Using actual IL2CPP Metadata version 108')) { throw "Reader failed. See $work/reader.log" }
} finally { Pop-Location }
$cliZip = Get-PinnedFile 'il2cppinterop.cli.1.5.3.nupkg' 'https://api.nuget.org/v3-flatcontainer/il2cppinterop.cli/1.5.3/il2cppinterop.cli.1.5.3.nupkg' '12250D07A03BF4FEF0B0C83681E4D347454B65D3A38C86EEABFA054B6B42E810'
[IO.Compression.ZipFile]::ExtractToDirectory($cliZip,"$work/cli")
$cli = "$work/cli/tools/net6.0/any"
if ($BinaryPayload) {
    $bindingGenerator = Join-Path $BinaryPayload 'Il2CppInterop.Generator.dll'
    if ((Get-FileHash -LiteralPath $bindingGenerator).Hash -ne 'EF86AAB3D70C42C9F81F5A22B09D8165622CA686D82855BEC7FB4221335AE679') { throw 'The binding generator differs from the release hash.' }
} else {
    $bindingSource = Join-Path $work 'binding-generator'
    & (Join-Path $PSScriptRoot 'Build-BindingGenerator.ps1') -OutputDirectory $bindingSource
    $bindingGenerator = Join-Path $bindingSource 'source/bin/Il2CppInterop.Generator/netstandard2.1/Il2CppInterop.Generator.dll'
}
Copy-Required $bindingGenerator "$cli/Il2CppInterop.Generator.dll"
$dotnetHost = Join-Path $env:ProgramW6432 'dotnet/dotnet.exe'
if (!(Test-Path -LiteralPath $dotnetHost)) { $dotnetHost = (Get-Command dotnet.exe -CommandType Application | Select-Object -First 1).Source }
Write-Host '[3/3] Generating the DLLs that C# mods use to call this version of RUMBLE.'
Invoke-Logged 'generate-bindings' $dotnetHost @("$cli/Il2CppInterop.CLI.dll",'generate','--input',"$cpp/cpp2il_out",'--output',$bindings,'--unity',$unity,'--game-assembly',$native,'--obf-regex','[A-Z]{11}','--dont-add-prefix-to','UnityEngine','--dont-add-prefix-to','Unity.')
foreach ($name in @('Il2CppRUMBLE.Runtime.dll','Il2Cppmscorlib.dll','UnityEngine.CoreModule.dll','MethodAddressToToken.db','MethodXrefScanCache.db')) {
    if (!(Test-Path -LiteralPath "$bindings/$name" -PathType Leaf)) { throw "Missing generated output $name" }
}

Copy-Required "$cli/Il2CppInterop.Generator.dll" "$loader/net6/Il2CppInterop.Generator.dll"
if ($BinaryPayload) {
    $binaries = [ordered]@{
        'Il2CppInterop.Common.dll'='AFCF3F33C51893A870AC6D6C9C99CC89D736301F5B5971C2F5BC7DC2A396149E'
        'Il2CppInterop.HarmonySupport.dll'='F4CDF454EBF299E2B45B02DE86FBC70BE43D1C97791603DD294AA6D20BF9BB61'
        'Il2CppInterop.Runtime.dll'='B3D4BEF6C9F8DDB2544348238636D01418EB84B0713003121F2BDDA428609194'
        'UniverseLib.ML.IL2CPP.Interop.dll'='C7020555807FE90A4CD14262F32278E3B3559319632564AEC9486D2721372306'
    }
    foreach ($name in $binaries.Keys) {
        $file = Join-Path $BinaryPayload $name
        if ((Get-FileHash -LiteralPath $file).Hash -ne $binaries[$name]) { throw "Tested binary digest differs for $name" }
        if ($name -like 'UniverseLib.*' -and !$useUniverseLib) { continue }
        $target = if ($name -like 'UniverseLib.*') { "$prepared/UserLibs/$name" } else { "$loader/net6/$name" }
        Copy-Required $file $target
    }
    $components = Get-RumbleSteamComponents
    foreach ($rel in $components.Keys) {
        $file = Join-Path $BinaryPayload ([IO.Path]::GetFileName($rel))
        if ((Get-FileHash -LiteralPath $file).Hash -ne $components[$rel]) { throw "The loader component differs from the release checksum: $rel" }
        Copy-Required $file (Join-Path $prepared $rel)
    }
    $terraZip = Get-PinnedFile 'terrafx.interop.windows.10.0.22621.2.nupkg' 'https://api.nuget.org/v3-flatcontainer/terrafx.interop.windows/10.0.22621.2/terrafx.interop.windows.10.0.22621.2.nupkg' '34BD80810E9EA4728830D0565C9603AC62912C97F4401B9CA6945233974CFE9B'
    $zip = [IO.Compression.ZipFile]::OpenRead($terraZip)
    try { [IO.Compression.ZipFileExtensions]::ExtractToFile($zip.GetEntry('lib/net6.0/TerraFX.Interop.Windows.dll'),"$loader/net6/TerraFX.Interop.Windows.dll",$true) } finally { $zip.Dispose() }
} else {
    $libraries = Join-Path $work 'managed'
    & (Join-Path $PSScriptRoot 'Build-RumbleLibraries.ps1') -OutputDirectory $libraries
    $steamBuild = Join-Path $work 'steam-generator'
    & (Join-Path $PSScriptRoot 'Build-SteamGenerator.ps1') -OutputDirectory $steamBuild
    Copy-Required "$steamBuild/bin/Il2CppAssemblyGenerator.dll" "$generator/Il2CppAssemblyGenerator.dll"
    Copy-Required "$steamBuild/bin/MelonLoader.dll" "$loader/net6/MelonLoader.dll"
    foreach ($name in @('Il2CppInterop.Common.dll','Il2CppInterop.HarmonySupport.dll','Il2CppInterop.Runtime.dll','TerraFX.Interop.Windows.dll')) {
        Copy-Required "$libraries/profile/MelonLoader/net6/$name" "$loader/net6/$name"
    }
    if ($useUniverseLib) { Copy-Required "$libraries/profile/UserLibs/UniverseLib.ML.IL2CPP.Interop.dll" "$prepared/UserLibs/UniverseLib.ML.IL2CPP.Interop.dll" }
    $support = Join-Path $work 'startup'
    [void][IO.Directory]::CreateDirectory($support)
    Get-ChildItem -LiteralPath "$PSScriptRoot/StartupCompatibility" -File | Copy-Item -Destination $support
    Invoke-Logged 'build-startup-compatibility' $dotnetHost @('build',"$support/RumbleStartupCompatibility.csproj",'-c','Release',"-p:GameRoot=$prepared","-p:Loader=$sourceLoader/net6",'-o',"$support/bin")
    Copy-Required "$support/bin/RumbleStartupCompatibility.dll" "$generator/RumbleStartupCompatibility.dll"
    if ($explorerHash -in @('C0B7A143999446A8B35CA55388E0CC547150B3AA5721C15CE652886ACB6E2A0E','B8B7FC62C30016435D586C027F5A0CA6BA592472C796B0048F6969477A2BD823', '900474FEF3A032210BB8C79E175818F240E75B8FB89FC73E51C7B699676AA916')) {
        $explorerBuild = Join-Path $work 'explorer'
        & (Join-Path $PSScriptRoot 'Build-RumbleExplorer.ps1') -OutputDirectory $explorerBuild -UniverseLib "$libraries/profile/UserLibs/UniverseLib.ML.IL2CPP.Interop.dll"
        Copy-Required "$explorerBuild/source/Release/UnityExplorer.MelonLoader.IL2CPP.CoreCLR/$explorer" "$prepared/Mods/$explorer"
        $explorerHash = (Get-FileHash -LiteralPath "$prepared/Mods/$explorer").Hash
    }
}

$runtimeconfig = "$loader/net6/MelonLoader.runtimeconfig.json"
$options = Get-Content -Raw -LiteralPath $runtimeconfig | ConvertFrom-Json
$options.runtimeOptions.configProperties | Add-Member -MemberType NoteProperty -Name 'Il2CppInterop.DisableEnumInjection' -Value $true -Force
[IO.File]::WriteAllText($runtimeconfig,($options | ConvertTo-Json -Depth 20))
$outputs = @(Get-ChildItem -LiteralPath $bindings -File | Sort-Object Name | ForEach-Object Name)
if (!($config -match '^RumbleMetadataHash\s*=')) { $config += 'RumbleMetadataHash = ""' }
$settings = [ordered]@{GameAssemblyHash='"' + $nativeHash + '"'; RumbleMetadataHash='"' + $inputs.MetadataHash + '"'; UnityVersion='"6000.6.6"'; DeobfuscationRegex='"[A-Z]{11}"'; OldFiles='[ ' + (($outputs | ForEach-Object { '"' + $_ + '"' }) -join ', ') + ' ]'}
foreach ($key in $settings.Keys) {
    if (@($config -match "^$key\s*=").Count -ne 1) { throw "Missing or ambiguous existing generator key $key" }
    $config = @($config | ForEach-Object { if ($_ -match "^$key\s*=") { "$key = $($settings[$key])" } else { $_ } })
}
$after = Get-RumbleGameInput $GameRoot
if ($after.NativeHash -ne $nativeHash -or $after.MetadataHash -ne $inputs.MetadataHash) { throw 'Game files changed during generation. Retry with the updated game.' }
[IO.File]::WriteAllLines("$generator/Config.cfg",[string[]]$config)
[ordered]@{unity=$inputs.Unity; metadata=108; gameAssemblySHA512=$nativeHash; metadataSHA256=$inputs.MetadataHash; readerSHA256=(Get-FileHash -LiteralPath "$cpp/Cpp2IL.exe").Hash
    runtimeDumpSHA256=(Get-FileHash -LiteralPath "$cpp/cpp2il_out/RUMBLE.Runtime.dll").Hash; generatedFiles=$outputs.Count
    explorerSHA256=$explorerHash
} | ConvertTo-Json | Set-Content -LiteralPath "$prepared/generation.json" -Encoding utf8
Write-Output "Prepared $($outputs.Count) binding files."
