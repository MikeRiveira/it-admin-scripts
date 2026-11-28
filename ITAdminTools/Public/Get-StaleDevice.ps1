function Get-StaleDevice {
    <#
    .SYNOPSIS
        Lists Entra ID devices that have not checked in for a while.

    .DESCRIPTION
        Stale device objects clutter Intune and Conditional Access reports and can hide machines
        that left the building. Each row has the device, its OS, how many days since it last
        signed in, and whether it is still enabled. Oldest first. Read-only.

        Needs: Connect-MgGraph -Scopes 'Device.Read.All'

    .PARAMETER Days
        Devices with no sign-in for this many days or more are returned. Default 90.

    .PARAMETER NameLike
        Only devices whose name matches this wildcard, e.g. 'HPK-*' for one store's prefix.

    .EXAMPLE
        Get-StaleDevice -Days 60 -NameLike 'SVF-*' | Format-Table
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [ValidateRange(1, 3650)]
        [int] $Days = 90,

        [string] $NameLike = '*',

        [datetime] $Now = (Get-Date).ToUniversalTime()
    )

    $devices = Get-MgDevice -All -Property 'id', 'displayName', 'operatingSystem', 'approximateLastSignInDateTime', 'accountEnabled', 'trustType'

    $rows = foreach ($device in $devices) {
        if ($device.DisplayName -notlike $NameLike) { continue }
        $last = $device.ApproximateLastSignInDateTime
        $idle = if ($last) { [int]($Now - ([datetime]$last).ToUniversalTime()).TotalDays } else { $null }
        if ($null -ne $idle -and $idle -lt $Days) { continue }
        [pscustomobject]@{
            Device          = $device.DisplayName
            OperatingSystem = $device.OperatingSystem
            DaysSinceSignIn = $idle
            LastSignIn      = $last
            Enabled         = [bool]$device.AccountEnabled
            JoinType        = $device.TrustType
        }
    }
    # Devices that never signed in sort first, then the longest idle.
    $rows | Sort-Object -Property @{ Expression = { if ($null -eq $_.DaysSinceSignIn) { [int]::MaxValue } else { $_.DaysSinceSignIn } }; Descending = $true }, Device
}
