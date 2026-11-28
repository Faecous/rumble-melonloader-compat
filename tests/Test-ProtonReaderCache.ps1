#requires -Version 7.2
# Run with PowerShell 7 for Windows, including under Proton.
$ErrorActionPreference = 'Stop'
if (!$IsWindows) { throw 'This test needs the Windows path rules used by the bundled PowerShell runner.' }
$temp = [IO.Path]::TrimEndingDirectorySeparator([IO.Path]::GetFullPath([IO.Path]::GetTempPath()))
$root = Join-Path $temp ('RumbleReaderCacheTest-' + [guid]::NewGuid().ToString('N'))
$proton = Join-Path $root 'Compatibility/Proton'
$original = $env:DOTNET_BUNDLE_EXTRACT_BASE_DIR
try {
    [void][IO.Directory]::CreateDirectory($proton)
    Copy-Item -LiteralPath (Join-Path $PSScriptRoot '../Compatibility/Proton/Run-Patch.ps1') -Destination $proton
    # Capture the environment at the real install boundary, before any game or registry writes.
    [IO.File]::WriteAllText((Join-Path $root 'Compatibility/RumblePatch.ps1'), @'
param($GameRoot, $DownloadCache, [switch]$Proton)
[IO.File]::WriteAllText((Join-Path $GameRoot 'observed.txt'), [string]$env:DOTNET_BUNDLE_EXTRACT_BASE_DIR)
throw 'Reader cache captured'
'@)
    foreach ($inherited in @('/home/tester/.cache/dotnet_bundle_extract', 'D:\Private Cache', '//server/share/cache', '')) {
        $env:DOTNET_BUNDLE_EXTRACT_BASE_DIR = $inherited
        try {
            & (Join-Path $proton 'Run-Patch.ps1') -GameRoot $root -ResultFile (Join-Path $root 'status')
            throw 'Expected the capture installer to stop.'
        } catch {
            if ($_.Exception.Message -cne 'Reader cache captured') { throw }
        }
        $expected = if ($inherited -ceq '/home/tester/.cache/dotnet_bundle_extract') { '' } else { $inherited }
        if ([IO.File]::ReadAllText((Join-Path $root 'observed.txt')) -cne $expected) {
            throw "Unexpected reader cache for inherited value '$inherited'."
        }
    }
    Write-Output 'Passed the Unix path, Windows drive, UNC and default reader cache cases.'
} finally {
    $env:DOTNET_BUNDLE_EXTRACT_BASE_DIR = $original
    if ([IO.Directory]::Exists($root)) {
        $fixture = Get-Item -LiteralPath $root
        if ($fixture.Parent.FullName -eq $temp -and $fixture.Name -match '^RumbleReaderCacheTest-[a-f0-9]{32}$' -and
            !($fixture.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
            [IO.Directory]::Delete($fixture.FullName, $true)
        }
    }
}
