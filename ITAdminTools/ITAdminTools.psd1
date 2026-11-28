@{
    RootModule        = 'ITAdminTools.psm1'
    ModuleVersion     = '0.1.0'
    GUID              = '6b0f3c52-1e7a-4d2b-9a43-5f8e2c7d9b10'
    Author            = 'Michael Riveira'
    Description       = 'Microsoft 365 and Entra ID admin tools for multi-site IT teams: license reports, stale devices, MFA gaps and safe user offboarding.'
    PowerShellVersion = '7.2'
    RequiredModules   = @()
    FunctionsToExport = @('Get-LicenseReport', 'Get-StaleDevice', 'Get-MfaGap', 'Invoke-UserOffboarding')
    CmdletsToExport   = @()
    VariablesToExport = @()
    AliasesToExport   = @()
    PrivateData       = @{
        PSData = @{
            Tags       = @('Microsoft365', 'EntraID', 'MicrosoftGraph', 'Offboarding', 'Licensing', 'ITAdmin')
            LicenseUri = 'https://github.com/MikeRiveira/it-admin-scripts/blob/main/LICENSE'
            ProjectUri = 'https://github.com/MikeRiveira/it-admin-scripts'
        }
    }
}
