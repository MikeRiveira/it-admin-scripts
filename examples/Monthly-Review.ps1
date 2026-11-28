# Monthly hygiene review: licenses, stale devices, MFA gaps, stale guests, vendor access and (optionally) Exchange checks,
# saved as CSVs for the IT folder.
# Read-only. Run from a PowerShell 7 window as a Global Reader or Reports Reader.

Import-Module Microsoft.Graph.Authentication
Import-Module (Join-Path $PSScriptRoot '..' 'ITAdminTools' 'ITAdminTools.psd1')

Connect-MgGraph -Scopes 'Organization.Read.All', 'User.Read.All', 'AuditLog.Read.All', 'Device.Read.All', 'UserAuthenticationMethod.Read.All',
    'RoleManagement.Read.Directory', 'GroupMember.Read.All', 'Application.Read.All', 'DelegatedPermissionGrant.Read.All' -NoWelcome

$stamp = Get-Date -Format 'yyyy-MM'
Get-LicenseReport -InactiveDays 60 | Export-Csv "licenses-$stamp.csv" -NoTypeInformation
Get-StaleDevice -Days 90         | Export-Csv "stale-devices-$stamp.csv" -NoTypeInformation
Get-MfaGap -IncludeWeak          | Export-Csv "mfa-gaps-$stamp.csv" -NoTypeInformation
Get-GuestUserReport -FlaggedOnly | Export-Csv "stale-guests-$stamp.csv" -NoTypeInformation
Get-VendorAccount -FlaggedOnly   | Export-Csv "vendor-accounts-$stamp.csv" -NoTypeInformation
Get-ThirdPartyApp -FlaggedOnly   | Export-Csv "third-party-apps-$stamp.csv" -NoTypeInformation

# Exchange Online checks run only when you are connected (Connect-ExchangeOnline).
if ((Get-Command Get-ConnectionInformation -ErrorAction SilentlyContinue) -and (Get-ConnectionInformation)) {
    Get-ExternalForwarding   | Export-Csv "external-forwarding-$stamp.csv" -NoTypeInformation
    Get-SharedMailboxLicense | Export-Csv "shared-mailbox-licenses-$stamp.csv" -NoTypeInformation
}

Disconnect-MgGraph | Out-Null
Write-Output "Saved the $stamp review CSVs to $PWD"
