function Invoke-UserOffboarding {
    <#
    .SYNOPSIS
        Removes a departing employee's access in the right order, and logs every step.

    .DESCRIPTION
        Runs the standard termination checklist for one Microsoft 365 account:

          1. Block sign-in
          2. Revoke every active session and refresh token
          3. Optionally convert the mailbox to a shared mailbox and grant a manager access
          4. Remove the account from its assigned (non-dynamic) groups
          5. Remove all licenses

        The mailbox is converted before licenses are removed, so mail is not lost. Every step is
        returned as a row (Step, Status, Detail), so the output can be attached to the HR ticket.
        Supports -WhatIf to preview the run, and asks for confirmation by default.

        Needs: Connect-MgGraph -Scopes 'User.ReadWrite.All','GroupMember.ReadWrite.All','Directory.Read.All'
        For -ConvertMailboxToShared or -GrantMailboxAccessTo, also Connect-ExchangeOnline.

    .PARAMETER UserPrincipalName
        The departing user's sign-in name.

    .PARAMETER ConvertMailboxToShared
        Convert the mailbox to a shared mailbox before licenses are removed.

    .PARAMETER GrantMailboxAccessTo
        Give this person (usually the manager) full access to the converted mailbox.

    .PARAMETER KeepGroups
        Leave group memberships in place (for example, when HR wants a short handover period).

    .EXAMPLE
        Invoke-UserOffboarding -UserPrincipalName casey.morgan@demoauto.test -WhatIf

    .EXAMPLE
        Invoke-UserOffboarding casey.morgan@demoauto.test -ConvertMailboxToShared -GrantMailboxAccessTo gm@demoauto.test |
            Export-Csv offboarding-casey.morgan.csv -NoTypeInformation
    #>
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory, Position = 0)]
        [ValidatePattern('^[^@\s]+@[^@\s]+$')]
        [string] $UserPrincipalName,

        [switch] $ConvertMailboxToShared,

        [ValidatePattern('^[^@\s]+@[^@\s]+$')]
        [string] $GrantMailboxAccessTo,

        [switch] $KeepGroups
    )

    function Format-StepResult([string] $Name, [string] $Status, [string] $Detail) {
        [pscustomobject]@{ User = $UserPrincipalName; Step = $Name; Status = $Status; Detail = $Detail; At = (Get-Date).ToUniversalTime().ToString('s') + 'Z' }
    }

    if ($GrantMailboxAccessTo -and -not $ConvertMailboxToShared) {
        throw '-GrantMailboxAccessTo only works together with -ConvertMailboxToShared.'
    }

    $user = Get-MgUser -UserId $UserPrincipalName -Property 'id', 'displayName', 'accountEnabled', 'assignedLicenses' -ErrorAction Stop

    # 1. Block sign-in
    if ($PSCmdlet.ShouldProcess($UserPrincipalName, 'Block sign-in')) {
        try {
            Update-MgUser -UserId $user.Id -AccountEnabled:$false -ErrorAction Stop
            Format-StepResult 'Block sign-in' 'Done' ''
        }
        catch { Format-StepResult 'Block sign-in' 'Failed' $_.Exception.Message }
    }

    # 2. Revoke sessions
    if ($PSCmdlet.ShouldProcess($UserPrincipalName, 'Revoke all sessions')) {
        try {
            $null = Revoke-MgUserSignInSession -UserId $user.Id -ErrorAction Stop
            Format-StepResult 'Revoke sessions' 'Done' 'refresh tokens invalidated'
        }
        catch { Format-StepResult 'Revoke sessions' 'Failed' $_.Exception.Message }
    }

    # 3. Mailbox (before licenses, so mail is kept)
    if ($ConvertMailboxToShared) {
        if (-not (Get-Command -Name Set-Mailbox -ErrorAction SilentlyContinue)) {
            Format-StepResult 'Convert mailbox' 'Skipped' 'run Connect-ExchangeOnline first'
        }
        elseif ($PSCmdlet.ShouldProcess($UserPrincipalName, 'Convert mailbox to shared')) {
            try {
                Set-Mailbox -Identity $UserPrincipalName -Type Shared -ErrorAction Stop
                Format-StepResult 'Convert mailbox' 'Done' 'now a shared mailbox'
                if ($GrantMailboxAccessTo) {
                    $null = Add-MailboxPermission -Identity $UserPrincipalName -User $GrantMailboxAccessTo -AccessRights FullAccess -AutoMapping $true -ErrorAction Stop
                    Format-StepResult 'Grant mailbox access' 'Done' "full access for $GrantMailboxAccessTo"
                }
            }
            catch { Format-StepResult 'Convert mailbox' 'Failed' $_.Exception.Message }
        }
    }

    # 4. Groups
    if ($KeepGroups) {
        Format-StepResult 'Remove from groups' 'Skipped' '-KeepGroups was set'
    }
    else {
        $groups = @(Get-MgUserMemberOf -UserId $user.Id -All | Where-Object { $_.AdditionalProperties['@odata.type'] -eq '#microsoft.graph.group' })
        foreach ($group in $groups) {
            $name = $group.AdditionalProperties['displayName']
            $types = @($group.AdditionalProperties['groupTypes'])
            if ($types -contains 'DynamicMembership') {
                Format-StepResult 'Remove from group' 'Skipped' "$name (dynamic membership, updates on its own)"
                continue
            }
            if ($PSCmdlet.ShouldProcess("$UserPrincipalName from $name", 'Remove group membership')) {
                try {
                    Remove-MgGroupMemberByRef -GroupId $group.Id -DirectoryObjectId $user.Id -ErrorAction Stop
                    Format-StepResult 'Remove from group' 'Done' $name
                }
                catch { Format-StepResult 'Remove from group' 'Failed' "$name (mail-enabled groups must be changed in Exchange): $($_.Exception.Message)" }
            }
        }
        if ($groups.Count -eq 0) { Format-StepResult 'Remove from groups' 'Done' 'no group memberships' }
    }

    # 5. Licenses (last)
    $skuIds = @($user.AssignedLicenses | ForEach-Object { $_.SkuId })
    if ($skuIds.Count -eq 0) {
        Format-StepResult 'Remove licenses' 'Done' 'no licenses assigned'
    }
    elseif ($PSCmdlet.ShouldProcess($UserPrincipalName, "Remove $($skuIds.Count) license(s)")) {
        try {
            $null = Set-MgUserLicense -UserId $user.Id -AddLicenses @() -RemoveLicenses $skuIds -ErrorAction Stop
            Format-StepResult 'Remove licenses' 'Done' "$($skuIds.Count) license(s) freed"
        }
        catch { Format-StepResult 'Remove licenses' 'Failed' $_.Exception.Message }
    }
}
