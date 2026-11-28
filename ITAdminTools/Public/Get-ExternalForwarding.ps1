function Get-ExternalForwarding {
    <#
    .SYNOPSIS
        Finds mailboxes that send mail outside the company, through forwarding or inbox rules.

    .DESCRIPTION
        A forwarding rule to an outside address is one of the first things an attacker sets up
        after taking over a mailbox, and it keeps leaking mail after the password is reset.
        This command checks every mailbox for:

          - Mailbox forwarding (ForwardingSmtpAddress, or ForwardingAddress pointing at an outside contact)
          - Inbox rules that forward, forward as attachment or redirect to an outside address

        An address is "outside" when its domain is not one of the tenant's accepted domains.
        Each row names the mailbox, how the mail leaves, the outside address and whether a copy
        stays in the mailbox. Read-only.

        Needs: Connect-ExchangeOnline (View-Only Recipients or Global Reader is enough).

    .PARAMETER Mailbox
        Check only these mailboxes. By default every user and shared mailbox is checked.

    .PARAMETER SkipInboxRules
        Check mailbox forwarding only. Faster on large tenants, but misses rule-based forwarding.

    .EXAMPLE
        Get-ExternalForwarding | Format-Table Mailbox, Method, Target, Enabled

    .EXAMPLE
        Get-ExternalForwarding -Mailbox casey.morgan@demoauto.test
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [string[]] $Mailbox,

        [switch] $SkipInboxRules
    )

    $internal = @(Get-AcceptedDomain -ErrorAction Stop | ForEach-Object { ([string]$_.DomainName).ToLowerInvariant() })

    function Test-External([string] $Address) {
        if ($Address -notmatch '@([^@\s>\]]+)$') { return $false }
        return $Matches[1].ToLowerInvariant() -notin $internal
    }

    function Get-SmtpAddress([string] $Value) {
        # Rule targets look like '"Name" [SMTP:someone@example.com]'; internal ones use [EX:/o=...].
        if ($Value -match 'SMTP:([^\]\s]+)') { return $Matches[1] }
        if ($Value -match '^[^@\s"]+@[^@\s]+$') { return $Value }
        return $null
    }

    $properties = 'ForwardingAddress', 'ForwardingSmtpAddress', 'DeliverToMailboxAndForward'
    $mailboxes = if ($Mailbox) {
        $Mailbox | ForEach-Object { Get-EXOMailbox -Identity $_ -Properties $properties -ErrorAction Stop }
    }
    else {
        Get-EXOMailbox -ResultSize Unlimited -RecipientTypeDetails 'UserMailbox', 'SharedMailbox' -Properties $properties -ErrorAction Stop
    }

    foreach ($mbx in $mailboxes) {
        $upn = $mbx.UserPrincipalName

        # Mailbox-level forwarding
        $target = $null
        if ($mbx.ForwardingSmtpAddress) {
            $target = ([string]$mbx.ForwardingSmtpAddress) -replace '^smtp:', ''
        }
        elseif ($mbx.ForwardingAddress) {
            $recipient = Get-EXORecipient -Identity ([string]$mbx.ForwardingAddress) -ErrorAction SilentlyContinue
            if ($recipient) { $target = [string]$recipient.PrimarySmtpAddress }
        }
        if ($target -and (Test-External $target)) {
            [pscustomobject]@{
                Mailbox   = $upn
                Method    = 'Mailbox forwarding'
                Target    = $target
                KeepsCopy = [bool]$mbx.DeliverToMailboxAndForward
                Enabled   = $true
                Rule      = $null
            }
        }

        if ($SkipInboxRules) { continue }

        # Inbox rules
        foreach ($rule in @(Get-InboxRule -Mailbox $upn -ErrorAction SilentlyContinue)) {
            $actions = @(
                @{ Method = 'Inbox rule: forward'; Values = $rule.ForwardTo }
                @{ Method = 'Inbox rule: forward as attachment'; Values = $rule.ForwardAsAttachmentTo }
                @{ Method = 'Inbox rule: redirect'; Values = $rule.RedirectTo }
            )
            foreach ($action in $actions) {
                foreach ($value in @($action.Values)) {
                    if (-not $value) { continue }
                    $address = Get-SmtpAddress ([string]$value)
                    if (-not $address -or -not (Test-External $address)) { continue }
                    [pscustomobject]@{
                        Mailbox   = $upn
                        Method    = $action.Method
                        Target    = $address
                        KeepsCopy = $action.Method -ne 'Inbox rule: redirect'
                        Enabled   = [bool]$rule.Enabled
                        Rule      = $rule.Name
                    }
                }
            }
        }
    }
}
