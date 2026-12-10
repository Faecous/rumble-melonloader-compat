#requires -Version 5.1
# Shared by the Steam installer and binding preparation.
function Get-RumbleGameInput([string]$GameRoot) {
    $unity = (Get-Item -LiteralPath (Join-Path $GameRoot 'UnityPlayer.dll')).VersionInfo.ProductVersion
    $unityVersion = ($unity -split ' ', 2)[0]
    if ($unityVersion -cnotin @('6000.6.6f1', '6000.6.11f1')) {
        throw "This patch supports Unity 6000.6.6f1 and 6000.6.11f1. Found $unity."
    }
    $metadataPath = Join-Path $GameRoot 'RUMBLE_Data/il2cpp_data/Metadata/global-metadata.dat'
    $reader = [IO.BinaryReader]::new([IO.File]::OpenRead($metadataPath))
    try {
        if ($reader.ReadUInt32().ToString('X8') -ne 'FAB11BAF' -or $reader.ReadInt32() -ne 108) { throw 'This patch supports IL2CPP metadata format 108.' }
    } finally { $reader.Dispose() }
    [pscustomobject]@{
        Unity = $unity
        UnityDependenciesVersion = $unityVersion.Split('f')[0]
        NativeHash = (Get-FileHash -LiteralPath (Join-Path $GameRoot 'GameAssembly.dll') -Algorithm SHA512).Hash
        MetadataHash = (Get-FileHash -LiteralPath $metadataPath -Algorithm SHA256).Hash
    }
}

function Test-RumbleSupportedLoaderCore([string]$Hash) {
    $current = (Get-RumbleSteamComponents)['MelonLoader/net6/MelonLoader.dll']
    # Stock 0.7.3 and the previous tested RUMBLE cores can upgrade in place.
    $Hash -in @('BDD43DC0F3893C208C95389B863AB61C967AE14204DA0DD8051647E754C8709B',
        '8BBFBA5AF9E5FAA3D8527D1382A8CA57AC6703F7D6CCD6FB7A3D302E42A6E1D0',
        'F9C06EE84AC19728D42652B333EADB61494A29926A73ACF8257BDB2D644F0717',
        'D79D1E947AC16F6435A8840C1F1582434682F0A4160D0011F560D2CA3BB3B3D3',
        'E0EFDF549DD8A1CB3D2E61308ACC1B5FAB2E66607DC87B7F361A8F405DC046A5',
        'F84F20D7B3E6A6000A1B72891D359AC2453D0D38419DEA14134A2A422123A071', $current)
}

function Get-RumbleSteamComponents {
    [ordered]@{
        'MelonLoader/net6/MelonLoader.dll' = '4EEF67A9129CF41F14F66228457260E09D3A0F98ABABE96B9B3FE21B40D67D09'
        'MelonLoader/Dependencies/Il2CppAssemblyGenerator/Il2CppAssemblyGenerator.dll' = '42A419B715D725A91B2DB60340A9C1C9C33BB032AB16AE653A9756788AF73E2D'
        'MelonLoader/Dependencies/Il2CppAssemblyGenerator/RumbleStartupCompatibility.dll' = '52C9722E8456274B403E2DA6CBEF8CBE6B0E97C4396B83B898434928987BF0B2'
        'MelonLoader/Dependencies/RumbleExplorer/UnityExplorer.ML.IL2CPP.CoreCLR.dll' = '900474FEF3A032210BB8C79E175818F240E75B8FB89FC73E51C7B699676AA916'
        'MelonLoader/Dependencies/RumbleExplorer/UniverseLib.ML.IL2CPP.Interop.dll' = 'C7020555807FE90A4CD14262F32278E3B3559319632564AEC9486D2721372306'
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

function Merge-RumbleGeneratorSettings([string[]]$Prepared, [string[]]$Installed) {
    $settings = [ordered]@{}
    foreach ($key in @('GameAssemblyHash','RumbleMetadataHash','DeobfuscationRegex','UnityVersion','OldFiles')) {
        $value = @($Prepared | Where-Object { $_ -match "^$key\s*=" })
        if ($value.Count -ne 1) { throw "Expected one prepared generator setting named $key." }
        $settings[$key] = $value[0]
    }
    if (!$Installed -or !($Installed -match '\S')) {
        return [pscustomobject]@{ Lines=$Prepared; OldFiles=@() }
    }

    $lines = [Collections.Generic.List[string]]::new()
    $previousFiles = @()
    $inGenerator = $false
    $foundGenerator = $false
    $seen = @{}
    for ($i = 0; $i -lt $Installed.Count; $i++) {
        $line = $Installed[$i]
        if ($line -match '^\s*\[\s*(?:Il2CppAssemblyGenerator|"Il2CppAssemblyGenerator"|''Il2CppAssemblyGenerator'')\s*\]\s*(?:#.*)?$') {
            if ($foundGenerator) { throw 'Duplicate [Il2CppAssemblyGenerator] table in the installed Config.cfg.' }
            $foundGenerator = $true
            $inGenerator = $true
            $lines.Add($line)
            foreach ($value in $settings.Values) { $lines.Add($value) }
            continue
        }
        if ($line -match '^\s*\[.+\]\s*(?:#.*)?$') { $inGenerator = $false }
        if (!$inGenerator -or $line -notmatch '^\s*["'']?(GameAssemblyHash|RumbleMetadataHash|DeobfuscationRegex|UnityVersion|OldFiles)["'']?\s*=\s*(.*)$') {
            $lines.Add($line)
            continue
        }
        $key, $oldValue = $Matches[1], $Matches[2]
        if ($seen.ContainsKey($key)) { throw "Duplicate installed generator setting $key in [Il2CppAssemblyGenerator]." }
        $seen[$key] = $true
        if ($key -ne 'OldFiles') { continue }
        # Only this list authorizes removal of obsolete generated DLLs and databases.
        $oldValue = ($oldValue -replace '#.*$','').Trim()
        while ($oldValue.StartsWith('[') -and !$oldValue.EndsWith(']') -and $i+1 -lt $Installed.Count) {
            $i++
            $oldValue += ' ' + ($Installed[$i] -replace '#.*$','').Trim()
        }
        $name = '(?:"(?<file>[\w. -]+\.(?:dll|db))"|''(?<file>[\w. -]+\.(?:dll|db))'')'
        $list = [regex]::Match($oldValue, "^\[\s*(?:$name\s*(?:,\s*$name\s*)*,?)?\s*\]$", 'IgnoreCase')
        if (!$list.Success) { throw 'Invalid OldFiles list in the installed generator Config.cfg. Expected binding filenames.' }
        $previousFiles = @($list.Groups['file'].Captures | ForEach-Object { $_.Value })
    }
    if (!$foundGenerator) {
        if ($lines.Count -and $lines[$lines.Count-1].Length) { $lines.Add('') }
        foreach ($line in $Prepared) { $lines.Add($line) }
    }
    [pscustomobject]@{ Lines=$lines.ToArray(); OldFiles=$previousFiles }
}

function Get-RumbleGeneratorConfigSignature([string]$Path) {
    # MelonLoader rewrites its TOML on exit. Compare the standard table's actual
    # values, retaining key spelling, filename order and quoted string contents.
    $settings = [Collections.Generic.SortedDictionary[string,string]]::new([StringComparer]::Ordinal)
    $inTable = $false
    foreach ($line in [IO.File]::ReadAllLines($Path)) {
        if ([string]::IsNullOrWhiteSpace($line)) { continue }
        if (!$inTable) {
            if ($line.Trim() -cne '[Il2CppAssemblyGenerator]') { return $null }
            $inTable = $true
            continue
        }
        if ($line -cnotmatch '^\s*(?<key>[A-Za-z0-9_-]+)\s*=\s*(?<value>.*?)\s*$') { return $null }
        $key, $value = $Matches.key, $Matches.value
        if ($settings.ContainsKey($key)) { return $null }
        if ($key -ceq 'OldFiles') {
            $file = '"(?<name>[\w. -]+\.(?:dll|db))"'
            $list = [regex]::Match($value, "^\[\s*(?:$file(?:\s*,\s*$file)*\s*,?)?\s*\]$", 'IgnoreCase')
            if (!$list.Success) { return $null }
            $value = ($list.Groups['name'].Captures | ForEach-Object { $_.Value }) -join ','
        } elseif ($value -cnotmatch '^"(?:[^"\\]|\\.)*"$') {
            # Leave unfamiliar TOML, comments and other tables under the byte-for-byte check.
            return $null
        }
        $settings.Add($key,$value)
    }
    if (!$settings.ContainsKey('GameAssemblyHash') -or !$settings.ContainsKey('OldFiles')) { return $null }
    return ($settings.GetEnumerator() | ForEach-Object { $_.Key + '=' + $_.Value }) -join "`n"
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
