#requires -Version 5.1
# Shared by the Steam installer and binding preparation.
function Get-RumbleGameInput([string]$GameRoot) {
    $unity = (Get-Item -LiteralPath (Join-Path $GameRoot 'UnityPlayer.dll')).VersionInfo.ProductVersion
    if ($unity -notmatch '^6000\.6\.6f1\b') { throw "This patch supports Unity 6000.6.6f1. Found $unity." }
    $metadataPath = Join-Path $GameRoot 'RUMBLE_Data/il2cpp_data/Metadata/global-metadata.dat'
    $reader = [IO.BinaryReader]::new([IO.File]::OpenRead($metadataPath))
    try {
        if ($reader.ReadUInt32().ToString('X8') -ne 'FAB11BAF' -or $reader.ReadInt32() -ne 108) { throw 'This patch supports IL2CPP metadata format 108.' }
    } finally { $reader.Dispose() }
    [pscustomobject]@{
        Unity = $unity
        NativeHash = (Get-FileHash -LiteralPath (Join-Path $GameRoot 'GameAssembly.dll') -Algorithm SHA512).Hash
        MetadataHash = (Get-FileHash -LiteralPath $metadataPath -Algorithm SHA256).Hash
    }
}

function Test-RumbleSupportedLoaderCore([string]$Hash) {
    $current = (Get-RumbleSteamComponents)['MelonLoader/net6/MelonLoader.dll']
    # Stock 0.7.3, the dev.4/dev.5 core, the dev.6/dev.7 core, and this kit.
    $Hash -in @('BDD43DC0F3893C208C95389B863AB61C967AE14204DA0DD8051647E754C8709B',
        '8BBFBA5AF9E5FAA3D8527D1382A8CA57AC6703F7D6CCD6FB7A3D302E42A6E1D0',
        'F9C06EE84AC19728D42652B333EADB61494A29926A73ACF8257BDB2D644F0717', $current)
}

function Get-RumbleSteamComponents {
    [ordered]@{
        'MelonLoader/net6/MelonLoader.dll' = 'D79D1E947AC16F6435A8840C1F1582434682F0A4160D0011F560D2CA3BB3B3D3'
        'MelonLoader/Dependencies/Il2CppAssemblyGenerator/Il2CppAssemblyGenerator.dll' = 'F1947E869C8CD5DAE2A21AAE8A189C656398342A7E12ADBB0FC6B0AAFCEF9C43'
        'MelonLoader/Dependencies/Il2CppAssemblyGenerator/RumbleStartupCompatibility.dll' = 'F34995433763E6B1388342A1EFF6014AF03E56CE7E6416DACA2FB2B7B66B9717'
    }
}

function Write-RumbleFileProgress([string]$Activity,[int]$Done,[int]$Total) {
    if ($Total -le 0) { return }
    $percent = [int][math]::Floor(100.0 * $Done / $Total)
    Write-Progress -Activity $Activity -Status "$Done of $Total files" -PercentComplete $percent -Completed:($Done -eq $Total)
    # Redirected output and older console hosts still show the four milestones.
    $quarter = [int][math]::Floor(4.0 * $Done / $Total)
    if ($Done -eq 0 -or $quarter -gt [math]::Floor(4.0 * ($Done - 1) / $Total)) {
        Write-Host ("{0}  [{1}{2}] {3}/{4}" -f $Activity, ('#' * $quarter), ('-' * (4 - $quarter)), $Done, $Total)
    }
}

function New-RumbleSiblingTempFile([string]$Path) {
    # Keep the temporary path short and on the destination volume for atomic replacement.
    $name = [IO.Path]::ChangeExtension([IO.Path]::GetRandomFileName(), 'tmp')
    $temp = [IO.Path]::Combine([IO.Path]::GetDirectoryName($Path), $name)
    [IO.File]::Open($temp, [IO.FileMode]::CreateNew, [IO.FileAccess]::Write, [IO.FileShare]::None).Dispose()
    return $temp
}

function Write-RumbleText([string]$Path,[string]$Value) {
    $temp = New-RumbleSiblingTempFile $Path
    try {
        [IO.File]::WriteAllText($temp,$Value,[Text.UTF8Encoding]::new($false))
        if ([IO.File]::Exists($Path)) { [IO.File]::Replace($temp,$Path,[System.Management.Automation.Language.NullString]::Value) }
        else { [IO.File]::Move($temp,$Path) }
    } finally {
        if ([IO.File]::Exists($temp)) { [IO.File]::Delete($temp) }
    }
}

function Get-RumbleBindingCache([string]$ProfileDir) {
    $loader = Join-Path $ProfileDir 'MelonLoader'
    $configPath = Join-Path $loader 'Dependencies/Il2CppAssemblyGenerator/Config.cfg'
    $config = [IO.File]::ReadAllText($configPath)
    $hashLine = '(?m)^GameAssemblyHash[ \t]*=[ \t]*"([0-9A-Fa-f]*)"[ \t]*(?=\r?$)'
    $match = [regex]::Matches($config,$hashLine)
    if ($match.Count -ne 1) { throw "Missing or ambiguous GameAssemblyHash in $configPath." }
    $list = [regex]::Match($config,'(?m)^OldFiles\s*=\s*(\[[^\r\n]*\])[ \t]*\r?$')
    if (!$list.Success) { throw "Invalid OldFiles list in $configPath." }
    # MelonLoader writes TOML arrays with a trailing comma. Windows PowerShell 5.1's JSON reader rejects it.
    $names = ConvertFrom-Json -InputObject ($list.Groups[1].Value -replace ',[ \t]*\]$',']')
    $required = @('Il2CppRUMBLE.Runtime.dll','Il2Cppmscorlib.dll','UnityEngine.CoreModule.dll','MethodAddressToToken.db','MethodXrefScanCache.db')
    $complete = $true
    foreach ($name in $names) {
        if ($name -isnot [string] -or $name -notmatch '^[\w. -]+\.(dll|db)$') { throw "Unexpected binding filename in $configPath." }
        if (![IO.File]::Exists((Join-Path "$loader/Il2CppAssemblies" $name))) { $complete = $false }
    }
    foreach ($name in $required) { if ($names -notcontains $name) { $complete = $false } }
    $metadata = [regex]::Match($config,'(?m)^RumbleMetadataHash[ \t]*=[ \t]*"([0-9A-Fa-f]{64})"[ \t]*\r?$')
    [pscustomobject]@{ Path=$configPath; Text=$config; HashPattern=$hashLine; Hash=$match[0].Groups[1].Value; MetadataHash=$metadata.Groups[1].Value; Complete=$complete; Count=$names.Count; Names=$names }
}
