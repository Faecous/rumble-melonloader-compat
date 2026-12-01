#requires -Version 5.1
[CmdletBinding()]
param([Parameter(Mandatory)][string]$OutputDirectory)

$ErrorActionPreference = 'Stop'
$out = [IO.Path]::GetFullPath($OutputDirectory)
if (Test-Path -LiteralPath $out) { throw 'Choose a new build directory.' }
$logs = Join-Path $out 'logs'
$profile = Join-Path $out 'profile'
$net6 = Join-Path $profile 'MelonLoader/net6'
$libs = Join-Path $profile 'UserLibs'
foreach ($directory in @($logs,$net6,$libs)) { [void][IO.Directory]::CreateDirectory($directory) }
$patches = Join-Path $PSScriptRoot 'patches'

function Run([string]$Label,[string]$File,[string[]]$Arguments) {
    Write-Host $Label
    $log = Join-Path $logs "$Label.log"
    & $File @Arguments *> $log
    if ($LASTEXITCODE) { throw "$Label failed. See $log" }
}

function Get-PinnedTree([string]$Name,[string]$Url,[string]$Revision) {
    $tree = Join-Path $out $Name
    Run "$Name-init" git @('init','--quiet',$tree)
    Run "$Name-fetch" git @('-C',$tree,'fetch','--quiet','--depth','1',$Url,$Revision)
    Run "$Name-checkout" git @('-C',$tree,'checkout','--quiet','--detach','FETCH_HEAD')
    if ((& git -C $tree rev-parse HEAD) -ne $Revision) { throw "Unexpected $Name revision" }
    return $tree
}

$community = Join-Path $patches 'il2cppinterop-unity-6000.6.patch'
if ((Get-FileHash -LiteralPath $community).Hash -ne '870E55E7090465EFD95CEEEC6326CEA9FE1C090B8FEFB11CD97537D438EAAB0B') { throw 'The community patch differs from its pinned upstream file.' }
$interop = Get-PinnedTree 'Il2CppInterop' 'https://github.com/BepInEx/Il2CppInterop.git' '81a6f78c8b653e0da4a3420ac4cd00819e8b6292'
Run 'apply-community-layouts' git @('-C',$interop,'apply',$community)
Run 'apply-enum-opt-out' git @('-C',$interop,'apply',"$patches/respect-native-enums.patch")
Run 'validate-injected-signatures' git @('-C',$interop,'apply',"$patches/validate-injected-signatures.patch")
Run 'inject-type-names' git @('-C',$interop,'apply',"$patches/injected-type-names.patch")
Run 'live-generic-method-context' git @('-C',$interop,'apply',"$patches/live-generic-method-context.patch")
Run 'build-interop' dotnet @('build',"$interop/Il2CppInterop.HarmonySupport/Il2CppInterop.HarmonySupport.csproj",'-c','Release',
    '-p:VersionPrefix=1.5.3','-p:VersionSuffix=rumble108.2','-p:Deterministic=true','-p:DebugType=embedded',"-p:PathMap=$interop=/_/Il2CppInterop")
foreach ($name in @('Il2CppInterop.Common.dll','Il2CppInterop.Runtime.dll','Il2CppInterop.HarmonySupport.dll')) {
    [IO.File]::Copy("$interop/bin/Il2CppInterop.HarmonySupport/net6.0/$name","$net6/$name")
}
$assets = Get-Content -Raw -LiteralPath "$interop/Il2CppInterop.Runtime/obj/project.assets.json" | ConvertFrom-Json
$terra = @($assets.packageFolders.PSObject.Properties.Name | ForEach-Object { Join-Path $_ 'terrafx.interop.windows/10.0.22621.2/lib/net6.0/TerraFX.Interop.Windows.dll' } | Where-Object { [IO.File]::Exists($_) })[0]
if (!$terra) { throw 'Missing TerraFX.Interop.Windows after NuGet restore.' }
[IO.File]::Copy($terra,"$net6/TerraFX.Interop.Windows.dll")

$universe = Get-PinnedTree 'UniverseLib' 'https://github.com/blankochan/UniverseLib-Rumble.git' '9c422939d5863c3b52113dc917c6dc15b63fde40'
Run 'apply-public-scene-api' git @('-C',$universe,'apply',"$patches/unity-6000.6-scene-roots.patch")
Run 'build-universelib' dotnet @('build',"$universe/src/UniverseLib.csproj",'-c','Release_IL2CPP_Interop_ML',
    '-p:Deterministic=true','-p:DebugType=embedded',"-p:PathMap=$universe=/_/UniverseLib")
[IO.File]::Copy("$universe/Release/UniverseLib.Il2Cpp.Interop/UniverseLib.ML.IL2CPP.Interop.dll","$libs/UniverseLib.ML.IL2CPP.Interop.dll")
Write-Output "Built the managed libraries in $profile"
