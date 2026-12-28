function Get-VolumeMetrics($Drive, $Size, $Free) {
    if ($Drive -notmatch '^[A-Za-z]:$' -or $Size -le 0 -or $null -eq $Free -or
        $Free -lt 0 -or $Free -gt $Size) { return }
    [ordered]@{
        system_drive = $Drive
        size_gib = [math]::Round($Size / 1GB, 2)
        free_gib = [math]::Round($Free / 1GB, 2)
        free_percent = [math]::Round(100.0 * $Free / $Size, 2)
    }
}

function Get-VolumeEvidence {
    $drive = [Environment]::SystemDirectory.Substring(0,2)
    $volume = [IO.DriveInfo]::new($drive)
    $metrics = Get-VolumeMetrics $drive $volume.TotalSize $volume.TotalFreeSpace
    if ($null -eq $metrics) {
        New-Observation -Id volume -Source DriveInfo -Status failed
        return
    }
    New-Observation -Id system_drive -Source DriveInfo -Value $metrics.system_drive -Unit drive
    New-Observation -Id size_gib -Source DriveInfo -Value $metrics.size_gib -Unit GiB
    New-Observation -Id free_gib -Source DriveInfo -Value $metrics.free_gib -Unit GiB
    New-Observation -Id free_percent -Source DriveInfo -Value $metrics.free_percent -Unit percent
}

function Get-StorageEvidence {
    $drive = [Environment]::SystemDirectory.Substring(0,2)
    # Device numbers alone cannot reliably identify a physical disk on pooled storage.
    $ns = 'root/Microsoft/Windows/Storage'
    $options = @{Namespace=$ns; OperationTimeoutSec=2; ErrorAction='Stop'}
    try {
        $parts = @(Get-CimInstance @options -ClassName MSFT_Partition -Filter "DriveLetter='$($drive[0])'" -Property DiskNumber)
        $disk = $null
        if ($parts.Count -eq 1 -and $null -ne $parts[0].DiskNumber) {
            $disk = Get-CimInstance @options -ClassName MSFT_Disk -Filter "Number=$($parts[0].DiskNumber)" -Property UniqueId,HealthStatus
        }
        $health = @{0='healthy';1='warning';2='unhealthy'}
        $state = $null
        if ($null -ne $disk.HealthStatus) { $state = $health[[int]$disk.HealthStatus] }
        New-Observation -Id disk_health -Source MSFT_Disk -Value $state
        $media = $null
        if (-not [string]::IsNullOrWhiteSpace($disk.UniqueId)) {
            $matchesById = @(Get-CimInstance @options -ClassName MSFT_PhysicalDisk -Property UniqueId,MediaType |
                Where-Object { $_.UniqueId -eq $disk.UniqueId })
            if ($matchesById.Count -eq 1) {
                $media = @{3='hdd';4='ssd';5='scm'}[[int]$matchesById[0].MediaType]
            }
        }
        New-Observation -Id disk_media -Source MSFT_PhysicalDisk -Value $media
    } catch {
        New-Observation -Id disk_mapping -Source Storage -Status (Get-ProbeStatus $_)
    }
}

function Get-MaintenanceEvidence {
    $drive = [Environment]::SystemDirectory.Substring(0,2)
    $filter = @{LogName='Application'; ProviderName='Microsoft-Windows-Defrag'; Id=258; StartTime=(Get-Date).AddDays(-90)}
    try {
        $events = Get-WinEvent -FilterHashtable $filter -MaxEvents 64 -ErrorAction Stop
        foreach ($event in $events) {
            if ($event.Properties.Count -ge 2 -and [string]$event.Properties[1].Value -like "*($drive)") {
                $age = [math]::Max(0.0, ((Get-Date) - $event.TimeCreated).TotalDays)
                New-Observation -Id optimization_age_days -Source Defrag258 -Value ([math]::Round($age,1)) -Unit days
                return
            }
        }
    } catch {
        if ($_.FullyQualifiedErrorId -notlike 'NoMatchingEventsFound*') {
            New-Observation -Id optimization_age_days -Source Defrag258 -Status (Get-ProbeStatus $_)
            return
        }
    }
    New-Observation -Id optimization_age_days -Source Defrag258 -Status unsupported
}
