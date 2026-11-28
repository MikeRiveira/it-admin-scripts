function Get-ThirdPartyApp {
    <#
    .SYNOPSIS
        Lists outside apps that hold standing permissions to your tenant, and flags risky ones.

    .DESCRIPTION
        Every "Sign in with Microsoft" and every "this app wants to read your mail" consent leaves an
        enterprise app behind with permissions that keep working after the vendor relationship ends:
        CRM add-ins, e-signature tools, backup services, scanners, reputation and marketing platforms.
        Attackers use the same mechanism (consent phishing), and a stolen password reset does not
        remove it.

        For each app published by another organization (not Microsoft, not your own tenant) this shows:
          - application permissions: work with no user signed in, across the whole tenant,
          - delegated permissions: work as the users who consented, or as everyone if an admin consented,
          - whether the publisher is verified by Microsoft.

        An app is flagged when it holds a high-risk permission (mail, files, sites, directory or role
        write access, for example), or when its publisher is unverified and it has tenant-wide access.

        Read-only. Needs: Connect-MgGraph -Scopes 'Application.Read.All','DelegatedPermissionGrant.Read.All'

    .PARAMETER FlaggedOnly
        Return only apps that were flagged.

    .PARAMETER IncludeOwnApps
        Also include apps registered in your own tenant (scripts, integrations you built).

    .EXAMPLE
        Get-ThirdPartyApp -FlaggedOnly | Format-Table App, Publisher, HighRisk, Reason -Wrap

    .EXAMPLE
        Get-ThirdPartyApp | Export-Csv third-party-apps.csv -NoTypeInformation
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [switch] $FlaggedOnly,

        [switch] $IncludeOwnApps
    )

    # Tenants that publish Microsoft's own first-party apps.
    $microsoftTenants = @('f8cdef31-a31e-4b4a-93e4-5f571e91255a', '72f988bf-86f1-41af-91ab-2d7cd011db47')
    $highRisk = @(
        'Mail.Read', 'Mail.ReadWrite', 'Mail.Send', 'MailboxSettings.ReadWrite', 'full_access_as_app',
        'full_access_as_user', 'EWS.AccessAsUser.All', 'Files.Read.All', 'Files.ReadWrite.All',
        'Sites.Read.All', 'Sites.ReadWrite.All', 'Sites.FullControl.All', 'Directory.ReadWrite.All',
        'User.ReadWrite.All', 'Group.ReadWrite.All', 'RoleManagement.ReadWrite.Directory',
        'Application.ReadWrite.All', 'AppRoleAssignment.ReadWrite.All'
    )

    $tenantId = [string](Get-MgOrganization | Select-Object -First 1).Id
    $all = @(Get-MgServicePrincipal -All -Property 'id', 'appId', 'displayName', 'appOwnerOrganizationId', 'servicePrincipalType', 'verifiedPublisher', 'accountEnabled', 'appRoles')
    $byId = @{}
    foreach ($sp in $all) { $byId[[string]$sp.Id] = $sp }

    # Delegated grants, grouped by the app that received them.
    $grants = @{}
    foreach ($grant in Get-MgOauth2PermissionGrant -All) {
        $clientId = [string]$grant.ClientId
        if (-not $grants.ContainsKey($clientId)) { $grants[$clientId] = [System.Collections.Generic.List[object]]::new() }
        $grants[$clientId].Add($grant)
    }

    $rows = foreach ($sp in $all) {
        $owner = [string]$sp.AppOwnerOrganizationId
        if ($sp.ServicePrincipalType -and $sp.ServicePrincipalType -ne 'Application') { continue }
        if ($microsoftTenants -contains $owner) { continue }
        if ($owner -eq $tenantId -and -not $IncludeOwnApps) { continue }

        # Application permissions: resolve each role id against the resource app's role list.
        $appPermissions = foreach ($assignment in Get-MgServicePrincipalAppRoleAssignment -ServicePrincipalId $sp.Id -All) {
            $resource = $byId[[string]$assignment.ResourceId]
            $role = $resource.AppRoles | Where-Object { [string]$_.Id -eq [string]$assignment.AppRoleId } | Select-Object -First 1
            if ($role) { [string]$role.Value } else { [string]$assignment.AppRoleId }
        }
        $appPermissions = @($appPermissions | Where-Object { $_ } | Sort-Object -Unique)

        $spGrants = if ($grants.ContainsKey([string]$sp.Id)) { @($grants[[string]$sp.Id]) } else { @() }
        $delegated = @($spGrants | ForEach-Object { ([string]$_.Scope).Split(' ', [StringSplitOptions]::RemoveEmptyEntries) } | Sort-Object -Unique)
        $adminConsent = [bool]($spGrants | Where-Object ConsentType -eq 'AllPrincipals')
        $userCount = @($spGrants | Where-Object ConsentType -eq 'Principal' | ForEach-Object { [string]$_.PrincipalId } | Sort-Object -Unique).Count

        if ($appPermissions.Count -eq 0 -and $delegated.Count -eq 0) { continue }

        $risky = @(@($appPermissions) + @($delegated) | Where-Object { $highRisk -contains $_ } | Sort-Object -Unique)
        $verified = [string]$sp.VerifiedPublisher.DisplayName
        $tenantWide = $appPermissions.Count -gt 0 -or $adminConsent

        $reasons = [System.Collections.Generic.List[string]]::new()
        if ($risky.Count -gt 0) { $reasons.Add("high-risk permissions: $($risky -join ', ')") }
        if (-not $verified -and $tenantWide) { $reasons.Add('unverified publisher with tenant-wide access') }

        if ($FlaggedOnly -and $reasons.Count -eq 0) { continue }
        [pscustomobject]@{
            App                   = $sp.DisplayName
            AppId                 = [string]$sp.AppId
            Publisher             = if ($verified) { $verified } else { 'unverified' }
            OwnTenant             = $owner -eq $tenantId
            Enabled               = $sp.AccountEnabled -ne $false
            AppPermissions        = $appPermissions -join ', '
            DelegatedPermissions  = $delegated -join ', '
            ConsentedBy           = if ($adminConsent) { 'admin (all users)' } elseif ($userCount) { "$userCount user(s)" } else { $null }
            HighRisk              = $risky -join ', '
            Reason                = $reasons -join '; '
        }
    }
    $rows | Sort-Object -Property @{ Expression = { [bool]$_.HighRisk }; Descending = $true },
        @{ Expression = { [bool]$_.Reason }; Descending = $true }, App
}
