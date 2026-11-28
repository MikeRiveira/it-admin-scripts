# IT Admin Tools for Microsoft 365

[![CI](https://github.com/MikeRiveira/it-admin-scripts/actions/workflows/ci.yml/badge.svg)](https://github.com/MikeRiveira/it-admin-scripts/actions/workflows/ci.yml)
![PowerShell](https://img.shields.io/badge/PowerShell-7.2%2B-blue)
![License](https://img.shields.io/badge/license-MIT-green)

**PowerShell tools for the jobs a multi-site IT team repeats every month:** finding licenses you pay for but don't use, cleaning up stale devices and guests, closing MFA gaps, reviewing vendor access, catching mail quietly forwarded outside the company, and offboarding an employee the same safe way every time.

> I built these for my work as IT Manager for a dealership group with six stores across New York and New Jersey. This public version is generic, and the examples and tests use a fictional company, **Demo Auto Group** (`demoauto.test`).

---

## The tools

| Command | What it answers | Changes anything? |
|---|---|---|
| `Get-LicenseReport` | Which license types have unassigned seats, and which licensed users are disabled or haven't signed in for 60+ days | No |
| `Get-StaleDevice` | Which Entra ID devices haven't checked in for 90+ days, oldest first, optionally for one store's name prefix | No |
| `Get-MfaGap` | Which enabled members can sign in with a password alone, and (with `-IncludeWeak`) who relies only on SMS or voice | No |
| `Get-ExternalForwarding` | Which mailboxes send mail outside the company, through mailbox forwarding or inbox rules (a classic sign of a compromised account) | No |
| `Get-GuestUserReport` | Which guest accounts never accepted their invitation or haven't signed in for 90+ days | No |
| `Get-SharedMailboxLicense` | Which shared mailboxes carry a license they don't need (under 50 GB, no archive, no hold) | No |
| `Get-VendorAccount` | Which vendor, contractor and remote-support accounts still have access, and which are idle, hold an admin role or never expire their password | No |
| `Get-ThirdPartyApp` | Which outside apps hold standing permissions to your tenant (mail, files, directory), and which come from unverified publishers | No |
| `Invoke-UserOffboarding` | Blocks sign-in, revokes sessions, converts the mailbox to shared, removes groups, then removes licenses, logging every step | **Yes**, with `-WhatIf` and a confirmation prompt |

Every command returns objects, so you can sort, filter or send the results anywhere:

```powershell
Get-LicenseReport | Where-Object RowType -eq 'User' | Export-Csv unused-licenses.csv -NoTypeInformation
Get-StaleDevice -Days 60 -NameLike 'HPK-*' | Format-Table
```

## Catch forwarding before it leaks more mail

After an attacker gets into a mailbox, one of the first things they do is add a rule that forwards invoices or payment emails to an outside address. It keeps working after the password is reset. `Get-ExternalForwarding` checks every mailbox's forwarding settings and inbox rules against your accepted domains:

```text
Mailbox                  Method               Target                 Enabled Rule
-------                  ------               ------                 ------- ----
fwd@demoauto.test        Mailbox forwarding   someone@freemail.test  True
ar.clerk@demoauto.test   Inbox rule: forward  paydesk@attacker.test  True    Invoices
```

## Review vendor access

The DMS vendor's support tech, the firewall installer, the marketing agency: outside people get real accounts and outside apps get real permissions, and both outlast the contract. Two commands cover the quarterly vendor review (and the FTC Safeguards Rule's access-control requirement):

```powershell
Get-VendorAccount -InternalCompany 'Demo Auto Group' -FlaggedOnly | Format-Table User, Company, Reason
Get-ThirdPartyApp -FlaggedOnly | Format-Table App, Publisher, ConsentedBy, Reason
```

```text
User                         Company               Reason
----                         -------               ------
netsetup@demoauto.test       Example Networks LLC  no sign-in for 272 days; admin role: Global Administrator
dms.helpdesk@demoauto.test                         password never expires
ext-marketing@demoauto.test  Demo Auto Group       never signed in

App             Publisher            ConsentedBy        Reason
---             ---------            -----------        ------
Example Backup  Example Backup Inc.                     high-risk permissions: Mail.Read
Example CRM     Example CRM Co.      2 user(s)          high-risk permissions: Mail.ReadWrite
Quick Sign      unverified           admin (all users)  unverified publisher with tenant-wide access
```

Vendor accounts are found by a group you name (`-VendorGroupId`, the most reliable), a company name that isn't yours (`-InternalCompany`), or names like `ext-*`, `*vendor*` and `*contractor*`. Sign-ins count both interactive and background logins, so a quiet service account isn't mistaken for an unused one.

## Offboarding, safely

Terminations are where small mistakes cost the most: a forgotten session token, a mailbox deleted with its mail, a license still billing three months later. `Invoke-UserOffboarding` runs the checklist in a fixed order and returns a log you can attach to the HR ticket.

```powershell
# Preview first: nothing changes
Invoke-UserOffboarding casey.morgan@demoauto.test -ConvertMailboxToShared -GrantMailboxAccessTo gm@demoauto.test -WhatIf

# Then run it and keep the log
Invoke-UserOffboarding casey.morgan@demoauto.test -ConvertMailboxToShared -GrantMailboxAccessTo gm@demoauto.test |
    Export-Csv offboarding-casey.morgan.csv -NoTypeInformation
```

```text
Step                 Status  Detail
----                 ------  ------
Block sign-in        Done
Revoke sessions      Done    refresh tokens invalidated
Convert mailbox      Done    now a shared mailbox
Grant mailbox access Done    full access for gm@demoauto.test
Remove from group    Done    Sales - Harbor Point
Remove from group    Skipped All Staff (dynamic membership, updates on its own)
Remove licenses      Done    1 license(s) freed
```

- **The mailbox is converted before licenses are removed**, so no mail is lost.
- **A failed step is logged and the run continues**, so one Graph timeout doesn't leave the account half done.
- **Dynamic groups are skipped**, because they update on their own.

## Get started

1. Install PowerShell 7.2 or later and the Microsoft Graph SDK:
   ```powershell
   Install-Module Microsoft.Graph -Scope CurrentUser
   ```
2. Clone this repo and import the module:
   ```powershell
   Import-Module ./ITAdminTools/ITAdminTools.psd1
   ```
3. Connect with only the scopes you need (each command's help lists them). The Exchange commands also need the `ExchangeOnlineManagement` module:
   ```powershell
   Connect-MgGraph -Scopes 'Organization.Read.All','User.Read.All','AuditLog.Read.All','Device.Read.All'
   Connect-ExchangeOnline
   ```
4. Run `Get-Help Get-LicenseReport -Full` for details and examples.

[`examples/Monthly-Review.ps1`](examples/Monthly-Review.ps1) runs the read-only reports and saves them as CSVs, ready for a monthly review.

## Permissions

| Command | Microsoft Graph scopes |
|---|---|
| `Get-LicenseReport` | `Organization.Read.All`, `User.Read.All`, `AuditLog.Read.All` (sign-in dates need Entra ID P1) |
| `Get-StaleDevice` | `Device.Read.All` |
| `Get-MfaGap` | `AuditLog.Read.All`, `UserAuthenticationMethod.Read.All` (needs Entra ID P1) |
| `Get-ExternalForwarding` | `Connect-ExchangeOnline` (View-Only Recipients or Global Reader) |
| `Get-GuestUserReport` | `User.Read.All`, `AuditLog.Read.All` (sign-in dates need Entra ID P1) |
| `Get-SharedMailboxLicense` | `User.Read.All`, `Organization.Read.All`, plus `Connect-ExchangeOnline` |
| `Get-VendorAccount` | `User.Read.All`, `AuditLog.Read.All`, `RoleManagement.Read.Directory`, `GroupMember.Read.All` |
| `Get-ThirdPartyApp` | `Application.Read.All`, `DelegatedPermissionGrant.Read.All` |
| `Invoke-UserOffboarding` | `User.ReadWrite.All`, `GroupMember.ReadWrite.All`, `Directory.Read.All`, plus `Connect-ExchangeOnline` for mailbox steps |

## Tests

Every Graph and Exchange call is mocked with fictional data, so the [Pester tests](tests/ITAdminTools.Tests.ps1) run without a tenant. CI runs PSScriptAnalyzer and Pester on Windows and Linux.

```powershell
Invoke-Pester ./tests
```

## License

[MIT](LICENSE)

## About me

I'm Michael Riveira, IT Manager for a dealership group across New York and New Jersey. I focus on IT automation, dealership technology, AI tools and agentic workflows. See my [portfolio](https://mikeriveira.github.io/) and [LinkedIn](https://www.linkedin.com/in/michael-riveira-874a06178/).
