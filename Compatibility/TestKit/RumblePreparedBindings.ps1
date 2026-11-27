#requires -Version 5.1
# Refresh an existing profile after -PrepareOnly without replacing its mods, settings or logs.
# The caller built PreparedDir as a new sibling run under the same locked profile home.
function Set-RumblePreparedBindings([string]$ProfileDir,[string]$PreparedDir,[string[]]$ManagedFiles=@()) {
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
    if ($new.MetadataHash) {
        $pattern = '(?m)^RumbleMetadataHash[ \t]*=[^\r\n]*'
        $line = 'RumbleMetadataHash = "' + $new.MetadataHash + '"'
        if ([regex]::IsMatch($merged,$pattern)) { $merged = [regex]::Replace($merged,$pattern,$line) }
        else { $merged = [regex]::Replace($merged,$current.HashPattern,('$0' + [Environment]::NewLine + $line)) }
    }
    foreach ($key in @('GameAssemblyHash','OldFiles','DeobfuscationRegex','UnityVersion')) {
        $pattern = '(?m)^' + $key + '[ \t]*=[^\r\n]*'
        $value = [regex]::Matches($new.Text,$pattern)
        if ($value.Count -ne 1 -or [regex]::Matches($merged,$pattern).Count -ne 1) { throw "Missing or ambiguous generator setting $key." }
        $merged = [regex]::Replace($merged,$pattern,[Text.RegularExpressions.MatchEvaluator]{param($m) $value[0].Value})
    }
    $saved = Join-Path $preparedRun ('previous-bindings/' + [guid]::NewGuid().ToString('N'))
    [void][IO.Directory]::CreateDirectory($saved)
    $sources = [ordered]@{}
    foreach ($rel in $ManagedFiles) {
        if ($rel -notin (Get-RumbleSteamComponents).Keys -and $rel -notmatch '^(?:MelonLoader/(?:net6|Dependencies/Il2CppAssemblyGenerator)/[\w.]+|Mods/UnityExplorer\.ML\.IL2CPP\.CoreCLR|UserLibs/UniverseLib\.ML\.IL2CPP\.Interop)\.dll$') {
            throw "Unexpected managed profile file $rel."
        }
        $sources[$rel] = Join-Path $prepared $rel
    }
    $sources['generation.json'] = Join-Path $prepared 'generation.json'
    if ($new.MetadataHash) {
        $sources['binding-metadata.sha256'] = Join-Path $saved 'new-metadata'
        Write-RumbleText $sources['binding-metadata.sha256'] $new.MetadataHash
    }
    $sources["$generator/Config.cfg"] = Join-Path $saved 'new-config'
    Write-RumbleText $sources["$generator/Config.cfg"] $merged
    $relDirs = @('MelonLoader/Il2CppAssemblies',"$generator/Cpp2IL/cpp2il_out")
    $movedOld = [Collections.Generic.List[string]]::new()
    $movedNew = [Collections.Generic.List[string]]::new()
    $installed = [Collections.Generic.List[string]]::new()
    try {
        foreach ($rel in $relDirs) {
            $from = Join-Path $prepared $rel
            $to = Join-Path $activeDir $rel
            $previous = Join-Path $saved ([IO.Path]::GetFileName($rel))
            if ([IO.Directory]::Exists($to)) { [IO.Directory]::Move($to,$previous); $movedOld.Add($rel) }
            [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($to))
            [IO.Directory]::Move($from,$to)
            $movedNew.Add($rel)
        }
        foreach ($rel in $sources.Keys) {
            $to = Join-Path $activeDir $rel
            $backup = Join-Path $saved $rel
            [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($backup))
            [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($to))
            $temp = Join-Path $saved 'installing.tmp'
            [IO.File]::Copy($sources[$rel],$temp)
            if ([IO.File]::Exists($to)) { [IO.File]::Replace($temp,$to,$backup) }
            else { [IO.File]::Move($temp,$to) }
            $installed.Add($rel)
        }
    } catch {
        for ($index = $installed.Count - 1; $index -ge 0; $index--) {
            $rel = $installed[$index]
            $to = Join-Path $activeDir $rel
            $backup = Join-Path $saved $rel
            if ([IO.File]::Exists($backup)) { [IO.File]::Replace($backup,$to,"$backup.rolled-back") }
            else { [IO.File]::Delete($to) }
        }
        for ($index = $movedNew.Count - 1; $index -ge 0; $index--) {
            $rel = $movedNew[$index]
            [IO.Directory]::Move((Join-Path $activeDir $rel),(Join-Path $prepared $rel))
        }
        foreach ($rel in $movedOld) {
            [IO.Directory]::Move((Join-Path $saved ([IO.Path]::GetFileName($rel))),(Join-Path $activeDir $rel))
        }
        throw
    }
}
