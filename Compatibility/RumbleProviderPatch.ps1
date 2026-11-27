#requires -Version 5.1
function Write-RumbleProviderDll {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Original,
        [Parameter(Mandatory)][string]$Destination,
        [Parameter(Mandatory)][string]$Recipe,
        [Parameter(Mandatory)][string]$ExpectedInput,
        [Parameter(Mandatory)][string]$ExpectedOutput
    )
    $ErrorActionPreference = 'Stop'
    $delta = Get-Content -Raw -LiteralPath $Recipe | ConvertFrom-Json
    if ($delta.inputSha256 -cne $ExpectedInput -or $delta.outputSha256 -cne $ExpectedOutput) {
        throw "The compatibility data for $Original does not match this release."
    }
    $originalBytes = [IO.File]::ReadAllBytes($Original)
    $digest = [Security.Cryptography.SHA256]::Create()
    try {
        $inputHash = [BitConverter]::ToString($digest.ComputeHash($originalBytes)).Replace('-', '')
        if ($inputHash -ne $ExpectedInput) { throw "The installed DLL changed during preparation: $Original" }
        $result = New-Object byte[] ([int]$delta.outputLength)
        $position = 0
        foreach ($chunk in $delta.chunks) {
            if ($null -ne $chunk.literal) {
                $bytes = [Convert]::FromBase64String($chunk.literal)
                $offset = 0
                $count = $bytes.Length
            } else {
                $bytes = $originalBytes
                $offset = [int]$chunk.sourceOffset
                $count = [int]$chunk.length
            }
            if ($count -le 0 -or $offset -lt 0 -or $count -gt $bytes.Length - $offset -or
                $count -gt $result.Length - $position) { throw "Invalid patch range in $Recipe" }
            [Buffer]::BlockCopy($bytes, $offset, $result, $position, $count)
            $position += $count
        }
        if ($position -ne $result.Length -or
            [BitConverter]::ToString($digest.ComputeHash($result)).Replace('-', '') -ne $ExpectedOutput) {
            throw "The prepared DLL failed its release checksum: $Destination"
        }
        # The caller stages this file alongside its install receipt before replacing the installed DLL.
        $output = [IO.File]::Open($Destination, [IO.FileMode]::CreateNew, [IO.FileAccess]::Write, [IO.FileShare]::None)
        try { $output.Write($result, 0, $result.Length) } finally { $output.Dispose() }
    } finally { $digest.Dispose() }
}
