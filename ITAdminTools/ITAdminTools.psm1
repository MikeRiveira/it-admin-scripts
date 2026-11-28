#Requires -Version 7.2
# Loads every public function. Each function lives in its own file under Public/.

Get-ChildItem -Path (Join-Path $PSScriptRoot 'Public') -Filter '*.ps1' | ForEach-Object {
    . $_.FullName
}

Export-ModuleMember -Function @(
    'Get-LicenseReport'
    'Get-StaleDevice'
    'Get-MfaGap'
    'Get-ExternalForwarding'
    'Get-GuestUserReport'
    'Get-SharedMailboxLicense'
    'Get-VendorAccount'
    'Get-ThirdPartyApp'
    'Invoke-UserOffboarding'
)
