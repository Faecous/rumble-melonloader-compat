#requires -Version 5.1
param([Parameter(Mandatory)][string]$GameRoot)
$ErrorActionPreference = 'Stop'
$root = (Resolve-Path -LiteralPath $GameRoot).Path.TrimEnd('\','/')
$lines = @(Get-Content -LiteralPath (Join-Path $root 'MelonLoader/Latest.log'))
$pattern = 'RUMBLE verified UnityExplorer and UniverseLib for this launch\. Explorer: (.+?\.dll)\. UniverseLib: (.+?\.dll)\.$'
$selection = @($lines | Select-String -Pattern $pattern)
if ($selection.Count -ne 1) { throw 'Expected one successful Explorer and UniverseLib selection in the game log.' }
$hashes = @('900474FEF3A032210BB8C79E175818F240E75B8FB89FC73E51C7B699676AA916','C7020555807FE90A4CD14262F32278E3B3559319632564AEC9486D2721372306')
for ($i = 0; $i -lt $hashes.Count; $i++) {
    $path = $selection[0].Matches[0].Groups[$i+1].Value
    $expected = $hashes[$i]
    if (!([IO.Path]::GetFullPath($path)).StartsWith($root+'\',[StringComparison]::OrdinalIgnoreCase)) { throw "Selected a path outside this game: $path" }
    if ((Get-FileHash -LiteralPath $path).Hash -ne $expected) { throw "Selected file differs from the tested build: $path" }
    if (@($lines | Select-String -SimpleMatch "SHA256 Hash: '$expected'").Count -ne 1) { throw "Expected one loaded assembly with the verified hash: $path" }
}
if (@($lines -match '\]\s+UnityExplorer v4\.13\.1\s*$').Count -ne 1 -or
    !($lines -match '\[UnityExplorer\] UnityExplorer 4\.13\.1 \(IL2CPP\) initialized\.')) { throw 'Expected one fully initialized UnityExplorer mod.' }
Write-Output 'Verified both loaded DLL hashes, the installed paths and one initialized Explorer.'
