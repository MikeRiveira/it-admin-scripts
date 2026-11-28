function Get-MfaGap {
    <#
    .SYNOPSIS
        Finds enabled users who could sign in with a password alone.

    .DESCRIPTION
        Uses the Entra ID authentication methods registration report to list enabled member
        accounts that have not registered any MFA method, plus accounts that rely only on SMS or
        voice (weaker methods that SIM-swap attacks can bypass). Read-only.

        Needs: Connect-MgGraph -Scopes 'AuditLog.Read.All','UserAuthenticationMethod.Read.All'
        (the registration report needs Entra ID P1 or higher).

    .PARAMETER IncludeWeak
        Also return users whose only MFA methods are SMS or voice calls.

    .EXAMPLE
        Get-MfaGap -IncludeWeak | Sort-Object Gap | Format-Table
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [switch] $IncludeWeak
    )

    $weakOnly = @('mobilePhone', 'alternateMobilePhone', 'officePhone', 'sms', 'voice')
    $registrations = Get-MgReportAuthenticationMethodUserRegistrationDetail -All

    foreach ($r in $registrations) {
        if ($r.UserType -and $r.UserType -ne 'member') { continue }
        $methods = @($r.MethodsRegistered | Where-Object { $_ -and $_ -ne 'password' -and $_ -ne 'email' })
        $gap = $null
        if (-not $r.IsMfaRegistered -or $methods.Count -eq 0) {
            $gap = 'no MFA method registered'
        }
        elseif ($IncludeWeak -and -not ($methods | Where-Object { $_ -notin $weakOnly })) {
            $gap = 'only SMS or voice registered'
        }
        if (-not $gap) { continue }
        [pscustomobject]@{
            User    = $r.UserPrincipalName
            Name    = $r.UserDisplayName
            IsAdmin = [bool]$r.IsAdmin
            Methods = ($methods -join ', ')
            Gap     = $gap
        }
    }
}
