param(
    [Parameter(Mandatory)][string]$GameRoot,
    [string]$Bindings = (Join-Path $GameRoot 'MelonLoader/Il2CppAssemblies'),
    [string]$Rmapi = (Join-Path $GameRoot 'Mods/RumbleModdingAPI.dll'),
    [string]$LoaderSkipper = (Join-Path $GameRoot 'Mods/LoaderSkipper.dll')
)
$ErrorActionPreference = 'Stop'
$project = Split-Path -Parent $PSScriptRoot
$loader = Join-Path $GameRoot 'MelonLoader/net6'
function Invoke-Dotnet {
    & dotnet @args
    if ($LASTEXITCODE -ne 0) { throw "dotnet exited with code $LASTEXITCODE" }
}
Invoke-Dotnet build "$project/RumbleStartupCompatibility.csproj" -c Release "-p:GameRoot=$GameRoot" "-p:Bindings=$Bindings" --nologo
Invoke-Dotnet run --project "$PSScriptRoot/Timing/Timing.csproj" -c Release
Invoke-Dotnet build "$PSScriptRoot/Install/Install.csproj" -c Release --nologo
$helper = "$project/bin/Release/net6.0/RumbleStartupCompatibility.dll"
$check = "$PSScriptRoot/Install/bin/Release/net6.0/Install.dll"
Invoke-Dotnet $check $helper $loader $Bindings '-' '-' 0 0
Invoke-Dotnet $check $helper $loader $Bindings $Rmapi '-' 14 0
Invoke-Dotnet $check $helper $loader $Bindings '-' $LoaderSkipper 0 1
Invoke-Dotnet $check $helper $loader $Bindings $Rmapi $LoaderSkipper 14 1

# One appended byte preserves the module ID and IL while changing the assembly file hash.
$scratch = New-Item -ItemType Directory -Path (Join-Path ([IO.Path]::GetTempPath()) ([Guid]::NewGuid().ToString('N')))
$altered = Join-Path $scratch.FullName 'RumbleModdingAPI.dll'
try {
    Copy-Item -LiteralPath $Rmapi -Destination $altered
    $file = [IO.File]::Open($altered, [IO.FileMode]::Append)
    try { $file.WriteByte(0) } finally { $file.Dispose() }
    Invoke-Dotnet $check $helper $loader $Bindings $altered $LoaderSkipper 0 1
} finally {
    if (Test-Path -LiteralPath $altered) { Remove-Item -LiteralPath $altered }
    Remove-Item -LiteralPath $scratch.FullName
}
