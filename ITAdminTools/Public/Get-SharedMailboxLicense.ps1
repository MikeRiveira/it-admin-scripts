function Get-SharedMailboxLicense {
    <#
    .SYNOPSIS
        Finds licensed shared mailboxes, and says which licenses can probably be removed.

    .DESCRIPTION
        A shared mailbox does not need a license unless it is over 50 GB, has an online archive,
        or is on litigation hold. Mailboxes converted during offboarding often keep the former
        employee's license anyway, and it keeps billing every month.

        For every shared mailbox that has a license, this returns its size, archive and hold
        status, the licenses assigned, and a verdict: "Likely removable", or "Keep" with the reason.
        Read-only.

        Needs: Connect-ExchangeOnline, and Connect-MgGraph -Scopes 'User.Read.All','Organization.Read.All'.

    .PARAMETER SizeLimitGB
        Mailboxes at or above this size need a license. Default 50, the Exchange Online limit
        for unlicensed shared mailboxes.

    .EXAMPLE
        Get-SharedMailboxLicense | Where-Object Verdict -eq 'Likely removable' | Format-Table
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [ValidateRange(1, 1000)]
        [double] $SizeLimitGB = 50
    )

    $skuNames = @{}
    foreach ($sku in @(Get-MgSubscribedSku -All)) { $skuNames[[string]$sku.SkuId] = $sku.SkuPartNumber }

    $mailboxes = Get-EXOMailbox -ResultSize Unlimited -RecipientTypeDetails 'SharedMailbox' -Properties 'ExternalDirectoryObjectId', 'ArchiveStatus', 'LitigationHoldEnabled' -ErrorAction Stop

    foreach ($mbx in $mailboxes) {
        $user = Get-MgUser -UserId $mbx.ExternalDirectoryObjectId -Property 'id', 'assignedLicenses' -ErrorAction SilentlyContinue
        $licenses = @($user.AssignedLicenses | Where-Object { $_ })
        if ($licenses.Count -eq 0) { continue }

        $stats = Get-EXOMailboxStatistics -Identity $mbx.UserPrincipalName -ErrorAction SilentlyContinue
        $sizeGB = $null
        if ($stats -and ([string]$stats.TotalItemSize -match '\(([\d,]+) bytes\)')) {
            $sizeGB = [math]::Round([double]($Matches[1] -replace ',', '') / 1GB, 1)
        }

        $hasArchive = [string]$mbx.ArchiveStatus -eq 'Active'
        $onHold = [bool]$mbx.LitigationHoldEnabled
        $reasons = @()
        if ($null -ne $sizeGB -and $sizeGB -ge $SizeLimitGB) { $reasons += "over $SizeLimitGB GB" }
        if ($hasArchive) { $reasons += 'online archive enabled' }
        if ($onHold) { $reasons += 'litigation hold' }
        if ($null -eq $sizeGB) { $reasons += 'size unknown, check before removing' }

        $names = foreach ($license in $licenses) {
            $id = [string]$license.SkuId
            if ($skuNames.ContainsKey($id)) { $skuNames[$id] } else { $id }
        }
        [pscustomobject]@{
            Mailbox        = $mbx.UserPrincipalName
            Licenses       = ($names | Sort-Object) -join ', '
            SizeGB         = $sizeGB
            Archive        = $hasArchive
            LitigationHold = $onHold
            Verdict        = if ($reasons) { "Keep: $($reasons -join ', ')" } else { 'Likely removable' }
        }
    }
}
