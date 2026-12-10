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
if ((Get-FileHash -LiteralPath $LoaderSkipper).Hash -ne '90E7562FFC3CB2FF33F173E4D9824D9B86CDCE642E7B557ABB21602CE096209C') {
    throw 'Pass the official LoaderSkipper 3.2.0 DLL to exercise the previously guarded build.'
}
Invoke-Dotnet build "$project/RumbleStartupCompatibility.csproj" -c Release "-p:GameRoot=$GameRoot" "-p:Bindings=$Bindings" --nologo
Invoke-Dotnet build "$PSScriptRoot/Install/Install.csproj" -c Release --nologo
$helper = "$project/bin/Release/net6.0/RumbleStartupCompatibility.dll"
$check = "$PSScriptRoot/Install/bin/Release/net6.0/Install.dll"
# Only the released 5.4.2 and 5.4.4 DLLs need the legacy Gym object lookups.
$legacyRmapi = @(
    'B063CA27D49B4E08DC2BD37AC0CF10C9E59682D0CCDE762190B5E3BDFA629F2E',
    '3B3BC8805A234E9502F4F02B5C12856BD72E3D4C6E7D80CB3429EDEA40201101'
)
$rmapiHash = (Get-FileHash -LiteralPath $Rmapi -Algorithm SHA256).Hash
$expectedHooks = if ($legacyRmapi -contains $rmapiHash) { 14 }
    elseif ($rmapiHash -eq '2970B7B454B1EA8AC7AB2F3B83397B4ADB58B27C5F4BBC96C481FFAE9CE7EAB2') { 1 }
    else { 0 }
Invoke-Dotnet $check $helper $loader $Bindings '-' '-' 0
Invoke-Dotnet $check $helper $loader $Bindings $Rmapi '-' $expectedHooks
Invoke-Dotnet $check $helper $loader $Bindings '-' $LoaderSkipper 0
Invoke-Dotnet $check $helper $loader $Bindings $Rmapi $LoaderSkipper $expectedHooks

# One appended byte preserves the module ID and IL while changing the assembly file hash.
$scratch = New-Item -ItemType Directory -Path (Join-Path ([IO.Path]::GetTempPath()) ([Guid]::NewGuid().ToString('N')))
$altered = Join-Path $scratch.FullName 'RumbleModdingAPI.dll'
try {
    Copy-Item -LiteralPath $Rmapi -Destination $altered
    $file = [IO.File]::Open($altered, [IO.FileMode]::Append)
    try { $file.WriteByte(0) } finally { $file.Dispose() }
    Invoke-Dotnet $check $helper $loader $Bindings $altered $LoaderSkipper 0
} finally {
    if (Test-Path -LiteralPath $altered) { Remove-Item -LiteralPath $altered }
    Remove-Item -LiteralPath $scratch.FullName
}
