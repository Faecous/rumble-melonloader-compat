#requires -Version 7.2
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$GameRoot,
    [Parameter(Mandatory)][string]$ResultFile,
    [string]$DownloadCache,
    [string]$RestoreName
)

$ErrorActionPreference = 'Stop'
$GameRoot = (Resolve-Path -LiteralPath $GameRoot).Path.TrimEnd('\')
$compatibility = Split-Path -Parent $PSScriptRoot
$installer = Join-Path $compatibility 'RumblePatch.ps1'
$restore = Join-Path $compatibility 'Install-Rumble06Profile.ps1'
$backups = Join-Path $GameRoot 'backups for rollback'
$registryPath = 'Software\Wine\AppDefaults\RUMBLE.exe\DllOverrides'
$desired = 'native,builtin'

function Get-VersionOverride {
    $key = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey($registryPath)
    if ($null -eq $key) { return $null }
    try {
        if ('version' -notin $key.GetValueNames()) { return $null }
        if ($key.GetValueKind('version') -ne [Microsoft.Win32.RegistryValueKind]::String) {
            throw 'The RUMBLE version.dll override has an unexpected registry type.'
        }
        return $key.GetValue('version')
    } finally { $key.Dispose() }
}

function Set-VersionOverride($Value) {
    $hkcu = [Microsoft.Win32.Registry]::CurrentUser
    if ($null -eq $Value) {
        $key = $hkcu.OpenSubKey($registryPath,$true)
        if ($null -ne $key) {
            try { $key.DeleteValue('version',$false) } finally { $key.Dispose() }
        }
    } else {
        $key = $hkcu.CreateSubKey($registryPath)
        try { $key.SetValue('version',$Value,[Microsoft.Win32.RegistryValueKind]::String) } finally { $key.Dispose() }
    }
    if ((Get-VersionOverride) -cne $Value) { throw 'Could not verify the RUMBLE version.dll override in Proton.' }
}

# A prefix has one RUMBLE app override even when the Steam library is moved.
$lock = [Threading.Mutex]::new($false,'Local\RumbleProtonPatch-890550')
try { $locked = $lock.WaitOne(0) } catch [Threading.AbandonedMutexException] { $locked = $true }
if (!$locked) { $lock.Dispose(); throw 'A RUMBLE Proton install or restore is already running.' }
try {
    $before = Get-VersionOverride
    if ($RestoreName) {
        if ($RestoreName -cnotmatch '^steam06-[0-9]{8}-[0-9]{6}-[a-fA-F0-9]{8}(-import-[a-fA-F0-9]{32})?$') { throw 'Use the dated backup folder name.' }
        $backup = Join-Path $backups $RestoreName
        $path = Join-Path $backup 'proton-override.json'
        $record = $null
        if ([IO.File]::Exists($path)) {
            $record = Get-Content -Raw -LiteralPath $path | ConvertFrom-Json
            if ($record.appId -ne 890550 -or $record.after -cne $desired -or !$record.PSObject.Properties['before'] -or
                ($null -ne $record.before -and $record.before -isnot [string])) { throw 'Invalid Proton rollback receipt.' }
            if ($before -cne $desired -and $before -cne $record.before) { throw 'The RUMBLE Wine override was changed after installation. Restore it to its recorded value before rollback.' }
        }
        & $restore -GameRoot $GameRoot -RestoreBackup $backup
        if ($null -ne $record) { Set-VersionOverride $record.before }
        [IO.File]::WriteAllText($ResultFile,'restored')
        return
    }

    # The Windows Cpp2IL host inherits the Linux user's environment through Proton.
    # Let .NET use the prefix's %TEMP%\.net when the inherited cache is a Unix path.
    if ($env:DOTNET_BUNDLE_EXTRACT_BASE_DIR -like '/*' -and
        ![IO.Path]::IsPathFullyQualified($env:DOTNET_BUNDLE_EXTRACT_BASE_DIR)) {
        $env:DOTNET_BUNDLE_EXTRACT_BASE_DIR = $null
        Write-Host 'Unpacking the Windows reader in the Proton temporary folder.'
    }
    $backup = $null
    & $installer -GameRoot $GameRoot -DownloadCache $DownloadCache -Proton 6>&1 | ForEach-Object {
        if ($_ -is [System.Management.Automation.InformationRecord]) {
            $message = $_.MessageData.ToString()
            if ($message -ne 'Installed. Close this window and press Play in Steam.') { Write-Host $message }
            return
        }
        if ($_ -is [string] -and $_ -match '^Installed and verified [0-9]+ changed files\. Backup: (.+)$') {
            $backup = [IO.Path]::GetFullPath($Matches[1])
        }
        Write-Output $_
    }
    if (!$backup -or [IO.Path]::GetDirectoryName($backup) -ne $backups -or ![IO.File]::Exists((Join-Path $backup 'receipt.json'))) {
        throw 'Could not locate the file rollback receipt. The Proton setting was not changed.'
    }

    if (($before -replace '\s','') -notin @('native,builtin','native','n,b','n')) {
        try {
            if ((Get-VersionOverride) -cne $before) { throw 'The RUMBLE Wine override changed during installation.' }
            $record = [ordered]@{appId=890550; before=$before; after=$desired}
            $temp = Join-Path $backup 'proton-override.tmp'
            [IO.File]::WriteAllText($temp,($record | ConvertTo-Json))
            [IO.File]::Move($temp,(Join-Path $backup 'proton-override.json'))
            Set-VersionOverride $desired
        } catch {
            if ((Get-VersionOverride) -ceq $desired) { Set-VersionOverride $before }
            & $restore -GameRoot $GameRoot -RestoreBackup $backup
            throw
        }
    }
    [IO.File]::WriteAllText($ResultFile,'installed')
} finally {
    $lock.ReleaseMutex()
    $lock.Dispose()
}
