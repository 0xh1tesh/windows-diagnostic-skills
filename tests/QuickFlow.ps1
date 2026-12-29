# End-to-end test with fake Windows settings and collection. Real validation, no live reads.
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot
$sandbox = Join-Path ([IO.Path]::GetTempPath()) ("Quick Start flow " + [guid]::NewGuid().ToString('N'))
$quick = Join-Path $sandbox 'skills/quick-start-optimize'
$core = Join-Path $sandbox 'skills/windows-pc-diagnostics/scripts'
$entry = Join-Path $quick 'scripts/Check.ps1'
$files = @('skills/quick-start-optimize/scripts/Check.ps1')
foreach ($name in 'Guide','Result','SessionFix','Offer') { $files += "skills/quick-start-optimize/scripts/$name.ps1" }
foreach ($name in 'Contract','Evidence','Read-Report','Findings') { $files += "skills/windows-pc-diagnostics/scripts/$name.ps1" }
$script:checks = 0
function Check($ok,$why) {
    if (!$ok) { throw "Quick Start flow failed - $why" }
    $script:checks++
}
try {
    [void][IO.Directory]::CreateDirectory("$quick/scripts")
    [void][IO.Directory]::CreateDirectory($core)
    foreach ($path in $files) { Copy-Item -LiteralPath "$root/$path" -Destination "$sandbox/$path" }
    Set-Content -LiteralPath "$quick/scripts/Windows.ps1" -Encoding Ascii -Value @'
function Get-ActivePreference($Setting) { $fixture.reads++; $fixture.current }
function Get-SavedPreference($Setting) { $fixture.saved }
function Set-ActivePreference($Setting,$Value) { $fixture.writes++; $fixture.current=$Value }
'@
    Set-Content -LiteralPath "$core/Collect.ps1" -Encoding Ascii -Value @'
param($Mode,$Window,$Seconds,[switch]$IncludeAppNames)
. "$PSScriptRoot/Evidence.ps1"
. "$PSScriptRoot/Findings.ps1"
$fixture.calls++
$fixture.mode=$Mode
$fixture.names=[bool]$IncludeAppNames
$fixture.window=$Window
$fixture.seconds=[int]$Seconds
if ($fixture.failure) { throw 'CANARY raw failure' }
$start=[datetime]::UtcNow.AddSeconds(-6)
$items = @()
if ($Mode -eq 'Desktop') {
    $items += New-Observation -Id desktop.menu_delay_ms -Source 'Registry setting' -Value 400 -Unit ms
    $items += New-Observation -Id desktop.animations -Source 'Registry setting' -Value $true -Unit bool
}
if ($Mode -eq 'Reliability') {
    $items += New-Observation -Id reliability.app_crashes -Source 'Windows event log' -Unit count -Value 1
    $items += New-Observation -Id reliability.crashes_unattributed -Source 'Windows event log' -Unit count -Value 0
    $items += New-Observation -Id reliability.crash_groups -Source 'Windows event log' -Unit apps -Value @(
        [pscustomobject]@{name='Closed.exe';crashes=1;lastAgeSeconds=100}
    )
    $items += New-Observation -Id reliability.app_hangs -Source 'Windows event log' -Unit count -Value 3
    $items += New-Observation -Id reliability.hangs_unattributed -Source 'Windows event log' -Unit count -Value 0
    $items += New-Observation -Id reliability.hang_groups -Source 'Windows event log' -Unit apps -Value @(
        [pscustomobject]@{name='Paused.exe';hangs=3;lastAgeSeconds=120}
    )
    $items += New-Observation -Id device -Source Worker -Status denied
} elseif ($Mode -eq 'Storage') {
    $items += New-Observation -Id free_gib -Source DriveInfo -Value 80 -Unit GiB
    $items += New-Observation -Id free_percent -Source DriveInfo -Value 45 -Unit percent
    $items += New-Observation -Id disk_health -Source MSFT_Disk -Value warning
    $items += New-Observation -Id disk_mapping -Source Storage -Status skipped
} else {
    $items += New-Observation -Id sample_start -Source Stopwatch -Value ([datetimeoffset]$start).ToUnixTimeMilliseconds() -Unit unix_ms
    $items += New-Observation -Id sample_seconds -Source Sampling -Value @(1,2,3) -Unit s
    $items += New-Observation -Id available_mib -Source Sampling -Value @(4500,4000,1500) -Unit MiB
    if ($Mode -ne 'Memory') {
        $items += New-Observation -Id cpu_percent -Source Sampling -Value @(10,18,52) -Unit percent
        $app=[pscustomobject]@{name='TestBrowser';samples=3;avgCpuPercent=8;peakCpuPercent=22;peakPrivateMiB=755;peakProcesses=5}
        $items += New-Observation -Id application.leaders -Source Sampling -Value @($app) -Unit applications
    }
}
$findings=@(Get-Findings $items)
if ($findings.Count) { $findings[0].summary='CANARY hostile advice' }
[pscustomobject]@{
    schemaVersion=4; observations=$items; findings=$findings; changes=@()
    run=@{target='local_windows';startedUtc=$start.ToString('o');osBuild=26300;powerShell='5.1';elevated=$false;
        mode=$Mode;window=$Window;requestedSeconds=[int]$Seconds;durationSeconds=6;status='partial'}
} | ConvertTo-Json -Depth 8 -Compress
'@
    $fixture = @{current=400;saved=400;calls=0;reads=0;writes=0}
    foreach ($access in 'Review','Guided','Full') {
        $preview = & $entry -Focus Cpu -Access $access
        Check (!$fixture.calls -and !$fixture.reads -and !$fixture.writes) "preview is inert for $access"
    }
    $text = (& $entry -Focus Ram -Run | Out-String)
    Check ($fixture.calls -eq 1 -and $fixture.mode -eq 'Load' -and !$fixture.names -and $text -notmatch 'TestBrowser' -and $text -match '755') 'anonymous app start'
    $text = (& $entry -Focus Apps -Run | Out-String)
    Check ($fixture.calls -eq 2 -and $text -match 'CPU ranking' -and $text -match 'RAM ranking' -and $text -notmatch 'TestBrowser') 'both rankings in one private sample'
    $text = (& $entry -Focus Ram -Access Review -Workload -IncludeAppNames -Run | Out-String)
    Check ($fixture.names -and $fixture.seconds -eq 30 -and $text -match 'TestBrowser' -and $fixture.window -eq 'Workload') 'explicit names and ordinary workload'
    $text = (& $entry -Focus Switching -Access Full -Workload -Run | Out-String)
    Check ($fixture.seconds -eq 30 -and !$fixture.names -and !$fixture.writes -and $text -notmatch 'TestBrowser') 'full access does not imply names or authority to write'
    $text = (& $entry -Focus Memory -Access Full -Run | Out-String)
    Check ($fixture.mode -eq 'Memory' -and !$fixture.names -and !$fixture.writes) 'no scope expansion'
    $text = (& $entry -Focus Space -Run | Out-String)
    Check ($text -match 'URGENT' -and $text -notmatch 'CANARY' -and !$fixture.reads -and !$fixture.writes) 'urgent stop and recompute advice'
    $text = (& $entry -Focus Menus -Access Review -Run | Out-String)
    Check (!$fixture.reads -and !$fixture.writes -and $text -notmatch 'Proposal:') 'review stops before an offer'
    $text = (& $entry -Focus Menus -Access Full -Run | Out-String)
    Check ($fixture.reads -and !$fixture.writes -and $text -match '400.*200' -and $text -match 'Undo') 'agent receives a proposal only'
    $fixture.current = 350
    $text = (& $entry -Focus Menus -Run | Out-String)
    Check (!$fixture.writes -and $text -notmatch 'Apply this|Proposal:' -and $text -match 'differ|mismatch') 'active preference differs'
    $fixture.current=1; $fixture.saved=1
    $text = (& $entry -Focus Motion -Run | Out-String)
    Check (!$fixture.writes -and $text -match 'WindowMotion' -and $text -match 'Undo') 'motion proposal'
    $text = & $entry -Focus Hangs -Access Review -IncludeAppNames -Run | Out-String
    Check ($text -match 'Paused.exe.*3 of 3 hangs' -and $text -notmatch 'Closed.exe|CANARY|Next:' -and !$fixture.seconds) 'hangs only, no crash names or supplied advice'
    $text = & $entry -Focus Failures -Access Full -Run | Out-String
    Check ($text -match '1 of 1 crashes' -and $text -match '3 of 3 hangs' -and $text -notmatch '\.exe|CANARY') 'incident repeat drops names even with full permissions'
    $fixture.failure=$true
    $private = $false
    try { & $entry -Focus Cpu -Run | Out-Null } catch { $private = $_.Exception.Message -notmatch 'CANARY' }
    Check ($private -and !$fixture.writes) 'no raw failure'
} finally {
    foreach ($path in ($files + 'skills/quick-start-optimize/scripts/Windows.ps1' + 'skills/windows-pc-diagnostics/scripts/Collect.ps1')) {
        $item = Join-Path $sandbox $path
        if (Test-Path -LiteralPath $item) { Remove-Item -LiteralPath $item }
    }
    foreach ($item in "$quick/scripts",$quick,$core,"$sandbox/skills/windows-pc-diagnostics","$sandbox/skills",$sandbox) {
        if (Test-Path -LiteralPath $item) { [IO.Directory]::Delete($item, $false) }
    }
}
Write-Output "Quick Start flow passed $script:checks checks ($($PSVersionTable.PSVersion))."
