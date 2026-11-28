#requires -Version 5.1
# Exercises legacy backup collection without Steam, a game installation or network access.
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '../Compatibility/RumbleBindingCache.ps1')
. (Join-Path $PSScriptRoot '../Compatibility/RumbleRollback.ps1')

$area = [IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\','/')
$token = 'Rumble-Rollback-Test-' + [guid]::NewGuid().ToString('N')
$root = Join-Path $area $token
$game = Join-Path $root 'Steam game'
$otherGame = Join-Path $root 'Other Steam game'
$central = Join-Path $game 'backups for rollback'
$originalLocal = $env:LOCALAPPDATA
$cases = [ordered]@{
    new='steam06-20261101-120000-1111aaaa'; equivalent='steam06-20261101-120001-2222bbbb'
    collision='steam06-20261101-120002-3333cccc'; foreign='steam06-20261101-120003-4444dddd'
    resumed='steam06-20261101-120004-5555eeee'; unreadable='steam06-20261101-120005-6666ffff'
}

function Get-TestTree([string]$Dir) {
    $table = @{}
    foreach ($item in Get-ChildItem -LiteralPath $Dir -Force -Recurse) {
        $relative = $item.FullName.Substring($Dir.Length + 1)
        $table[$relative] = if ($item.PSIsContainer) { '/' } else { (Get-FileHash -LiteralPath $item.FullName).Hash }
    }
    return $table
}

function Assert-TestTree($Expected,[string]$Dir) {
    $actual = Get-TestTree $Dir
    if ($actual.Count -ne $Expected.Count) { throw "Backup item count changed in $Dir." }
    foreach ($key in $Expected.Keys) {
        if ($actual[$key] -ne $Expected[$key]) { throw "Backup item changed in $Dir ($key)." }
    }
}

try {
    $env:LOCALAPPDATA = Join-Path $root 'Local app data'
    $old = Join-Path $env:LOCALAPPDATA 'RumbleModding/Backups'
    [void][IO.Directory]::CreateDirectory($central)
    [void][IO.Directory]::CreateDirectory($otherGame)
    $expected = @{}
    $config = 'MelonLoader/Dependencies/Il2CppAssemblyGenerator/Config.cfg'
    foreach ($case in $cases.Keys) {
        $folder = Join-Path $old $cases[$case]
        [void][IO.Directory]::CreateDirectory((Join-Path $folder 'logs/empty'))
        $saved = Join-Path $folder "original/$config"
        [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($saved))
        [IO.File]::WriteAllText($saved,"Setting = $case")
        [IO.File]::WriteAllText((Join-Path $folder 'logs/reader.log'),"reader $case")
        $owner = if ($case -eq 'foreign') { $otherGame } else { $game }
        $receipt = @{gameRoot=$owner;files=@(@{path=$config;before=(Get-FileHash -LiteralPath $saved).Hash;after=$null})}
        $json = if ($case -eq 'unreadable') { '{' } else { $receipt | ConvertTo-Json -Depth 5 }
        [IO.File]::WriteAllText((Join-Path $folder 'receipt.json'),$json)
        $expected[$case] = Get-TestTree $folder
    }
    foreach ($case in @('equivalent','collision')) { Copy-Item -LiteralPath (Join-Path $old $cases[$case]) -Destination $central -Recurse }
    $readerName = 'before-metadata108-20261101-090000'
    $readerDir = Join-Path $old $readerName
    [void][IO.Directory]::CreateDirectory($readerDir)
    [IO.File]::WriteAllText((Join-Path $readerDir 'reader-config.txt'),'original reader settings')
    $readerTree = Get-TestTree $readerDir
    $report = Join-Path $env:LOCALAPPDATA 'RumbleModding/Reports/first-reader'
    [void][IO.Directory]::CreateDirectory($report)
    [IO.File]::WriteAllText((Join-Path $report 'install-history.json'),(@{game=$game;originalReaderBackup=$readerDir} | ConvertTo-Json))
    $colliding = Join-Path $central $cases.collision
    [IO.File]::WriteAllText((Join-Path $colliding 'logs/reader.log'),'a different existing backup')
    $keep = Get-TestTree $colliding
    if ((Initialize-RumbleRollbackFolder $game) -ne $central) { throw 'Unexpected rollback root.' }
    if (Test-Path -LiteralPath $readerDir) { throw 'History-owned reader backup was not collected.' }
    Assert-TestTree $readerTree (Join-Path $central $readerName)

    foreach ($case in @('new','equivalent','collision','resumed')) {
        $name = $cases[$case]
        $from = Join-Path $old $name
        if (Test-Path -LiteralPath $from) { throw "Legacy source still exists ($case)." }
        $record = Get-Content -Raw -LiteralPath (Join-Path $central "imports/$name.json") | ConvertFrom-Json
        if ($record.source -ne $from) { throw "Wrong source recorded ($case)." }
        if ($case -eq 'collision') {
            if ($record.folder -notmatch ('^' + $name + '-import-[a-f0-9]{32}$')) { throw 'Expected a separate import for conflicting contents.' }
        } elseif ($record.folder -ne $name) { throw "Unexpected second copy ($case)." }
        Assert-TestTree $expected[$case] (Join-Path $central $record.folder)
    }
    Assert-TestTree $keep $colliding
    foreach ($case in @('foreign','unreadable')) {
        Assert-TestTree $expected[$case] (Join-Path $old $cases[$case])
        if (Test-Path -LiteralPath (Join-Path $central $cases[$case])) { throw "Collected an unowned backup ($case)." }
    }
    $beforeRetry = Get-TestTree $central
    $remaining = Join-Path $old $cases.resumed
    [void][IO.Directory]::CreateDirectory((Join-Path $remaining 'logs'))
    Copy-Item -LiteralPath (Join-Path $central ($cases.resumed + '/logs/reader.log')) -Destination (Join-Path $remaining 'logs')
    [void](Initialize-RumbleRollbackFolder $game)
    if (Test-Path -LiteralPath $remaining) { throw 'Did not finish retiring the previously verified source.' }
    [void](Initialize-RumbleRollbackFolder $game)
    Assert-TestTree $beforeRetry $central
    Write-Output 'Rollback migration passed for new, equivalent, conflicting, unrelated and unreadable backups, partial source removal and repeat collection.'

    $folder = Join-Path $central 'steam06-20261101-120006-7777bbbb'
    $saved = Join-Path $folder "original/$config"
    $live = Join-Path $game $config
    [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($saved))
    [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($live))
    [IO.File]::WriteAllText((Join-Path $game 'RUMBLE.exe'),'fixture')
    [IO.File]::WriteAllText($saved,"[Il2CppAssemblyGenerator]`nOldFiles = [ ]`n")
    $prepared = Join-Path $folder 'prepared-generator.cfg'
    $initial = "[Il2CppAssemblyGenerator]`r`nGameAssemblyHash = `"ABC`"`r`nOldFiles = [`"a.dll`", `"b.db`"]`r`nUnityVersion = `"6000.6.6`"`r`n"
    $resaved = "[Il2CppAssemblyGenerator]`nUnityVersion = `"6000.6.6`"`nGameAssemblyHash = `"ABC`"`nOldFiles = [ `"a.dll`", `"b.db`", ]`n`n"
    [IO.File]::WriteAllText($prepared,$initial)
    $row = @{ path=$config; before=(Get-FileHash -LiteralPath $saved).Hash; after=(Get-FileHash -LiteralPath $prepared).Hash }
    [IO.File]::WriteAllText((Join-Path $folder 'receipt.json'),(@{gameRoot=$game; files=@($row)} | ConvertTo-Json -Depth 4))
    $installer = Join-Path $PSScriptRoot '../Compatibility/Install-Rumble06Profile.ps1'
    foreach ($changed in @($resaved.Replace('ABC','abc'), $resaved.Replace('a.dll','new.dll'),
        $resaved.Replace('"a.dll", "b.db"','"b.db", "a.dll"'), ($resaved + "# user edit`n"),
        ($resaved + "UnityVersion = `"duplicate`"`n"), ($resaved + "[Other]`nUser = `"custom`"`n"))) {
        [IO.File]::WriteAllText($live,$changed)
        try { & $installer -GameRoot $game -RestoreBackup $folder; throw 'Rollback accepted a changed config.' }
        catch { if ($_.Exception.Message -notlike 'File was independently changed:*') { throw } }
        if ([IO.File]::ReadAllText($live) -cne $changed) { throw 'Rollback wrote to an independently edited config.' }
    }
    [IO.File]::WriteAllText($live,$resaved)
    [IO.File]::AppendAllText($prepared,"`n")
    try { & $installer -GameRoot $game -RestoreBackup $folder; throw 'Rollback trusted a changed prepared config.' }
    catch { if ($_.Exception.Message -notlike 'File was independently changed:*') { throw } }
    [IO.File]::WriteAllText($prepared,$initial)
    & $installer -GameRoot $game -RestoreBackup $folder
    if ((Get-FileHash -LiteralPath $live).Hash -ne $row.before) { throw 'Original generator config bytes were not restored.' }
    Write-Output 'Generator config rollback passed for a normal MelonLoader save, changed values, custom content and a modified backup.'
} finally {
    $env:LOCALAPPDATA = $originalLocal
    $checked = [IO.Path]::GetFullPath($root)
    if ([IO.Path]::GetDirectoryName($checked) -ne $area -or [IO.Path]::GetFileName($checked) -ne $token) { throw 'Unexpected rollback test cleanup path.' }
    if ([IO.Directory]::Exists($checked)) { [IO.Directory]::Delete($checked,$true) }
}
