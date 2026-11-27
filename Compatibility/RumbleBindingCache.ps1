#requires -Version 5.1
# Shared by the Windows launcher and its offline profile builder.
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

function Write-RumbleText([string]$Path,[string]$Value) {
    $temp = "$Path.$([guid]::NewGuid()).tmp"
    $backup = "$temp.previous"
    try {
        [IO.File]::WriteAllText($temp,$Value,[Text.UTF8Encoding]::new($false))
        if ([IO.File]::Exists($Path)) { [IO.File]::Replace($temp,$Path,$backup) }
        else { [IO.File]::Move($temp,$Path) }
    } finally {
        if ([IO.File]::Exists($temp)) { [IO.File]::Delete($temp) }
        if ([IO.File]::Exists($backup)) { [IO.File]::Delete($backup) }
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
    [pscustomobject]@{ Path=$configPath; Text=$config; HashPattern=$hashLine; Hash=$match[0].Groups[1].Value; Complete=$complete; Count=$names.Count }
}

# Refresh an existing profile after -PrepareOnly without replacing its mods, settings or logs.
# The caller built PreparedDir as a new sibling run under the same locked profile home.
function Set-RumblePreparedBindings([string]$ProfileDir,[string]$PreparedDir) {
    $activeDir = (Resolve-Path -LiteralPath $ProfileDir).Path
    $prepared = (Resolve-Path -LiteralPath $PreparedDir).Path
    $homeDir = [IO.Directory]::GetParent([IO.Directory]::GetParent($activeDir).FullName).FullName
    $preparedRun = [IO.Directory]::GetParent($prepared).FullName
    if ($prepared -eq $activeDir -or [IO.Directory]::GetParent($preparedRun).FullName -ne $homeDir -or
        [IO.Path]::GetFileName($activeDir) -ne 'profile' -or [IO.Path]::GetFileName($prepared) -ne 'profile') { throw 'Expected two separate runs in the same profile home.' }

    $generator = 'MelonLoader/Dependencies/Il2CppAssemblyGenerator'
    $current = Get-RumbleBindingCache $activeDir
    $new = Get-RumbleBindingCache $prepared
    if (!$new.Complete) { throw 'Offline regeneration produced incomplete bindings.' }
    $merged = $current.Text
    foreach ($key in @('GameAssemblyHash','OldFiles','DeobfuscationRegex','UnityVersion')) {
        $pattern = '(?m)^' + $key + '[ \t]*=[^\r\n]*'
        $value = [regex]::Matches($new.Text,$pattern)
        if ($value.Count -ne 1 -or [regex]::Matches($merged,$pattern).Count -ne 1) { throw "Missing or ambiguous generator setting $key." }
        $merged = [regex]::Replace($merged,$pattern,[Text.RegularExpressions.MatchEvaluator]{param($m) $value[0].Value})
    }
    $saved = Join-Path $preparedRun 'previous-bindings'
    [void][IO.Directory]::CreateDirectory($saved)
    $relDirs = @('MelonLoader/Il2CppAssemblies',"$generator/Cpp2IL/cpp2il_out")
    $movedOld = [Collections.Generic.List[string]]::new()
    $movedNew = [Collections.Generic.List[string]]::new()
    $receipt = Join-Path $activeDir 'generation.json'
    $oldReceipt = [IO.File]::ReadAllText($receipt)
    try {
        foreach ($rel in $relDirs) {
            $from = Join-Path $prepared $rel
            $to = Join-Path $activeDir $rel
            $previous = Join-Path $saved ([IO.Path]::GetFileName($rel))
            if ([IO.Directory]::Exists($to)) { [IO.Directory]::Move($to,$previous); $movedOld.Add($rel) }
            [IO.Directory]::Move($from,$to)
            $movedNew.Add($rel)
        }
        Write-RumbleText $receipt ([IO.File]::ReadAllText((Join-Path $prepared 'generation.json')))
        Write-RumbleText $current.Path $merged
    } catch {
        for ($index = $movedNew.Count - 1; $index -ge 0; $index--) {
            $rel = $movedNew[$index]
            [IO.Directory]::Move((Join-Path $activeDir $rel),(Join-Path $prepared $rel))
        }
        foreach ($rel in $movedOld) {
            [IO.Directory]::Move((Join-Path $saved ([IO.Path]::GetFileName($rel))),(Join-Path $activeDir $rel))
        }
        Write-RumbleText $receipt $oldReceipt
        throw
    }
}
