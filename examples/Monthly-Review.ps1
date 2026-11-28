# Monthly hygiene review: licenses, stale devices and MFA gaps, saved as CSVs for the IT folder.
# Read-only. Run from a PowerShell 7 window as a Global Reader or Reports Reader.

Import-Module Microsoft.Graph.Authentication
Import-Module (Join-Path $PSScriptRoot '..' 'ITAdminTools' 'ITAdminTools.psd1')

Connect-MgGraph -Scopes 'Organization.Read.All', 'User.Read.All', 'AuditLog.Read.All', 'Device.Read.All', 'UserAuthenticationMethod.Read.All' -NoWelcome

$stamp = Get-Date -Format 'yyyy-MM'
Get-LicenseReport -InactiveDays 60 | Export-Csv "licenses-$stamp.csv" -NoTypeInformation
Get-StaleDevice -Days 90         | Export-Csv "stale-devices-$stamp.csv" -NoTypeInformation
Get-MfaGap -IncludeWeak          | Export-Csv "mfa-gaps-$stamp.csv" -NoTypeInformation

Disconnect-MgGraph | Out-Null
Write-Output "Saved licenses-$stamp.csv, stale-devices-$stamp.csv and mfa-gaps-$stamp.csv"
