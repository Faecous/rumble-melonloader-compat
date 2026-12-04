#requires -Version 5.1
$ErrorActionPreference = 'Stop'
$compat = Join-Path $PSScriptRoot '../Compatibility'
. (Join-Path $compat 'RumbleSteamEdition.ps1')
$policy = 'This patcher supports the full version of RUMBLE only.'
$temp = [IO.Path]::GetTempPath()
$testName = 'RumbleEditionTest-' + [guid]::NewGuid().ToString('N')
$root = Join-Path $temp $testName

function Add-TestGame($Library, $AppId, $Folder) {
    $steamApps = Join-Path $Library 'steamapps'
    $game = Join-Path (Join-Path $steamApps 'common') $Folder
    [void][IO.Directory]::CreateDirectory($game)
    [IO.File]::WriteAllText((Join-Path $game 'RUMBLE.exe'), 'fixture')
    $state = @"
"AppState"
{
    "appid" "$AppId"
    "installdir" "$Folder"
}
"@
    [IO.File]::WriteAllText((Join-Path $steamApps "appmanifest_$AppId.acf"), $state)
    return $game
}

function Assert-Error([scriptblock]$Action, [string]$Message) {
    try { & $Action | Out-Null }
    catch {
        if ($_.Exception.Message -ceq $Message) { return }
        throw
    }
    throw "Expected refusal: $Message"
}

try {
    $steam = Join-Path $root 'First library'
    $second = Join-Path $root "Player's second library"
    $demo = Add-TestGame $steam '5408790' 'First install'
    $vdf = Join-Path $steam 'steamapps/libraryfolders.vdf'
    [IO.File]::WriteAllText($vdf, ('    "path" "' + $second.Replace('\','\\').Replace("'","\'") + '"'))
    $launcher = Join-Path $compat 'RumblePatch.ps1'
    $profileLauncher = Join-Path $compat 'TestKit/Start-RumbleTest.ps1'
    $prepare = Join-Path $compat 'Prepare-RumbleBindings.ps1'
    $install = Join-Path $compat 'Install-Rumble06Profile.ps1'
    $output = Join-Path $root 'output'
    $cache = Join-Path $root 'downloads'
    Assert-Error { Find-RumbleSteamGame $steam } $policy
    Assert-Error {
        function Get-ItemProperty { [pscustomobject]@{ SteamPath = $steam } }
        & $launcher
    } $policy

    $full = Add-TestGame $second '890550' 'Second install'
    if ((Find-RumbleSteamGame $steam) -ne $full) { throw 'The installed full game must take priority across libraries.' }
    Assert-RumbleFullGame "$full/"
    # Both editions can also share one library. An explicit demo selection must still stop.
    $localFull = Add-TestGame $steam '890550' 'Full install'
    Assert-RumbleFullGame $localFull
    $before = (Get-FileHash -LiteralPath (Join-Path $demo 'RUMBLE.exe')).Hash
    Assert-Error { & $launcher -GameRoot $demo -DownloadCache $cache } $policy
    $console = & {
        $ErrorActionPreference = 'Continue'
        $lines = & "$env:SystemRoot/System32/WindowsPowerShell/v1.0/powershell.exe" -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $launcher -GameRoot $demo 2>&1
        if ($LASTEXITCODE -ne 1) { throw 'Expected a failed demo install at the Windows command prompt.' }
        $lines | ForEach-Object { $_.ToString() }
    }
    if (($console -join [Environment]::NewLine) -cne $policy) { throw "Unexpected Windows installer output: $console" }
    Assert-Error { & $profileLauncher -GameRoot $demo -PrepareOnly -ProfileHome $output -DownloadCache $cache } $policy
    Assert-Error { & $prepare -GameRoot $demo -OutputDirectory $output -DownloadCache $cache } $policy
    Assert-Error { & $install -GameRoot $demo -ProfileRoot $output } $policy
    if ((Test-Path -LiteralPath $output) -or (Test-Path -LiteralPath $cache) -or
        @(Get-ChildItem -Force -LiteralPath $demo).Count -ne 1 -or
        (Get-FileHash -LiteralPath (Join-Path $demo 'RUMBLE.exe')).Hash -ne $before) { throw 'Demo refusal changed files.' }

    # A registered full game proceeds to the existing loader prerequisite check.
    Assert-Error { & $launcher -GameRoot $full } 'Install official MelonLoader 0.7.3 x64 in this game folder first. See README.md.'
    $unverified = "$policy Select the game's folder using Manage > Browse local files in Steam."
    $copy = Join-Path $root 'RUMBLE'
    Copy-Item -LiteralPath $demo -Destination $copy -Recurse
    Assert-Error { & $launcher -GameRoot $copy } $unverified
    $manifest = Join-Path $second 'steamapps/appmanifest_890550.acf'
    [IO.File]::WriteAllText($manifest, ([IO.File]::ReadAllText($manifest).Replace('890550','5408790')))
    Assert-Error { & $launcher -GameRoot $full } $unverified

    $backup = Join-Path $demo 'backups for rollback/steam06-20261204-010203-abcd1234'
    [void][IO.Directory]::CreateDirectory($backup)
    [IO.File]::WriteAllText((Join-Path $backup 'receipt.json'), (@{gameRoot=$demo; files=@()} | ConvertTo-Json))
    & $install -GameRoot $demo -RestoreBackup $backup | Out-Null
    Write-Output 'Passed Steam edition discovery, explicit selection, preparation, installation, rollback and demo file checks.'
} finally {
    $area = Get-Item -LiteralPath $root -ErrorAction SilentlyContinue
    if ($area -and $area.Parent.FullName -eq [IO.Path]::GetFullPath($temp).TrimEnd('\','/') -and
        $area.Name -ceq $testName -and !($area.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
        Remove-Item -Recurse -Force -LiteralPath $area.FullName
    }
}
