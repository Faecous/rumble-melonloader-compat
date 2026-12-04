#requires -Version 5.1
$rumbleFullVersionMessage = 'This patcher supports the full version of RUMBLE only.'

function Get-RumbleSteamInstallPath([string]$SteamApps, [string]$AppId) {
    $manifest = Join-Path $SteamApps "appmanifest_$AppId.acf"
    if (![IO.File]::Exists($manifest)) { return }
    $state = [IO.File]::ReadAllText($manifest)
    if ($state -notmatch ('(?m)^\s*"appid"\s+"' + $AppId + '"') -or
        $state -notmatch '(?m)^\s*"installdir"\s+"((?:\\.|[^"\\])+)"') { return }
    $name = $Matches[1] -replace '\\(["''\\])','$1'
    if ($name -in @('.','..') -or $name.IndexOfAny([IO.Path]::GetInvalidFileNameChars()) -ge 0) { return }
    Join-Path (Join-Path $SteamApps 'common') $name
}

function Find-RumbleSteamGame([string]$SteamPath) {
    if (!$SteamPath) { return }
    $libraries = @($SteamPath)
    $vdf = Join-Path $SteamPath 'steamapps/libraryfolders.vdf'
    if ([IO.File]::Exists($vdf)) {
        foreach ($line in [IO.File]::ReadLines($vdf)) {
            if ($line -match '^\s*"path"\s+"((?:\\.|[^"\\])+)"') { $libraries += $Matches[1] -replace '\\(["''\\])','$1' }
        }
    }
    $foundDemo = $false
    foreach ($library in ($libraries | Select-Object -Unique)) {
        if (![IO.Directory]::Exists($library)) { continue }
        $apps = Join-Path $library 'steamapps'
        $full = Get-RumbleSteamInstallPath $apps '890550'
        if ($full -and [IO.File]::Exists((Join-Path $full 'RUMBLE.exe'))) { return $full }
        $demo = Get-RumbleSteamInstallPath $apps '5408790'
        if ($demo -and [IO.File]::Exists((Join-Path $demo 'RUMBLE.exe'))) { $foundDemo = $true }
    }
    if ($foundDemo) { throw [NotSupportedException]::new($rumbleFullVersionMessage) }
}

function Assert-RumbleFullGame([string]$GameRoot) {
    $folder = Get-Item -LiteralPath $GameRoot
    $selected = $folder.FullName.TrimEnd('\','/')
    $common = $folder.Parent
    # The two editions share a Windows depot. Match the selected directory to Steam's app manifest.
    $full = $null
    if ($common -and $common.Name -eq 'common' -and $common.Parent -and $common.Parent.Name -eq 'steamapps') {
        $apps = $common.Parent.FullName
        if ((Get-RumbleSteamInstallPath $apps '5408790') -eq $selected) { throw [NotSupportedException]::new($rumbleFullVersionMessage) }
        $full = Get-RumbleSteamInstallPath $apps '890550'
    }
    if (![IO.File]::Exists((Join-Path $GameRoot 'RUMBLE.exe'))) { throw "RUMBLE.exe was not found in $GameRoot" }
    if (!$full -or $full -ne $selected) {
        throw [NotSupportedException]::new("$rumbleFullVersionMessage Select the game's folder using Manage > Browse local files in Steam.")
    }
}
