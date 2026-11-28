#Requires -Modules Pester
# Unit tests: every Microsoft Graph and Exchange call is mocked with fictional Demo Auto Group data,
# so the tests never touch a real tenant and need no Graph modules installed.

BeforeAll {
    # Stand-ins for the Graph and Exchange cmdlets (same parameter names), so Pester has something to mock.
    $stubs = @{
        'Get-MgSubscribedSku'                                    = '[switch]$All'
        'Get-MgUser'                                             = '[string]$UserId, [switch]$All, [string]$Filter, [string[]]$Property'
        'Get-MgDevice'                                           = '[switch]$All, [string[]]$Property'
        'Get-MgReportAuthenticationMethodUserRegistrationDetail' = '[switch]$All'
        'Update-MgUser'                                          = '[string]$UserId, [switch]$AccountEnabled'
        'Revoke-MgUserSignInSession'                             = '[string]$UserId'
        'Get-MgUserMemberOf'                                     = '[string]$UserId, [switch]$All'
        'Remove-MgGroupMemberByRef'                              = '[string]$GroupId, [string]$DirectoryObjectId'
        'Set-MgUserLicense'                                      = '[string]$UserId, [object[]]$AddLicenses, [string[]]$RemoveLicenses'
        'Set-Mailbox'                                            = '[string]$Identity, [string]$Type'
        'Add-MailboxPermission'                                  = '[string]$Identity, [string]$User, [string]$AccessRights, [bool]$AutoMapping'
        'Get-AcceptedDomain'                                     = ''
        'Get-EXOMailbox'                                         = '[string]$Identity, [string]$ResultSize, [string[]]$RecipientTypeDetails, [string[]]$Properties'
        'Get-EXORecipient'                                       = '[string]$Identity'
        'Get-EXOMailboxStatistics'                               = '[string]$Identity'
        'Get-InboxRule'                                          = '[string]$Mailbox'
        'Get-MgGroupMember'                                      = '[string]$GroupId, [switch]$All'
        'Get-MgDirectoryRole'                                    = '[switch]$All'
        'Get-MgDirectoryRoleMember'                              = '[string]$DirectoryRoleId, [switch]$All'
        'Get-MgOrganization'                                     = ''
        'Get-MgServicePrincipal'                                 = '[switch]$All, [string[]]$Property'
        'Get-MgServicePrincipalAppRoleAssignment'                = '[string]$ServicePrincipalId, [switch]$All'
        'Get-MgOauth2PermissionGrant'                            = '[switch]$All'
    }
    foreach ($name in $stubs.Keys) {
        if (-not (Get-Command $name -ErrorAction SilentlyContinue)) {
            Set-Item -Path "function:global:$name" -Value ([scriptblock]::Create("[CmdletBinding()] param($($stubs[$name]))"))
        }
    }
    Import-Module (Join-Path $PSScriptRoot '..' 'ITAdminTools' 'ITAdminTools.psd1') -Force
    $script:Now = [datetime]::new(2026, 11, 28, 12, 0, 0, [DateTimeKind]::Utc)
}

Describe 'Get-LicenseReport' {
    BeforeAll {
        Mock -ModuleName ITAdminTools Get-MgSubscribedSku {
            [pscustomobject]@{ SkuId = 'sku-basic'; SkuPartNumber = 'O365_BUSINESS_ESSENTIALS'; ConsumedUnits = 40; PrepaidUnits = [pscustomobject]@{ Enabled = 50 } }
            [pscustomobject]@{ SkuId = 'sku-f3'; SkuPartNumber = 'SPE_F1'; ConsumedUnits = 20; PrepaidUnits = [pscustomobject]@{ Enabled = 20 } }
        }
        Mock -ModuleName ITAdminTools Get-MgUser {
            [pscustomobject]@{ UserPrincipalName = 'active@demoauto.test'; AccountEnabled = $true; AssignedLicenses = @([pscustomobject]@{ SkuId = 'sku-basic' }); SignInActivity = [pscustomobject]@{ LastSignInDateTime = '2026-11-27T09:00:00Z' } }
            [pscustomobject]@{ UserPrincipalName = 'gone@demoauto.test'; AccountEnabled = $false; AssignedLicenses = @([pscustomobject]@{ SkuId = 'sku-basic' }); SignInActivity = $null }
            [pscustomobject]@{ UserPrincipalName = 'idle@demoauto.test'; AccountEnabled = $true; AssignedLicenses = @([pscustomobject]@{ SkuId = 'sku-f3' }); SignInActivity = [pscustomobject]@{ LastSignInDateTime = '2026-08-01T09:00:00Z' } }
            [pscustomobject]@{ UserPrincipalName = 'unlicensed@demoauto.test'; AccountEnabled = $false; AssignedLicenses = @(); SignInActivity = $null }
        }
        $script:rows = Get-LicenseReport -Now $script:Now
    }

    It 'reports unassigned seats per license type' {
        $basic = $rows | Where-Object { $_.RowType -eq 'Sku' -and $_.Sku -eq 'O365_BUSINESS_ESSENTIALS' }
        $basic.Unassigned | Should -Be 10
        ($rows | Where-Object { $_.RowType -eq 'Sku' -and $_.Sku -eq 'SPE_F1' }).Reason | Should -BeNullOrEmpty
    }

    It 'flags disabled and inactive licensed users only' {
        $users = $rows | Where-Object RowType -eq 'User'
        $users.User | Sort-Object | Should -Be @('gone@demoauto.test', 'idle@demoauto.test')
        ($users | Where-Object User -eq 'gone@demoauto.test').Reason | Should -Be 'account is disabled but still licensed'
        ($users | Where-Object User -eq 'idle@demoauto.test').Reason | Should -Match '^no sign-in for 11\d days$'
        ($users | Where-Object User -eq 'idle@demoauto.test').Sku | Should -Be 'SPE_F1'
    }
}

Describe 'Get-StaleDevice' {
    BeforeAll {
        Mock -ModuleName ITAdminTools Get-MgDevice {
            [pscustomobject]@{ DisplayName = 'HPK-PC-01'; OperatingSystem = 'Windows'; ApproximateLastSignInDateTime = '2026-11-27T00:00:00Z'; AccountEnabled = $true; TrustType = 'AzureAd' }
            [pscustomobject]@{ DisplayName = 'HPK-PC-02'; OperatingSystem = 'Windows'; ApproximateLastSignInDateTime = '2026-06-01T00:00:00Z'; AccountEnabled = $true; TrustType = 'AzureAd' }
            [pscustomobject]@{ DisplayName = 'SVF-PC-09'; OperatingSystem = 'Windows'; ApproximateLastSignInDateTime = '2026-08-15T00:00:00Z'; AccountEnabled = $false; TrustType = 'ServerAd' }
            [pscustomobject]@{ DisplayName = 'SVF-IPAD-03'; OperatingSystem = 'iPadOS'; ApproximateLastSignInDateTime = $null; AccountEnabled = $true; TrustType = 'Workplace' }
        }
    }

    It 'returns devices idle at least -Days, never-seen and longest idle first' {
        (Get-StaleDevice -Days 90 -Now $script:Now).Device | Should -Be @('SVF-IPAD-03', 'HPK-PC-02', 'SVF-PC-09')
    }

    It 'filters by name' {
        (Get-StaleDevice -Days 90 -NameLike 'HPK-*' -Now $script:Now).Device | Should -Be @('HPK-PC-02')
    }
}

Describe 'Get-MfaGap' {
    BeforeAll {
        Mock -ModuleName ITAdminTools Get-MgReportAuthenticationMethodUserRegistrationDetail {
            [pscustomobject]@{ UserPrincipalName = 'ok@demoauto.test'; UserDisplayName = 'OK'; UserType = 'member'; IsAdmin = $false; IsMfaRegistered = $true; MethodsRegistered = @('microsoftAuthenticatorPush', 'mobilePhone') }
            [pscustomobject]@{ UserPrincipalName = 'none@demoauto.test'; UserDisplayName = 'None'; UserType = 'member'; IsAdmin = $true; IsMfaRegistered = $false; MethodsRegistered = @() }
            [pscustomobject]@{ UserPrincipalName = 'sms@demoauto.test'; UserDisplayName = 'Sms'; UserType = 'member'; IsAdmin = $false; IsMfaRegistered = $true; MethodsRegistered = @('mobilePhone') }
            [pscustomobject]@{ UserPrincipalName = 'guest@partner.test'; UserDisplayName = 'Guest'; UserType = 'guest'; IsAdmin = $false; IsMfaRegistered = $false; MethodsRegistered = @() }
        }
    }

    It 'lists members with no MFA, and skips guests' {
        $gaps = Get-MfaGap
        $gaps.User | Should -Be @('none@demoauto.test')
        $gaps[0].IsAdmin | Should -BeTrue
    }

    It 'adds SMS-only users with -IncludeWeak' {
        (Get-MfaGap -IncludeWeak).User | Should -Be @('none@demoauto.test', 'sms@demoauto.test')
    }
}

Describe 'Get-ExternalForwarding' {
    BeforeAll {
        Mock -ModuleName ITAdminTools Get-AcceptedDomain {
            [pscustomobject]@{ DomainName = 'demoauto.test' }
            [pscustomobject]@{ DomainName = 'harborpointmotors.test' }
        }
        Mock -ModuleName ITAdminTools Get-EXOMailbox {
            [pscustomobject]@{ UserPrincipalName = 'clean@demoauto.test'; ForwardingSmtpAddress = $null; ForwardingAddress = $null; DeliverToMailboxAndForward = $false }
            [pscustomobject]@{ UserPrincipalName = 'fwd@demoauto.test'; ForwardingSmtpAddress = 'smtp:someone@freemail.test'; ForwardingAddress = $null; DeliverToMailboxAndForward = $true }
            [pscustomobject]@{ UserPrincipalName = 'internal@demoauto.test'; ForwardingSmtpAddress = 'smtp:gm@HarborPointMotors.test'; ForwardingAddress = $null; DeliverToMailboxAndForward = $false }
            [pscustomobject]@{ UserPrincipalName = 'contact@demoauto.test'; ForwardingSmtpAddress = $null; ForwardingAddress = 'Outside Accountant'; DeliverToMailboxAndForward = $false }
        }
        Mock -ModuleName ITAdminTools Get-EXORecipient { [pscustomobject]@{ PrimarySmtpAddress = 'books@cpa-firm.test' } }
        Mock -ModuleName ITAdminTools Get-InboxRule { @() }
        Mock -ModuleName ITAdminTools Get-InboxRule -ParameterFilter { $Mailbox -eq 'clean@demoauto.test' } {
            [pscustomobject]@{ Name = 'Invoices'; Enabled = $true; ForwardTo = @('"Pay Desk" [SMTP:paydesk@attacker.test]', '"Office" [EX:/o=ExchangeLabs/ou=office]'); ForwardAsAttachmentTo = $null; RedirectTo = $null }
            [pscustomobject]@{ Name = 'Team copy'; Enabled = $false; ForwardTo = $null; ForwardAsAttachmentTo = $null; RedirectTo = @('service@demoauto.test') }
        }
    }

    It 'finds outside mailbox forwarding, including through a mail contact, and ignores accepted domains' {
        $rows = Get-ExternalForwarding -SkipInboxRules
        $rows.Mailbox | Should -Be @('fwd@demoauto.test', 'contact@demoauto.test')
        ($rows | Where-Object Mailbox -eq 'fwd@demoauto.test').Target | Should -Be 'someone@freemail.test'
        ($rows | Where-Object Mailbox -eq 'fwd@demoauto.test').KeepsCopy | Should -BeTrue
        ($rows | Where-Object Mailbox -eq 'contact@demoauto.test').Target | Should -Be 'books@cpa-firm.test'
        Should -Invoke -ModuleName ITAdminTools Get-InboxRule -Times 0
    }

    It 'finds inbox rules that forward outside, and skips internal targets' {
        $rule = Get-ExternalForwarding | Where-Object Rule
        $rule.Mailbox | Should -Be 'clean@demoauto.test'
        $rule.Rule | Should -Be 'Invoices'
        $rule.Target | Should -Be 'paydesk@attacker.test'
        $rule.Method | Should -Be 'Inbox rule: forward'
    }
}

Describe 'Get-GuestUserReport' {
    BeforeAll {
        Mock -ModuleName ITAdminTools Get-MgUser {
            [pscustomobject]@{ DisplayName = 'Active Vendor'; Mail = 'rep@vendor.test'; UserPrincipalName = 'rep_vendor.test#EXT#@demoauto.test'; CreatedDateTime = '2025-01-10T00:00:00Z'; ExternalUserState = 'Accepted'; AccountEnabled = $true; SignInActivity = [pscustomobject]@{ LastSignInDateTime = '2026-11-20T00:00:00Z' } }
            [pscustomobject]@{ DisplayName = 'Old Auditor'; Mail = 'audit@Auditors.test'; UserPrincipalName = 'audit_auditors.test#EXT#@demoauto.test'; CreatedDateTime = '2024-03-01T00:00:00Z'; ExternalUserState = 'Accepted'; AccountEnabled = $true; SignInActivity = [pscustomobject]@{ LastSignInDateTime = '2025-12-01T00:00:00Z' } }
            [pscustomobject]@{ DisplayName = 'Never Joined'; Mail = 'ad@agency.test'; UserPrincipalName = 'ad_agency.test#EXT#@demoauto.test'; CreatedDateTime = '2026-09-01T00:00:00Z'; ExternalUserState = 'PendingAcceptance'; AccountEnabled = $true; SignInActivity = $null }
            [pscustomobject]@{ DisplayName = 'New Invite'; Mail = 'new@agency.test'; UserPrincipalName = 'new_agency.test#EXT#@demoauto.test'; CreatedDateTime = '2026-11-25T00:00:00Z'; ExternalUserState = 'PendingAcceptance'; AccountEnabled = $true; SignInActivity = $null }
        }
    }

    It 'flags stale and never-accepted guests, flagged first' {
        $rows = Get-GuestUserReport -Now $script:Now
        $rows.Count | Should -Be 4
        $rows[0..1].Email | Sort-Object | Should -Be @('ad@agency.test', 'audit@Auditors.test')
        ($rows | Where-Object Email -eq 'audit@Auditors.test').Reason | Should -Match '^no sign-in for \d+ days$'
        ($rows | Where-Object Email -eq 'audit@Auditors.test').Domain | Should -Be 'auditors.test'
        ($rows | Where-Object Email -eq 'ad@agency.test').Reason | Should -Match '^invitation not accepted after 88 days$'
        ($rows | Where-Object Email -eq 'new@agency.test').Reason | Should -BeNullOrEmpty
    }

    It 'returns only flagged guests with -FlaggedOnly' {
        (Get-GuestUserReport -FlaggedOnly -Now $script:Now).Count | Should -Be 2
    }

    It 'asks Graph for guests only' {
        Get-GuestUserReport -Now $script:Now | Out-Null
        Should -Invoke -ModuleName ITAdminTools Get-MgUser -ParameterFilter { $Filter -eq "userType eq 'Guest'" }
    }
}

Describe 'Get-SharedMailboxLicense' {
    BeforeAll {
        Mock -ModuleName ITAdminTools Get-MgSubscribedSku {
            [pscustomobject]@{ SkuId = 'sku-e3'; SkuPartNumber = 'ENTERPRISEPACK' }
        }
        Mock -ModuleName ITAdminTools Get-EXOMailbox {
            [pscustomobject]@{ UserPrincipalName = 'former.rep@demoauto.test'; ExternalDirectoryObjectId = 'u-1'; ArchiveStatus = 'None'; LitigationHoldEnabled = $false }
            [pscustomobject]@{ UserPrincipalName = 'service@demoauto.test'; ExternalDirectoryObjectId = 'u-2'; ArchiveStatus = 'Active'; LitigationHoldEnabled = $false }
            [pscustomobject]@{ UserPrincipalName = 'info@demoauto.test'; ExternalDirectoryObjectId = 'u-3'; ArchiveStatus = 'None'; LitigationHoldEnabled = $false }
            [pscustomobject]@{ UserPrincipalName = 'big@demoauto.test'; ExternalDirectoryObjectId = 'u-4'; ArchiveStatus = 'None'; LitigationHoldEnabled = $false }
        }
        Mock -ModuleName ITAdminTools Get-MgUser {
            if ($UserId -eq 'u-3') { [pscustomobject]@{ Id = 'u-3'; AssignedLicenses = @() } }
            else { [pscustomobject]@{ Id = $UserId; AssignedLicenses = @([pscustomobject]@{ SkuId = 'sku-e3' }) } }
        }
        Mock -ModuleName ITAdminTools Get-EXOMailboxStatistics {
            if ($Identity -eq 'big@demoauto.test') { [pscustomobject]@{ TotalItemSize = '61.2 GB (65,712,999,424 bytes)' } }
            else { [pscustomobject]@{ TotalItemSize = '2.5 GB (2,684,354,560 bytes)' } }
        }
        $script:shared = Get-SharedMailboxLicense
    }

    It 'skips unlicensed shared mailboxes' {
        $shared.Mailbox | Should -Not -Contain 'info@demoauto.test'
        $shared.Count | Should -Be 3
    }

    It 'marks a small, plain shared mailbox as removable and names its license' {
        $row = $shared | Where-Object Mailbox -eq 'former.rep@demoauto.test'
        $row.Verdict | Should -Be 'Likely removable'
        $row.Licenses | Should -Be 'ENTERPRISEPACK'
        $row.SizeGB | Should -Be 2.5
    }

    It 'keeps the license for an archive or a mailbox over 50 GB' {
        ($shared | Where-Object Mailbox -eq 'service@demoauto.test').Verdict | Should -Be 'Keep: online archive enabled'
        ($shared | Where-Object Mailbox -eq 'big@demoauto.test').Verdict | Should -Be 'Keep: over 50 GB'
    }
}

Describe 'Get-VendorAccount' {
    BeforeAll {
        Mock -ModuleName ITAdminTools Get-MgGroupMember { [pscustomobject]@{ Id = 'u-dms' } }
        Mock -ModuleName ITAdminTools Get-MgDirectoryRole {
            [pscustomobject]@{ Id = 'r-ga'; DisplayName = 'Global Administrator' }
            [pscustomobject]@{ Id = 'r-ea'; DisplayName = 'Exchange Administrator' }
        }
        Mock -ModuleName ITAdminTools Get-MgDirectoryRoleMember {
            if ($DirectoryRoleId -eq 'r-ga') { [pscustomobject]@{ Id = 'u-msp' }; [pscustomobject]@{ Id = 'u-staff' } }
            else { [pscustomobject]@{ Id = 'u-msp' } }
        }
        Mock -ModuleName ITAdminTools Get-MgUser {
            # DMS vendor support account, in the vendor group; only non-interactive sign-ins, recent.
            [pscustomobject]@{ Id = 'u-dms'; DisplayName = 'DMS Support'; UserPrincipalName = 'dms.helpdesk@demoauto.test'; CompanyName = $null; CreatedDateTime = '2024-01-05T00:00:00Z'; PasswordPolicies = 'DisablePasswordExpiration'; SignInActivity = [pscustomobject]@{ LastSignInDateTime = '2025-01-01T00:00:00Z'; LastNonInteractiveSignInDateTime = '2026-11-26T12:00:00Z' } }
            # MSP account by company name, admin, idle.
            [pscustomobject]@{ Id = 'u-msp'; DisplayName = 'Firewall Installer'; UserPrincipalName = 'netsetup@demoauto.test'; CompanyName = 'Example Networks LLC'; CreatedDateTime = '2025-02-01T00:00:00Z'; PasswordPolicies = 'None'; SignInActivity = [pscustomobject]@{ LastSignInDateTime = '2026-03-01T12:00:00Z' } }
            # Contractor by name, never signed in.
            [pscustomobject]@{ Id = 'u-ctr'; DisplayName = 'Marketing Contractor'; UserPrincipalName = 'ext-marketing@demoauto.test'; CompanyName = 'Demo Auto Group'; CreatedDateTime = '2026-01-15T00:00:00Z'; PasswordPolicies = $null; SignInActivity = [pscustomobject]@{ LastSignInDateTime = $null } }
            # Active, clean vendor account.
            [pscustomobject]@{ Id = 'u-ok'; DisplayName = 'Phone Vendor'; UserPrincipalName = 'phones@demoauto.test'; CompanyName = 'Example Voice'; CreatedDateTime = '2025-06-01T00:00:00Z'; PasswordPolicies = $null; SignInActivity = [pscustomobject]@{ LastSignInDateTime = '2026-11-25T00:00:00Z' } }
            # Internal staff: an admin, but not a vendor.
            [pscustomobject]@{ Id = 'u-staff'; DisplayName = 'IT Manager'; UserPrincipalName = 'it@demoauto.test'; CompanyName = 'Demo Auto Group'; CreatedDateTime = '2023-01-01T00:00:00Z'; PasswordPolicies = $null; SignInActivity = [pscustomobject]@{ LastSignInDateTime = '2026-11-27T00:00:00Z' } }
        }
        $script:rows = Get-VendorAccount -VendorGroupId 'g-vendors' -InternalCompany 'Demo Auto Group' -Now $script:Now
    }

    It 'finds vendor accounts by group, company and name, and skips staff' {
        $rows.User | Sort-Object | Should -Be @('dms.helpdesk@demoauto.test', 'ext-marketing@demoauto.test', 'netsetup@demoauto.test', 'phones@demoauto.test')
        ($rows | Where-Object User -eq 'dms.helpdesk@demoauto.test').MatchedBy | Should -Be 'vendor group'
        ($rows | Where-Object User -eq 'netsetup@demoauto.test').MatchedBy | Should -Be "company 'Example Networks LLC'"
        ($rows | Where-Object User -eq 'ext-marketing@demoauto.test').MatchedBy | Should -Be "name matches 'ext-*'"
    }

    It 'lists admins first with their roles and idle time' {
        $rows[0].User | Should -Be 'netsetup@demoauto.test'
        $rows[0].AdminRoles | Should -Be 'Exchange Administrator, Global Administrator'
        $rows[0].Reason | Should -Be 'no sign-in for 272 days; admin role: Exchange Administrator, Global Administrator'
    }

    It 'uses non-interactive sign-ins and flags never-expiring passwords' {
        $dms = $rows | Where-Object User -eq 'dms.helpdesk@demoauto.test'
        $dms.DaysSinceSignIn | Should -Be 2
        $dms.Reason | Should -Be 'password never expires'
        ($rows | Where-Object User -eq 'ext-marketing@demoauto.test').Reason | Should -Be 'never signed in'
        ($rows | Where-Object User -eq 'phones@demoauto.test').Reason | Should -BeNullOrEmpty
    }

    It 'returns only flagged accounts with -FlaggedOnly' {
        (Get-VendorAccount -VendorGroupId 'g-vendors' -InternalCompany 'Demo Auto Group' -FlaggedOnly -Now $script:Now).Count | Should -Be 3
    }
}

Describe 'Get-ThirdPartyApp' {
    BeforeAll {
        Mock -ModuleName ITAdminTools Get-MgOrganization { [pscustomobject]@{ Id = 'tenant-demo' } }
        Mock -ModuleName ITAdminTools Get-MgServicePrincipal {
            [pscustomobject]@{ Id = 'sp-graph'; DisplayName = 'Microsoft Graph'; AppOwnerOrganizationId = 'f8cdef31-a31e-4b4a-93e4-5f571e91255a'; ServicePrincipalType = 'Application'; AppRoles = @(
                    [pscustomobject]@{ Id = 'role-mail'; Value = 'Mail.Read' }
                    [pscustomobject]@{ Id = 'role-users'; Value = 'User.Read.All' }) }
            [pscustomobject]@{ Id = 'sp-backup'; AppId = 'app-backup'; DisplayName = 'Example Backup'; AppOwnerOrganizationId = 'tenant-backup'; ServicePrincipalType = 'Application'; VerifiedPublisher = [pscustomobject]@{ DisplayName = 'Example Backup Inc.' }; AccountEnabled = $true }
            [pscustomobject]@{ Id = 'sp-sign'; AppId = 'app-sign'; DisplayName = 'Quick Sign'; AppOwnerOrganizationId = 'tenant-sign'; ServicePrincipalType = 'Application'; VerifiedPublisher = [pscustomobject]@{ DisplayName = $null }; AccountEnabled = $true }
            [pscustomobject]@{ Id = 'sp-crm'; AppId = 'app-crm'; DisplayName = 'Example CRM'; AppOwnerOrganizationId = 'tenant-crm'; ServicePrincipalType = 'Application'; VerifiedPublisher = [pscustomobject]@{ DisplayName = 'Example CRM Co.' }; AccountEnabled = $true }
            [pscustomobject]@{ Id = 'sp-own'; AppId = 'app-own'; DisplayName = 'Inventory Sync Script'; AppOwnerOrganizationId = 'tenant-demo'; ServicePrincipalType = 'Application'; AccountEnabled = $true }
            [pscustomobject]@{ Id = 'sp-idle'; AppId = 'app-idle'; DisplayName = 'Unused App'; AppOwnerOrganizationId = 'tenant-idle'; ServicePrincipalType = 'Application'; AccountEnabled = $true }
        }
        Mock -ModuleName ITAdminTools Get-MgServicePrincipalAppRoleAssignment {
            switch ($ServicePrincipalId) {
                'sp-backup' { [pscustomobject]@{ ResourceId = 'sp-graph'; AppRoleId = 'role-mail' } }
                'sp-sign' { [pscustomobject]@{ ResourceId = 'sp-graph'; AppRoleId = 'role-users' } }
                'sp-own' { [pscustomobject]@{ ResourceId = 'sp-graph'; AppRoleId = 'role-users' } }
            }
        }
        Mock -ModuleName ITAdminTools Get-MgOauth2PermissionGrant {
            [pscustomobject]@{ ClientId = 'sp-crm'; ConsentType = 'Principal'; PrincipalId = 'u-1'; Scope = 'openid profile User.Read Mail.ReadWrite' }
            [pscustomobject]@{ ClientId = 'sp-crm'; ConsentType = 'Principal'; PrincipalId = 'u-2'; Scope = 'openid User.Read' }
            [pscustomobject]@{ ClientId = 'sp-sign'; ConsentType = 'AllPrincipals'; PrincipalId = $null; Scope = 'User.Read' }
        }
        $script:rows = Get-ThirdPartyApp
    }

    It 'skips Microsoft, own-tenant and permissionless apps' {
        $rows.App | Sort-Object | Should -Be @('Example Backup', 'Example CRM', 'Quick Sign')
        (Get-ThirdPartyApp -IncludeOwnApps).App | Should -Contain 'Inventory Sync Script'
    }

    It 'resolves application permission names and flags high-risk ones first' {
        $backup = $rows | Where-Object App -eq 'Example Backup'
        $backup.AppPermissions | Should -Be 'Mail.Read'
        $backup.Reason | Should -Be 'high-risk permissions: Mail.Read'
        $rows[2].App | Should -Be 'Quick Sign'
    }

    It 'summarizes delegated consent' {
        $crm = $rows | Where-Object App -eq 'Example CRM'
        $crm.ConsentedBy | Should -Be '2 user(s)'
        $crm.DelegatedPermissions | Should -Be 'Mail.ReadWrite, openid, profile, User.Read'
        $crm.HighRisk | Should -Be 'Mail.ReadWrite'
        ($rows | Where-Object App -eq 'Quick Sign').ConsentedBy | Should -Be 'admin (all users)'
    }

    It 'flags unverified publishers with tenant-wide access' {
        $sign = $rows | Where-Object App -eq 'Quick Sign'
        $sign.Publisher | Should -Be 'unverified'
        $sign.Reason | Should -Be 'unverified publisher with tenant-wide access'
        (Get-ThirdPartyApp -FlaggedOnly).Count | Should -Be 3
    }
}

Describe 'Invoke-UserOffboarding' {
    BeforeEach {
        Mock -ModuleName ITAdminTools Get-MgUser {
            [pscustomobject]@{ Id = 'u-1'; DisplayName = 'Casey Morgan'; AccountEnabled = $true; AssignedLicenses = @([pscustomobject]@{ SkuId = 'sku-basic' }) }
        }
        Mock -ModuleName ITAdminTools Update-MgUser {}
        Mock -ModuleName ITAdminTools Revoke-MgUserSignInSession { $true }
        Mock -ModuleName ITAdminTools Get-MgUserMemberOf {
            [pscustomobject]@{ Id = 'g-1'; AdditionalProperties = @{ '@odata.type' = '#microsoft.graph.group'; displayName = 'Sales - Harbor Point'; groupTypes = @() } }
            [pscustomobject]@{ Id = 'g-2'; AdditionalProperties = @{ '@odata.type' = '#microsoft.graph.group'; displayName = 'All Staff (dynamic)'; groupTypes = @('DynamicMembership') } }
            [pscustomobject]@{ Id = 'r-1'; AdditionalProperties = @{ '@odata.type' = '#microsoft.graph.directoryRole'; displayName = 'Reports Reader' } }
        }
        Mock -ModuleName ITAdminTools Remove-MgGroupMemberByRef {}
        Mock -ModuleName ITAdminTools Set-MgUserLicense {}
        Mock -ModuleName ITAdminTools Set-Mailbox {}
        Mock -ModuleName ITAdminTools Add-MailboxPermission {}
    }

    It 'changes nothing with -WhatIf' {
        Invoke-UserOffboarding casey.morgan@demoauto.test -ConvertMailboxToShared -WhatIf | Out-Null
        Should -Invoke -ModuleName ITAdminTools Update-MgUser -Times 0
        Should -Invoke -ModuleName ITAdminTools Set-MgUserLicense -Times 0
        Should -Invoke -ModuleName ITAdminTools Remove-MgGroupMemberByRef -Times 0
        Should -Invoke -ModuleName ITAdminTools Set-Mailbox -Times 0
    }

    It 'runs every step, skips dynamic groups and removes licenses last' {
        $log = Invoke-UserOffboarding casey.morgan@demoauto.test -ConvertMailboxToShared -GrantMailboxAccessTo gm@demoauto.test -Confirm:$false
        $log.Step | Should -Be @('Block sign-in', 'Revoke sessions', 'Convert mailbox', 'Grant mailbox access', 'Remove from group', 'Remove from group', 'Remove licenses')
        ($log | Where-Object Status -eq 'Failed') | Should -BeNullOrEmpty
        ($log | Where-Object { $_.Status -eq 'Skipped' }).Detail | Should -Match 'dynamic'
        Should -Invoke -ModuleName ITAdminTools Update-MgUser -Times 1 -ParameterFilter { $AccountEnabled -eq $false }
        Should -Invoke -ModuleName ITAdminTools Remove-MgGroupMemberByRef -Times 1 -ParameterFilter { $GroupId -eq 'g-1' }
        Should -Invoke -ModuleName ITAdminTools Set-MgUserLicense -Times 1 -ParameterFilter { $RemoveLicenses -contains 'sku-basic' }
    }

    It 'logs a failed step and keeps going' {
        Mock -ModuleName ITAdminTools Revoke-MgUserSignInSession { throw 'Graph timeout' }
        $log = Invoke-UserOffboarding casey.morgan@demoauto.test -KeepGroups -Confirm:$false
        ($log | Where-Object Step -eq 'Revoke sessions').Status | Should -Be 'Failed'
        ($log | Where-Object Step -eq 'Remove licenses').Status | Should -Be 'Done'
        ($log | Where-Object Step -eq 'Remove from groups').Status | Should -Be 'Skipped'
    }

    It 'refuses mailbox access without converting the mailbox' {
        { Invoke-UserOffboarding casey.morgan@demoauto.test -GrantMailboxAccessTo gm@demoauto.test -Confirm:$false } | Should -Throw '*ConvertMailboxToShared*'
    }
}
