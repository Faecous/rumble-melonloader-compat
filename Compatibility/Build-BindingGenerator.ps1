#requires -Version 5.1
param(
    [Parameter(Mandatory)]
    [string]$OutputDirectory,
    [string]$Patch = (Join-Path $PSScriptRoot 'patches/binding-generator.patch')
)
$ErrorActionPreference = 'Stop'
$revision = 'dbda1cb353b0f4253345dc45136d170b9e50a5a0'
$digest = 'EF86AAB3D70C42C9F81F5A22B09D8165622CA686D82855BEC7FB4221335AE679'
$patchFile = (Resolve-Path -LiteralPath $Patch).Path
$path = [IO.Path]::GetFullPath($OutputDirectory)
$checkout = Join-Path $path 'source'
if (Test-Path -LiteralPath $path) { throw "Choose a new build directory. Already exists at $path" }
[void][IO.Directory]::CreateDirectory($path)
Push-Location -LiteralPath $path
try {
    $sdk = & dotnet --version
    if ($LASTEXITCODE -or $sdk -ne '9.0.318') { throw "Reproducing the published hash requires SDK 9.0.318. Selected SDK is $sdk." }
    & git clone -c core.autocrlf=false --quiet --depth 1 --branch v1.5.3 https://github.com/BepInEx/Il2CppInterop.git $checkout
    if ($LASTEXITCODE) { throw 'Source checkout failed.' }
    $head = & git -C $checkout rev-parse HEAD
    if ($LASTEXITCODE -or $head -ne $revision) { throw "Expected source revision $revision, got $head" }
    & git -C $checkout apply --check $patchFile
    if ($LASTEXITCODE) { throw 'Patch preflight failed.' }
    & git -C $checkout apply $patchFile
    if ($LASTEXITCODE) { throw 'Patch application failed.' }
    & dotnet build "$checkout/Il2CppInterop.Generator/Il2CppInterop.Generator.csproj" -c Release -f netstandard2.1 -p:GeneratePackageOnBuild=false -p:NuGetAudit=false -p:ContinuousIntegrationBuild=true
    if ($LASTEXITCODE) { throw 'Generator build failed.' }
    $artifact = "$checkout/bin/Il2CppInterop.Generator/netstandard2.1/Il2CppInterop.Generator.dll"
    $actual = (Get-FileHash -LiteralPath $artifact -Algorithm SHA256).Hash
    if ($actual -ne $digest) { throw "Generator SHA256 differs from release. Got $actual" }
    Write-Output $artifact
} finally {
    Pop-Location
}
