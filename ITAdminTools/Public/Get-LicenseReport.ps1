function Get-LicenseReport {
    <#
    .SYNOPSIS
        Finds Microsoft 365 licenses you are paying for but not using.

    .DESCRIPTION
        Returns two kinds of rows:

        - Sku rows: every license type in the tenant with purchased, assigned and unassigned seats.
        - User rows: licensed users who are probably wasting a seat, because the account is disabled
          or has not signed in for -InactiveDays days.

        Read-only. Needs a Microsoft Graph connection with these scopes:
        Connect-MgGraph -Scopes 'Organization.Read.All','User.Read.All','AuditLog.Read.All'
        (sign-in activity needs Entra ID P1 or higher; without it, only disabled accounts are flagged).

    .PARAMETER InactiveDays
        A licensed user with no sign-in for this many days is flagged. Default 60.

    .EXAMPLE
        Get-LicenseReport | Where-Object RowType -eq 'Sku' | Format-Table

    .EXAMPLE
        Get-LicenseReport -InactiveDays 90 | Where-Object RowType -eq 'User' | Export-Csv unused-licenses.csv -NoTypeInformation
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [ValidateRange(1, 365)]
        [int] $InactiveDays = 60,

        [datetime] $Now = (Get-Date).ToUniversalTime()
    )

    $skus = @(Get-MgSubscribedSku -All)
    $skuNames = @{}
    foreach ($sku in $skus) {
        $skuNames[[string]$sku.SkuId] = $sku.SkuPartNumber
        $purchased = [int]$sku.PrepaidUnits.Enabled
        $assigned = [int]$sku.ConsumedUnits
        [pscustomobject]@{
            RowType    = 'Sku'
            Sku        = $sku.SkuPartNumber
            Purchased  = $purchased
            Assigned   = $assigned
            Unassigned = [math]::Max(0, $purchased - $assigned)
            User       = $null
            Reason     = if ($purchased -gt $assigned) { "$($purchased - $assigned) seat(s) paid for and unassigned" } else { $null }
        }
    }

    $users = Get-MgUser -All -Property 'id', 'displayName', 'userPrincipalName', 'accountEnabled', 'assignedLicenses', 'signInActivity'

    foreach ($user in $users) {
        if (-not $user.AssignedLicenses) { continue }
        $reason = $null
        if (-not $user.AccountEnabled) {
            $reason = 'account is disabled but still licensed'
        }
        else {
            $lastSignIn = $user.SignInActivity.LastSignInDateTime
            if ($lastSignIn) {
                $idle = ($Now - ([datetime]$lastSignIn).ToUniversalTime()).TotalDays
                if ($idle -ge $InactiveDays) {
                    $reason = "no sign-in for $([int]$idle) days"
                }
            }
        }
        if (-not $reason) { continue }

        $licenseNames = foreach ($license in $user.AssignedLicenses) {
            $id = [string]$license.SkuId
            if ($skuNames.ContainsKey($id)) { $skuNames[$id] } else { $id }
        }
        [pscustomobject]@{
            RowType    = 'User'
            Sku        = ($licenseNames | Sort-Object) -join ', '
            Purchased  = $null
            Assigned   = $null
            Unassigned = $null
            User       = $user.UserPrincipalName
            Reason     = $reason
        }
    }
}
