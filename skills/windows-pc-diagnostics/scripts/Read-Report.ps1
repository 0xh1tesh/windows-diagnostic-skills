# Read one JSON document from the pipeline. This path never calls a Windows provider.
#Requires -Version 5.1
[CmdletBinding()]
param([Parameter(Mandatory, ValueFromPipeline)][string]$Json, [switch]$IncludeAppNames)
begin {
    $ErrorActionPreference = 'Stop'
    . "$PSScriptRoot/Evidence.ps1"
    . "$PSScriptRoot/Contract.ps1"
    . "$PSScriptRoot/Findings.ps1"
    $buffer = [Text.StringBuilder]::new()
}
process {
    if ($buffer.Length + $Json.Length -gt 262144) { throw 'Report exceeds 256 Ki characters.' }
    [void]$buffer.AppendLine($Json)
}
end {
    try {
        $report = ConvertFrom-Json -InputObject $buffer.ToString()
        Assert-Report $report -IncludeAppNames:$IncludeAppNames
        ConvertTo-Json -InputObject $report -Depth 8 -Compress
    } catch {
        throw 'Invalid or incompatible diagnostic report. Request the original schema 1 through 4 JSON with intact evidence links.'
    }
}
