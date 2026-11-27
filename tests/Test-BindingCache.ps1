#requires -Version 5.1
# Runs without the game under both Windows PowerShell and PowerShell 7.
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '../Compatibility/RumbleBindingCache.ps1')

$area = [IO.Path]::GetFullPath([IO.Path]::GetTempPath())
$id = 'RumbleBindings-Test-' + [guid]::NewGuid().ToString('N')
$root = Join-Path $area $id
$generator = 'MelonLoader/Dependencies/Il2CppAssemblyGenerator'
$names = @('Il2CppRUMBLE.Runtime.dll','Il2Cppmscorlib.dll','UnityEngine.CoreModule.dll','MethodAddressToToken.db','MethodXrefScanCache.db')

function New-SampleProfile([string]$Run,[string]$Hash) {
    $dir = Join-Path $root "$Run/profile"
    $bindings = Join-Path $dir 'MelonLoader/Il2CppAssemblies'
    [void][IO.Directory]::CreateDirectory($bindings)
    [void][IO.Directory]::CreateDirectory((Join-Path $dir $generator))
    foreach ($name in $names) { [IO.File]::WriteAllText((Join-Path $bindings $name),$Run) }
    $files = '[ "' + ($names -join '", "') + '", ]'
    $lines = @('[Il2CppAssemblyGenerator]',"GameAssemblyHash = ""$Hash""","OldFiles = $files",'UnityVersion = "6000.6.6"','DeobfuscationRegex = ""',"Extra = ""$Run""")
    [IO.File]::WriteAllLines((Join-Path $dir "$generator/Config.cfg"),$lines)
    [IO.File]::WriteAllText((Join-Path $dir 'generation.json'),('{"test":"' + $Run + '"}'))
    return $dir
}

try {
    $old = New-SampleProfile 'run-old' ('A' * 128)
    $next = New-SampleProfile 'run-new' ('B' * 128)
    $cache = Get-RumbleBindingCache $old
    if (!$cache.Complete -or $cache.Count -ne $names.Count) { throw 'Could not read the native TOML array with a trailing comma.' }
    $removed = Join-Path $old ('MelonLoader/Il2CppAssemblies/' + $names[0])
    [IO.File]::Delete($removed)
    if ((Get-RumbleBindingCache $old).Complete) { throw 'A missing DLL was reported as current.' }
    [IO.File]::WriteAllText($removed,'run-old')

    $dump = "$generator/Cpp2IL/cpp2il_out"
    [void][IO.Directory]::CreateDirectory((Join-Path $old $dump))
    $oldReceipt = [IO.File]::ReadAllText((Join-Path $old 'generation.json'))
    $failed = $false
    try { Set-RumblePreparedBindings $old $next } catch { $failed = $true }
    if (!$failed -or [IO.File]::ReadAllText($removed) -ne 'run-old' -or !(Test-Path -LiteralPath (Join-Path $old $dump)) -or
        [IO.File]::ReadAllText((Join-Path $old 'generation.json')) -ne $oldReceipt -or (Get-RumbleBindingCache $old).Hash -ne $cache.Hash) {
        throw 'An interrupted directory replacement failed to restore the active cache.'
    }

    [void][IO.Directory]::CreateDirectory((Join-Path $next $dump))
    Set-RumblePreparedBindings $old $next
    $installed = Get-RumbleBindingCache $old
    if (!$installed.Complete -or $installed.Hash -ne ('B' * 128) -or !$installed.Text.Contains('Extra = "run-old"') -or [IO.File]::ReadAllText($removed) -ne 'run-new') {
        throw 'Refreshing a profile lost a setting or left the old bindings active.'
    }
    Write-Output 'Binding cache parsing, missing-file detection, rollback and refresh passed.'
} finally {
    $resolved = [IO.Path]::GetFullPath($root)
    if ([IO.Directory]::GetParent($resolved).FullName.TrimEnd('\','/') -ne $area.TrimEnd('\','/') -or [IO.Path]::GetFileName($resolved) -ne $id) { throw 'Unexpected test cleanup path.' }
    if ([IO.Directory]::Exists($resolved)) { [IO.Directory]::Delete($resolved,$true) }
}
