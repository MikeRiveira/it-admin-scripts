# IT Admin Tools for Microsoft 365

[![CI](https://github.com/MikeRiveira/it-admin-scripts/actions/workflows/ci.yml/badge.svg)](https://github.com/MikeRiveira/it-admin-scripts/actions/workflows/ci.yml)
![PowerShell](https://img.shields.io/badge/PowerShell-7.2%2B-blue)
![License](https://img.shields.io/badge/license-MIT-green)

**PowerShell tools for the jobs a multi-site IT team repeats every month:** finding licenses you pay for but don't use, cleaning up stale devices, closing MFA gaps, and offboarding an employee the same safe way every time.

> I built these for my work as IT Manager for a dealership group with six stores across New York and New Jersey. This public version is generic, and the examples and tests use a fictional company, **Demo Auto Group** (`demoauto.test`).

---

## The tools

| Command | What it answers | Changes anything? |
|---|---|---|
| `Get-LicenseReport` | Which license types have unassigned seats, and which licensed users are disabled or haven't signed in for 60+ days | No |
| `Get-StaleDevice` | Which Entra ID devices haven't checked in for 90+ days, oldest first, optionally for one store's name prefix | No |
| `Get-MfaGap` | Which enabled members can sign in with a password alone, and (with `-IncludeWeak`) who relies only on SMS or voice | No |
| `Invoke-UserOffboarding` | Blocks sign-in, revokes sessions, converts the mailbox to shared, removes groups, then removes licenses, logging every step | **Yes**, with `-WhatIf` and a confirmation prompt |

Every command returns objects, so you can sort, filter or send the results anywhere:

```powershell
Get-LicenseReport | Where-Object RowType -eq 'User' | Export-Csv unused-licenses.csv -NoTypeInformation
Get-StaleDevice -Days 60 -NameLike 'HPK-*' | Format-Table
```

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
3. Connect with only the scopes you need (each command's help lists them):
   ```powershell
   Connect-MgGraph -Scopes 'Organization.Read.All','User.Read.All','AuditLog.Read.All','Device.Read.All'
   ```
4. Run `Get-Help Get-LicenseReport -Full` for details and examples.

[`examples/Monthly-Review.ps1`](examples/Monthly-Review.ps1) runs the three read-only reports and saves them as CSVs, ready for a monthly review.

## Permissions

| Command | Microsoft Graph scopes |
|---|---|
| `Get-LicenseReport` | `Organization.Read.All`, `User.Read.All`, `AuditLog.Read.All` (sign-in dates need Entra ID P1) |
| `Get-StaleDevice` | `Device.Read.All` |
| `Get-MfaGap` | `AuditLog.Read.All`, `UserAuthenticationMethod.Read.All` (needs Entra ID P1) |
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
