#requires -Version 7.2
[CmdletBinding()]
param(
    [string]$GameRoot = 'F:/Steam/steamapps/common/RUMBLE',
    [string]$LoaderRoot,
    [string]$OutputDirectory = (Join-Path ([IO.Path]::GetTempPath()) 'RumbleCompatibility'),
    [switch]$Live,
    [string]$ExpectedScene,
    [ValidateRange(1,65535)][int]$ProbePort = 8777,
    [string]$UnityEditor
)

$ErrorActionPreference = 'Stop'
if ($ExpectedScene -and !$Live) { throw '-ExpectedScene requires -Live' }
$repo = Split-Path -Parent $PSScriptRoot
$GameRoot = (Resolve-Path -LiteralPath $GameRoot).Path
if (!$LoaderRoot) { $LoaderRoot = $GameRoot }
$LoaderRoot = (Resolve-Path -LiteralPath $LoaderRoot).Path
$loader = Join-Path $LoaderRoot 'MelonLoader'
$run = Join-Path ([IO.Path]::GetFullPath($OutputDirectory)) ((Get-Date -Format 'yyyyMMdd-HHmmss') + '-' + [guid]::NewGuid().ToString('N').Substring(0,8))
[void][IO.Directory]::CreateDirectory($run)
$results = [Collections.Generic.List[object]]::new()
$info = [ordered]@{ gameRoot = $GameRoot; loaderRoot = $LoaderRoot; utc = [DateTimeOffset]::UtcNow.ToString('o') }

function Record([string]$Step, [string]$Status, [string]$Detail) {
    $results.Add([ordered]@{ step = $Step; status = $Status; detail = $Detail })
    Write-Host ("{0,-8} {1,-28} {2}" -f $Status, $Step, $Detail)
}

function Run-Dotnet([string]$Label, [string[]]$Arguments, [string]$LogName) {
    $path = Join-Path $run $LogName
    & dotnet @Arguments *> $path
    if ($LASTEXITCODE -eq 0) {
        Record $Label 'Pass' $LogName
    } else {
        $why = (Select-String -LiteralPath $path -Pattern '\berror [A-Z]+\d+|unhandled exception|\bFAIL\b' |
            Select-Object -First 1).Line
        Record $Label 'Fail' ("$LogName  $why".TrimEnd())
    }
}

function Read-Probe([string]$Query) {
    $answer = Invoke-RestMethod -NoProxy -TimeoutSec 8 -Uri ("http://127.0.0.1:$ProbePort/" + $Query)
    if (!$answer.ok) { throw $answer.error }
    return $answer
}

$mods = @(
    @('Mixed Ownership', 'ParkFlight/Mod/ParkFlight.csproj', 'ParkFlight/ParkFlight.dll', 'ParkFlight/Checks/ParkFlight.Checks.csproj'),
    @('Flight Convenience', 'FlightConvenience/Mod/FlightConvenience.csproj', 'FlightConvenience/FlightConvenience.dll', 'FlightConvenience/Checks/Checks.csproj'),
    @('Stack Workshop', 'StackWorkshop/Mod/StackWorkshop.csproj', 'StackWorkshop/StackWorkshop.dll', 'StackWorkshop/Checks/StackWorkshop.Checks.csproj'),
    @('Volleyball', 'Volleyball/VolleyballBall/VolleyballBall.csproj', 'Volleyball/VolleyballCourt.dll', 'Volleyball/VolleyballMatchChecks/VolleyballMatchChecks.csproj'),
    @('Private Park Launcher', 'PrivateParkLauncher/PrivatePark.csproj', 'PrivateParkLauncher/RumblePrivateParkDev.dll', '')
)
if (Test-Path -LiteralPath (Join-Path $repo 'WristUiF/Mod/WristUiF.csproj')) {
    $mods += ,@('Wrist UiF', 'WristUiF/Mod/WristUiF.csproj', 'WristUiF/WristUiF.dll', '')
}

try {
    $player = Get-Item -LiteralPath (Join-Path $GameRoot 'UnityPlayer.dll')
    $info.unity = ($player.VersionInfo.ProductVersion -split ' ')[0]
    $native = Join-Path $GameRoot 'GameAssembly.dll'
    $info.gameAssemblySHA512 = (Get-FileHash -LiteralPath $native -Algorithm SHA512).Hash
    $meta = Join-Path $GameRoot 'RUMBLE_Data/il2cpp_data/Metadata/global-metadata.dat'
    $reader = [IO.BinaryReader]::new([IO.File]::OpenRead($meta))
    try {
        if ($reader.ReadUInt32().ToString('X8') -ne 'FAB11BAF') { throw 'Unrecognized IL2CPP metadata header' }
        $info.metadataVersion = $reader.ReadInt32()
    } finally { $reader.Dispose() }
    $appManifest = Join-Path (Split-Path -Parent (Split-Path -Parent $GameRoot)) 'appmanifest_890550.acf'
    if ((Test-Path -LiteralPath $appManifest) -and (Get-Content -Raw -LiteralPath $appManifest) -match '"buildid"\s+"(\d+)"') {
        $info.steamBuild = $Matches[1]
    }
    Record 'Game' 'Pass' "Unity $($info.unity), metadata $($info.metadataVersion), Steam $($info.steamBuild)"

    $cache = Join-Path $loader 'Dependencies/Il2CppAssemblyGenerator/Config.cfg'
    $bindings = Join-Path $loader 'Il2CppAssemblies'
    $fresh = (Test-Path -LiteralPath $cache) -and
        ((Get-Content -Raw -LiteralPath $cache) -match '(?m)^GameAssemblyHash\s*=\s*"([a-fA-F0-9]+)"') -and
        ($Matches[1] -eq $info.gameAssemblySHA512)
    foreach ($file in @('Il2CppRUMBLE.Runtime.dll','UnityEngine.CoreModule.dll','Il2Cppmscorlib.dll')) {
        if (!(Test-Path -LiteralPath (Join-Path $bindings $file))) { $fresh = $false }
    }
    if ($fresh) { Record 'Game bindings' 'Pass' 'Loader cache matches GameAssembly.dll' }
    else { Record 'Game bindings' 'Blocked' 'Missing or stale bindings. Run binding generation on this game build.' }

    # The projects reference both MelonLoader and installed mod dependencies beneath GameRoot.
    $references = $GameRoot
    if ($fresh -and $LoaderRoot -ne $GameRoot) {
        $references = Join-Path $run 'references'
        [void][IO.Directory]::CreateDirectory($references)
        [void](New-Item -ItemType Junction -Path (Join-Path $references 'MelonLoader') -Target $loader)
        [void](New-Item -ItemType Junction -Path (Join-Path $references 'Mods') -Target (Join-Path $GameRoot 'Mods'))
    }
    foreach ($mod in $mods) {
        $name, $project, $package, $suite = $mod
        $dll = [IO.Path]::GetFileNameWithoutExtension($package)
        if ($fresh) {
            Run-Dotnet "$name build" @('build',(Join-Path $repo $project),'-c','Release','--no-incremental',
                '--nologo','-v:q',"-p:GameRoot=$references",'-o',(Join-Path $run "build/$dll")) "$dll-build.log"
        } else { Record "$name build" 'Blocked' 'Needs current game bindings' }
        if ($suite) {
            if (!$fresh -and $dll -eq 'ParkFlight') { Record "$name checks" 'Blocked' 'These checks reference the installed game bindings' }
            else {
                Run-Dotnet "$name checks" @('run','--project',(Join-Path $repo $suite),'-c','Release',
                    "-p:GameRoot=$references") "$dll-checks.log"
            }
        }
    }

    $mapProject = Join-Path $repo 'Volleyball/Unity'
    $versionFile = Get-Content -Raw -LiteralPath (Join-Path $mapProject 'ProjectSettings/ProjectVersion.txt')
    $info.courtEditor = [regex]::Match($versionFile,'(?m)^m_EditorVersion:\s*(\S+)').Groups[1].Value
    if ($info.courtEditor -ne $info.unity) {
        Record 'Court authoring version' 'Review' "Court $($info.courtEditor), game $($info.unity). Verify the existing map in play."
    } else { Record 'Court authoring version' 'Pass' $info.courtEditor }
    if ($UnityEditor) {
        $editor = Get-Item -LiteralPath $UnityEditor
        if (($editor.VersionInfo.ProductVersion -split ' ')[0] -ne $info.unity) { throw "The supplied Unity Editor must match $($info.unity) for this map build" }
        $copy = Join-Path $run 'court-project'
        [void][IO.Directory]::CreateDirectory($copy)
        foreach ($dir in @('Assets','Packages','ProjectSettings')) { Copy-Item -LiteralPath (Join-Path $mapProject $dir) -Destination $copy -Recurse }
        $mapLog = Join-Path $run 'court-editor.log'
        $argsList = @('-batchmode','-nographics','-quit','-projectPath',('"' + $copy + '"'),'-buildTarget','Win64','-executeMethod','BuildVolleyball.Build','-logFile',('"' + $mapLog + '"'))
        $proc = Start-Process -FilePath $editor.FullName -ArgumentList $argsList -WindowStyle Hidden -PassThru -Wait
        $map = Join-Path $copy 'Build/volleyball.map'
        if ($proc.ExitCode -eq 0 -and (Test-Path -LiteralPath $map) -and (Select-String -Quiet -LiteralPath $mapLog -SimpleMatch 'VOLLEYBALL VERIFIED')) {
            Record 'Court bundle rebuild' 'Pass' $map
        } else { Record 'Court bundle rebuild' 'Fail' $mapLog }
    }

    if ($Live) {
        try {
            $games = @(Get-Process -Name RUMBLE -ErrorAction SilentlyContinue)
            if ($games.Count -ne 1 -or $games[0].Path -ne (Join-Path $GameRoot 'RUMBLE.exe')) { throw 'Start RUMBLE from the selected game installation' }
            $log = Get-Item -LiteralPath (Join-Path $loader 'Latest.log')
            if ($log.LastWriteTime -lt $games[0].StartTime) { throw 'Latest.log predates the current RUMBLE process' }
            $logText = Get-Content -Raw -LiteralPath $log.FullName
            foreach ($entry in @(@('Core::BasePath',$LoaderRoot),@('Game::ApplicationPath',(Join-Path $GameRoot 'RUMBLE.exe')))) {
                $line = [regex]::Match($logText,'(?im)' + [regex]::Escape($entry[0]) + ' = (.+)$')
                if (!$line.Success -or [IO.Path]::GetFullPath($line.Groups[1].Value.Trim()) -ne $entry[1]) { throw 'Startup log belongs to a different loader or game path' }
            }
            $info.startupLog = $log.FullName
            $loaded = @{}
            foreach ($match in [regex]::Matches($logText,"(?im)Melon Assembly loaded: '[^'\r\n]*[\\/]Mods[\\/]([^'\\/]+\.dll)'\s*\[[^\]\r\n]+\]\s*SHA256 Hash: '([A-F0-9]{64})'")) {
                $loaded[$match.Groups[1].Value] = $match.Groups[2].Value
            }
            $info.loadedModSHA256 = $loaded
            foreach ($mod in $mods) {
                $fileName = Split-Path $mod[2] -Leaf
                $installed = Join-Path (Join-Path $LoaderRoot 'Mods') $fileName
                if (!$loaded.ContainsKey($fileName)) { Record "$($mod[0]) DLL" 'Untested' 'Absent from this startup log'; continue }
                if ((Test-Path -LiteralPath $installed) -and (Test-Path -LiteralPath (Join-Path $repo $mod[2])) -and
                    $loaded[$fileName] -eq (Get-FileHash -LiteralPath $installed).Hash -and
                    $loaded[$fileName] -eq (Get-FileHash -LiteralPath (Join-Path $repo $mod[2])).Hash) {
                    Record "$($mod[0]) DLL" 'Pass' 'Packaged, installed and loaded hashes match. Gameplay needs a feature test.'
                } else { Record "$($mod[0]) DLL" 'Review' 'Packaged, installed and loaded files differ' }
            }
            $probeDll = Join-Path $LoaderRoot 'Mods/RumbleProbe.dll'
            if (!(Test-Path -LiteralPath $probeDll) -or $loaded['RumbleProbe.dll'] -ne (Get-FileHash -LiteralPath $probeDll).Hash) { throw 'Current startup log does not identify the installed Probe DLL' }
            $status = (Read-Probe 'status').result
            $scenes = @($status.scenes | Where-Object isLoaded | ForEach-Object name)
            if (!$scenes.Count) { throw 'Probe reported no loaded scenes' }
            Record 'Probe status' 'Pass' ("$($status.version) in " + ($scenes -join ', '))
            if ($ExpectedScene) {
                if ($ExpectedScene -notin $scenes) { throw "Expected $ExpectedScene. Probe sees $($scenes -join ', ')." }
                Record 'Expected scene' 'Pass' $ExpectedScene
            }
            $cams = @((Read-Probe 'find?type=UnityEngine.Camera').result | Where-Object { $_.'$handle' })
            if (!$cams.Count) { throw 'Probe returned no Unity camera handles' }
            $cam = $cams[0]
            $enabled = (Read-Probe ("get?handle=" + $cam.'$handle' + '&member=enabled')).result
            if ($enabled -isnot [bool]) { throw 'Camera.enabled did not return a Boolean' }
            Record 'Probe object read' 'Pass' "$($cam.'$name') enabled=$enabled"
            if ($ExpectedScene -eq 'Gym') {
                $board = (Read-Probe 'find?name=MatchConsole').result | Where-Object { $_.'$name' -ceq 'MatchConsole' } | Select-Object -First 1
                if (!$board.'$handle') { throw 'Gym MatchConsole was absent' }
                $handle = $board.'$handle'
                $active = (Read-Probe "get?handle=$handle&member=activeInHierarchy").result
                $tree = (Read-Probe "tree?handle=$handle&depth=0").result
                $types = (Read-Probe "components?handle=$handle").result | ForEach-Object { $_.'$type' }
                if ($active -ne $true -or 'Il2CppRUMBLE.Environment.Matchmaking.MatchmakeConsole' -notin $types) { throw 'Gym MatchConsole was inactive or missing its matchmaking component' }
                Record 'Gym spawn area' 'Pass' "Active MatchConsole, $($tree.childCount) children, matchmaking component present"
            }
            $explorer = 'UnityExplorer.ML.IL2CPP.CoreCLR.dll'
            if (Test-Path -LiteralPath (Join-Path $LoaderRoot "Mods/$explorer")) {
                $uiErrors = [regex]::Matches($logText,'(?im)Exception invoking update method for com\.sinai\.unityexplorer').Count
                $uiReady = $logText -match '(?im)\[UnityExplorer\] UnityExplorer [\d.]+ \(IL2CPP\) initialized\.'
                $uiObject = @((Read-Probe 'find?name=com.sinai.unityexplorer_Root').result | Where-Object { $_.'$name' -ceq 'com.sinai.unityexplorer_Root' })
                if ($loaded[$explorer] -eq (Get-FileHash -LiteralPath (Join-Path $LoaderRoot "Mods/$explorer")).Hash -and $uiReady -and !$uiErrors -and $uiObject.Count) {
                    Record 'UnityExplorer' 'Pass' 'Installed DLL hash matches startup, initialization completed, UI root exists, zero logged update exceptions'
                } else { Record 'UnityExplorer' 'Fail' "Initialization=$uiReady, UI roots=$($uiObject.Count), logged update exceptions=$uiErrors" }
            }
            $errors = [regex]::Matches($logText,'(?im)^\[[^\r\n\]]+\]\s+\[ERROR\]\s+\[([^\r\n\]]+)\]\s+([^\r\n]+)')
            foreach ($group in ($errors | Group-Object { $_.Groups[1].Value })) {
                Record "$($group.Name) startup log" 'Review' "$($group.Count) error entries. First: $($group.Group[0].Groups[2].Value)"
            }
        } catch { Record 'Live inspection' 'Fail' $_.Exception.Message }
    }
} catch {
    Record 'Pipeline' 'Fail' $_.Exception.Message
} finally {
    $report = Join-Path $run 'report.json'
    [ordered]@{ environment = $info; checks = $results } | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath $report -Encoding utf8
    Write-Host "Report written to $report"
}
if (@($results | Where-Object { $_.status -in 'Fail','Blocked' }).Count) { exit 1 }
