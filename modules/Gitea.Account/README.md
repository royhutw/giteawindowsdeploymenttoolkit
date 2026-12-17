# Gitea.Account

Creates a dedicated local group and local service account when missing, then ensures that the account is a member of that group.

Public command:

- `New-GiteaLocalServiceAccount` accepts a local group name, local user name, explicit log path, operation ID, installation ID, and (only when creating a missing user) a caller-provided `SecureString`. It is idempotent, supports `-WhatIf` / `-Confirm`, and returns a structured result without returning the password or native account objects.

The command never resets an existing account's password. The caller does not need to supply a password when the user already exists or when using `-WhatIf`. A supplied password is passed only as a `SecureString` to `New-LocalUser`; it is not converted to plaintext, persisted, logged, or included in results. The module does not set `PasswordNeverExpires`, so it leaves the operating-system password policy in effect.

The implementation uses the built-in `Microsoft.PowerShell.LocalAccounts` module and `Gitea.Logging`. It requires an absolute log path whose parent directory already exists, a valid operation GUID, and a non-secret installation identifier. Actual changes append audit events; `-WhatIf` does not write events. The module requires a 64-bit PowerShell process on the supported 64-bit Windows targets. Local user names are checked against the documented 20-character limit and prohibited characters; local group names are limited to 48 characters. Group membership is added using the user's SID string to avoid resolving an ambiguous same-name domain account. The built-in Administrators group and direct membership of the account or target group in it are explicitly refused.

Scope is intentionally limited to local group/user creation and membership. It does not grant `Log on as a service`, configure Windows services, set directory ACLs, generate passwords, or provide a secret store. It checks direct membership of the target account and group in the built-in Administrators group, but does not inspect transitive group nesting or other privileged groups; callers must approve the dedicated group's existing membership and access policy. A failed operation may leave an already-created group or user in place; rerunning is safe and resumes the missing steps.

Unit tests mock all LocalAccounts cmdlets and do not alter host accounts or groups. Microsoft Learn documents the cmdlet parameter contracts and the 32-bit PowerShell restriction, but does not state a supported Windows Server version matrix. Integration behavior on Windows Server 2012 R2 and Windows 10 therefore remains to be verified in explicitly disposable test environments.

References:

- [Microsoft.PowerShell.LocalAccounts module](https://learn.microsoft.com/en-us/powershell/module/microsoft.powershell.localaccounts/?view=powershell-5.1)
- [New-LocalUser](https://learn.microsoft.com/en-us/powershell/module/microsoft.powershell.localaccounts/new-localuser?view=powershell-5.1)
- [New-LocalGroup](https://learn.microsoft.com/en-us/powershell/module/microsoft.powershell.localaccounts/new-localgroup?view=powershell-5.1)
- [Add-LocalGroupMember](https://learn.microsoft.com/en-us/powershell/module/microsoft.powershell.localaccounts/add-localgroupmember?view=powershell-5.1)
