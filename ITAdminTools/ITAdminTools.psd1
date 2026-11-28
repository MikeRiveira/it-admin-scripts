@{
    RootModule        = 'ITAdminTools.psm1'
    ModuleVersion     = '0.2.0'
    GUID              = '6b0f3c52-1e7a-4d2b-9a43-5f8e2c7d9b10'
    Author            = 'Michael Riveira'
    Copyright         = '(c) 2026 Michael Riveira. MIT License.'
    CompatiblePSEditions = @('Core')
    Description       = 'Microsoft 365 and Entra ID admin tools for multi-site IT teams: unused licenses, stale devices, MFA gaps, external mail forwarding, stale guests, licensed shared mailboxes and safe user offboarding.'
    PowerShellVersion = '7.2'
    RequiredModules   = @()
    FunctionsToExport = @('Get-LicenseReport', 'Get-StaleDevice', 'Get-MfaGap', 'Get-ExternalForwarding', 'Get-GuestUserReport', 'Get-SharedMailboxLicense', 'Invoke-UserOffboarding')
    CmdletsToExport   = @()
    VariablesToExport = @()
    AliasesToExport   = @()
    PrivateData       = @{
        PSData = @{
            Tags       = @('Microsoft365', 'EntraID', 'MicrosoftGraph', 'ExchangeOnline', 'Offboarding', 'Licensing', 'Security', 'ITAdmin', 'PSEdition_Core', 'Windows', 'Linux', 'MacOS')
            LicenseUri = 'https://github.com/MikeRiveira/it-admin-scripts/blob/main/LICENSE'
            ProjectUri = 'https://github.com/MikeRiveira/it-admin-scripts'
            ReleaseNotes = 'https://github.com/MikeRiveira/it-admin-scripts/releases'
        }
    }
}
