function Get-VendorAccount {
    <#
    .SYNOPSIS
        Finds vendor, contractor and remote-support accounts that still have access, and flags risky ones.

    .DESCRIPTION
        Dealerships hand out full member accounts to outside people all the time: the DMS vendor's
        support tech, the phone system installer, a marketing agency, the MSP that set up the
        firewall. Those accounts often outlive the contract, never expire their password, and
        sometimes sit in an admin role.

        An enabled member account counts as a vendor account when any of these match:
          - it is in a group passed to -VendorGroupId (the most reliable way),
          - its Company name is set and is not one of -InternalCompany,
          - its sign-in name, display name, job title or department matches -NamePattern
            (by default *vendor*, *contractor*, *consultant*, ext-* and ext.*).

        Each vendor account is flagged when:
          - it has not signed in (interactive or not) for -InactiveDays days, or never signed in,
          - it holds an Entra ID admin role,
          - its password is set to never expire.

        Guests are covered by Get-GuestUserReport. Read-only. Needs:
        Connect-MgGraph -Scopes 'User.Read.All','AuditLog.Read.All','RoleManagement.Read.Directory','GroupMember.Read.All'
        (sign-in dates need Entra ID P1 or higher). Only active role assignments are checked; PIM-eligible roles are not.

    .PARAMETER VendorGroupId
        Object IDs of groups whose members are all vendor accounts.

    .PARAMETER InternalCompany
        Company names your own staff use (for example 'Demo Auto Group'). Any other non-empty Company counts as a vendor.

    .PARAMETER NamePattern
        Wildcard patterns that mark an account as a vendor account. Pass @() to turn name matching off.

    .PARAMETER InactiveDays
        Flag vendor accounts with no sign-in for this many days. Default 90.

    .PARAMETER FlaggedOnly
        Return only vendor accounts that were flagged.

    .EXAMPLE
        Get-VendorAccount -InternalCompany 'Demo Auto Group' -FlaggedOnly | Format-Table User, Company, Reason

    .EXAMPLE
        Get-VendorAccount -VendorGroupId '5f1c...' -NamePattern @() | Export-Csv vendor-access.csv -NoTypeInformation
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [string[]] $VendorGroupId = @(),

        [string[]] $InternalCompany = @(),

        [string[]] $NamePattern = @('*vendor*', '*contractor*', '*consultant*', 'ext-*', 'ext.*'),

        [ValidateRange(1, 3650)]
        [int] $InactiveDays = 90,

        [switch] $FlaggedOnly,

        [datetime] $Now = (Get-Date).ToUniversalTime()
    )

    # Who is in a vendor group.
    $groupMembers = @{}
    foreach ($groupId in $VendorGroupId) {
        foreach ($member in Get-MgGroupMember -GroupId $groupId -All) { $groupMembers[[string]$member.Id] = $true }
    }

    # Who holds an active admin role: user id -> role names.
    $roles = @{}
    foreach ($role in Get-MgDirectoryRole -All) {
        foreach ($member in Get-MgDirectoryRoleMember -DirectoryRoleId $role.Id -All) {
            $memberId = [string]$member.Id
            if (-not $roles.ContainsKey($memberId)) { $roles[$memberId] = [System.Collections.Generic.List[string]]::new() }
            $roles[$memberId].Add([string]$role.DisplayName)
        }
    }

    $internal = @($InternalCompany | ForEach-Object { $_.Trim().ToLowerInvariant() })
    $users = Get-MgUser -All -Filter "userType eq 'Member' and accountEnabled eq true" -Property 'id', 'displayName', 'userPrincipalName', 'companyName', 'department', 'jobTitle', 'createdDateTime', 'signInActivity', 'passwordPolicies'

    $rows = foreach ($user in $users) {
        $matchedBy = $null
        if ($groupMembers.ContainsKey([string]$user.Id)) {
            $matchedBy = 'vendor group'
        }
        elseif ($internal.Count -gt 0 -and $user.CompanyName -and $internal -notcontains ([string]$user.CompanyName).Trim().ToLowerInvariant()) {
            $matchedBy = "company '$($user.CompanyName)'"
        }
        else {
            foreach ($field in @($user.UserPrincipalName, $user.DisplayName, $user.JobTitle, $user.Department)) {
                $pattern = $NamePattern | Where-Object { $field -and ([string]$field -like $_) } | Select-Object -First 1
                if ($pattern) { $matchedBy = "name matches '$pattern'"; break }
            }
        }
        if (-not $matchedBy) { continue }

        # The later of interactive and non-interactive sign-in: service logins are often non-interactive.
        $signIns = @($user.SignInActivity.LastSignInDateTime, $user.SignInActivity.LastNonInteractiveSignInDateTime) |
            Where-Object { $_ } | ForEach-Object { ([datetime]$_).ToUniversalTime() }
        $last = $signIns | Sort-Object -Descending | Select-Object -First 1
        $idle = if ($last) { [int]($Now - $last).TotalDays } else { $null }
        $created = if ($user.CreatedDateTime) { ([datetime]$user.CreatedDateTime).ToUniversalTime() } else { $null }
        $age = if ($created) { [int]($Now - $created).TotalDays } else { $null }
        $adminRoles = if ($roles.ContainsKey([string]$user.Id)) { @($roles[[string]$user.Id] | Sort-Object) } else { @() }
        $neverExpires = [string]$user.PasswordPolicies -match 'DisablePasswordExpiration'

        $reasons = [System.Collections.Generic.List[string]]::new()
        if ($null -ne $idle) {
            if ($idle -ge $InactiveDays) { $reasons.Add("no sign-in for $idle days") }
        }
        elseif ($user.SignInActivity -and $null -ne $age -and $age -ge $InactiveDays) {
            # Sign-in data is available, but this account has none.
            $reasons.Add('never signed in')
        }
        if ($adminRoles.Count -gt 0) { $reasons.Add("admin role: $($adminRoles -join ', ')") }
        if ($neverExpires) { $reasons.Add('password never expires') }

        if ($FlaggedOnly -and $reasons.Count -eq 0) { continue }
        [pscustomobject]@{
            User                 = [string]$user.UserPrincipalName
            Name                 = $user.DisplayName
            Company              = $user.CompanyName
            MatchedBy            = $matchedBy
            Created              = $created
            LastSignIn           = $last
            DaysSinceSignIn      = $idle
            AdminRoles           = $adminRoles -join ', '
            PasswordNeverExpires = $neverExpires
            Reason               = $reasons -join '; '
        }
    }
    $rows | Sort-Object -Property @{ Expression = { [bool]$_.AdminRoles }; Descending = $true },
        @{ Expression = { [bool]$_.Reason }; Descending = $true }, User
}
