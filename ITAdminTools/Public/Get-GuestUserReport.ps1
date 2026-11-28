function Get-GuestUserReport {
    <#
    .SYNOPSIS
        Lists guest accounts and flags the ones that should probably be removed.

    .DESCRIPTION
        Guests pile up: vendors, auditors and agencies invited to one Teams channel years ago
        keep access long after the project ends. Each row shows the guest, their home domain,
        when they were invited, whether they ever accepted, and when they last signed in.

        A guest is flagged when:
          - the invitation was never accepted after -PendingDays days, or
          - they have not signed in for -InactiveDays days (or never signed in at all).

        Read-only. Needs: Connect-MgGraph -Scopes 'User.Read.All','AuditLog.Read.All'
        (sign-in dates need Entra ID P1 or higher; without them only pending invitations are flagged).

    .PARAMETER InactiveDays
        Flag guests with no sign-in for this many days. Default 90.

    .PARAMETER PendingDays
        Flag invitations still not accepted after this many days. Default 30.

    .PARAMETER FlaggedOnly
        Return only guests that were flagged.

    .EXAMPLE
        Get-GuestUserReport -FlaggedOnly | Sort-Object Domain | Format-Table Guest, Domain, Reason

    .EXAMPLE
        Get-GuestUserReport | Group-Object Domain | Sort-Object Count -Descending
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [ValidateRange(1, 3650)]
        [int] $InactiveDays = 90,

        [ValidateRange(1, 3650)]
        [int] $PendingDays = 30,

        [switch] $FlaggedOnly,

        [datetime] $Now = (Get-Date).ToUniversalTime()
    )

    $guests = Get-MgUser -All -Filter "userType eq 'Guest'" -Property 'id', 'displayName', 'mail', 'userPrincipalName', 'createdDateTime', 'externalUserState', 'accountEnabled', 'signInActivity'

    $rows = foreach ($guest in $guests) {
        $email = if ($guest.Mail) { [string]$guest.Mail } else { [string]$guest.UserPrincipalName }
        $domain = if ($email -match '@([^@]+)$') { $Matches[1].ToLowerInvariant() } else { $null }
        $created = if ($guest.CreatedDateTime) { ([datetime]$guest.CreatedDateTime).ToUniversalTime() } else { $null }
        $age = if ($created) { [int]($Now - $created).TotalDays } else { $null }
        $last = $guest.SignInActivity.LastSignInDateTime
        $idle = if ($last) { [int]($Now - ([datetime]$last).ToUniversalTime()).TotalDays } else { $null }
        $state = if ($guest.ExternalUserState) { [string]$guest.ExternalUserState } else { 'Accepted' }

        $reason = $null
        if ($state -eq 'PendingAcceptance') {
            if ($null -ne $age -and $age -ge $PendingDays) { $reason = "invitation not accepted after $age days" }
        }
        elseif ($null -ne $idle) {
            if ($idle -ge $InactiveDays) { $reason = "no sign-in for $idle days" }
        }
        elseif ($guest.SignInActivity -and $null -ne $age -and $age -ge $PendingDays) {
            # Sign-in data is available, but this guest has none.
            $reason = 'accepted but never signed in'
        }

        if ($FlaggedOnly -and -not $reason) { continue }
        [pscustomobject]@{
            Guest           = $guest.DisplayName
            Email           = $email
            Domain          = $domain
            Invited         = $created
            InviteState     = $state
            LastSignIn      = $last
            DaysSinceSignIn = $idle
            Enabled         = [bool]$guest.AccountEnabled
            Reason          = $reason
        }
    }
    $rows | Sort-Object -Property @{ Expression = { [bool]$_.Reason }; Descending = $true }, Domain, Email
}
