# PSD1 Configuration Schema

This document defines the initial PSD1 configuration contract for `Gitea.Config`. The PSD1 file is loaded with `Import-PowerShellDataFile` and must be fully validated before any destructive or external operation.

The validator rejects unknown sections/properties so misspellings cannot be silently ignored. Example values such as `PINNED_VERSION` are documentation placeholders, not acceptable release values. Use explicit release versions; `latest` is prohibited.

## General

| Key | Type | Required | Allowed / Rules |
|---|---|---|---|
| `General.InstallationId` | string | Yes | Non-empty, unique deployment identifier |
| `General.DeploymentMode` | string | Yes | `SingleHost`, `SeparateRunnerHost` |
| `General.Environment` | string | No | Deployment label such as `Development`, `Test`, or `Production` |

## Paths

| Key | Type | Required | Allowed / Rules |
|---|---|---|---|
| `Paths.Root` | string | Yes | Absolute Windows path |
| `Paths.Server` | string | Yes | Absolute path under or associated with `Paths.Root` |
| `Paths.Runner` | string | Yes | Absolute path under or associated with `Paths.Root` |
| `Paths.Data` | string | Yes | Absolute path, must not equal `Paths.Server`, `Paths.Runner`, or `Paths.Database` |
| `Paths.Database` | string | Yes | Absolute path; SQLite and PostgreSQL data must be separated appropriately |
| `Paths.Backup` | string | Yes | Absolute path; must not be the only copy location on the source data disk |
| `Paths.State` | string | Yes | Absolute path |
| `Paths.Packages` | string | Yes | Absolute path; may be on disk or removed in online mode |

All paths must be normalized, checked for conflicts, and constrained by DeploymentMode.

## Download

| Key | Type | Required | Allowed / Rules |
|---|---|---|---|
| `Download.Mode` | string | Yes | `Online`, `Offline` |
| `Download.OfflinePackagePath` | string or null | Conditional | Required for `Offline`; must contain the complete pinned packages |
| `Download.VerifyHash` | bool | Yes | Must be `true` for supported installation |

Package manifest entries for Gitea, Runner, PostgreSQL, and WinSW must include version, platform, architecture, source, SHA-256, and download date.

## Gitea

| Key | Type | Required | Allowed / Rules |
|---|---|---|---|
| `Gitea.Version` | string | Yes | Explicit pinned version; `latest` prohibited |
| `Gitea.Domain` | string | Yes | Valid DNS name or host name |
| `Gitea.RootUrl` | string | Yes | Absolute HTTP/HTTPS URL ending in `/` and matching `TLS.Mode` |
| `Gitea.HttpPort` | int | Yes | 1-65535 and not conflicting with another configured port |
| `Gitea.RunMode` | string | No | `prod` for normal Windows service deployment |

## Database

| Key | Type | Required | Allowed / Rules |
|---|---|---|---|
| `Database.Engine` | string | Yes | `SQLite`, `PostgreSQL` |
| `Database.Host` | string | Conditional | Required for PostgreSQL |
| `Database.Port` | int | Conditional | 1-65535; PostgreSQL defaults to 5432 |
| `Database.Name` | string | Conditional | Required for PostgreSQL |
| `Database.User` | string | Conditional | Required for PostgreSQL; must not be `postgres` |

PostgreSQL-only connection values and the `PostgreSQL` section must be omitted for SQLite. A SingleHost PostgreSQL deployment must use a loopback host and listen address. Database Engine is immutable after the installation lock is completed.

## PostgreSQL

| Key | Type | Required | Allowed / Rules |
|---|---|---|---|
| `PostgreSQL.Version` | string | Conditional | Explicit pinned version when Engine is PostgreSQL |
| `PostgreSQL.InstallPath` | string | Conditional | Absolute Windows path |
| `PostgreSQL.DataPath` | string | Conditional | Absolute path; must not overlap Gitea repository/data paths |
| `PostgreSQL.ListenAddress` | string | Conditional | Default `127.0.0.1` for SingleHost |
| `PostgreSQL.ServiceName` | string | Conditional | Name of the PostgreSQL Windows service |

## Accounts

Each account section uses this shape:

| Key | Type | Required | Allowed / Rules |
|---|---|---|---|
| `Enabled` | bool | Yes | Enables account creation/management |
| `AccountType` | string | Yes | `Local`; Domain/gMSA is reserved for a future approved implementation |
| `GroupName` | string | Yes | Local group name |
| `UserName` | string | Yes | Local user name |
| `PasswordMode` | string | Conditional | `Prompt`, `Generate`, `SecretProvider`, `ProtectedFile` |
| `PasswordNeverExpires` | bool | No | Default must be false unless organization policy approves true |

The configuration must not contain a plaintext password. `Accounts.PostgreSQLService` is required only for PostgreSQL deployments.

## Security

| Key | Type | Required | Allowed / Rules |
|---|---|---|---|
| `Security.SecretProvider` | string | Yes | `Prompt`, `Generate`, `SecretProvider`, `ProtectedFile` |

The schema must reject plaintext secret fields, including passwords, tokens, private keys, Gitea `SECRET_KEY`, and Gitea `INTERNAL_TOKEN`.

## Admin

| Key | Type | Required | Allowed / Rules |
|---|---|---|---|
| `Admin.UserName` | string | Yes | Non-empty |
| `Admin.Email` | string | Yes | Valid email address |
| `Admin.PasswordMode` | string | Yes | `Prompt`, `SecretProvider` |

Do not define `Admin.Password` in this file.

## Runner

| Key | Type | Required | Allowed / Rules |
|---|---|---|---|
| `Runner.Enabled` | bool | Yes | |
| `Runner.Version` | string | Conditional | Explicit pinned version when enabled |
| `Runner.DeploymentMode` | string | Conditional | `Local`, `Remote` |
| `Runner.Name` | string | Conditional | Non-empty unique runner name |
| `Runner.Labels` | string[] | Conditional | Explicit labels; require `windows-host` for Host Mode |
| `Runner.WorkDirectory` | string | Conditional | Absolute path; must not overlap Gitea Data or Database paths |

For an enabled Windows Host Runner, the work directory must be under `Paths.Runner`, include the `windows-host` label, and must not use Linux/macOS labels. Service accounts, groups, and Windows service names must be distinct.

## Service

| Key | Type | Required | Allowed / Rules |
|---|---|---|---|
| `Service.Wrapper` | string | Yes | `WinSW` |
| `Service.WrapperVersion` | string | Yes | Explicit pinned version |
| `Service.GiteaServiceName` | string | Yes | Unique Windows service name |
| `Service.RunnerServiceName` | string | Conditional | Required when Runner is enabled |

## Firewall

| Key | Type | Required | Allowed / Rules |
|---|---|---|---|
| `Firewall.Enabled` | bool | Yes | |
| `Firewall.AllowedRemoteAddresses` | string[] | Conditional | Valid IPv4/IPv6 address or CIDR entries |
| `Firewall.HttpPort` | int | Yes | 1-65535; must match `Gitea.HttpPort` |
| `Firewall.HttpsEnabled` | bool | Yes | |

PostgreSQL must not be added to remote firewall rules.

## TLS

| Key | Type | Required | Allowed / Rules |
|---|---|---|---|
| `TLS.Mode` | string | Yes | `HTTP`, `HTTPS` |
| `TLS.CertificatePath` | string or null | Conditional | Required for HTTPS |
| `TLS.PrivateKeyPath` | string or null | Conditional | Required for HTTPS and must remain outside version control |
| `TLS.TrustedCaPath` | string or null | Conditional | Required when using a private CA |
| `TLS.HttpsPort` | int | Conditional | 1-65535; normally 443 |

HTTPS private keys and certificate private material must never be stored in the PSD1 or repository.

## Backup and Restore

| Key | Type | Required | Allowed / Rules |
|---|---|---|---|
| `Backup.Enabled` | bool | Yes | |
| `Backup.RetentionCount` | int | Yes | 1 or greater |
| `Backup.Encrypt` | bool | Yes | Strongly preferred for backups containing secrets |
| `Restore.BackupSource` | string or null | Conditional | Required only for restore operations |
| `Restore.RequireApproval` | bool | Yes | Destructive restore operations require approval |

## Cross-Section Validation

The validator must reject configurations that:

- mix conflicting deployment modes and account requirements;
- place Runner work/data outside a separate, dedicated path;
- expose PostgreSQL beyond loopback on a SingleHost deployment;
- expose database ports through Firewall rules;
- use a mismatched HTTP/HTTPS port and `ROOT_URL`;
- contain forbidden secret keys or plaintext secret values;
- use unpinned package versions;
- repeat a completed installation without an explicit operation mode.

`Gitea.Config` performs structural and cross-section checks only. Host-dependent checks such as file existence, port availability, installed services, account state, ACLs, package contents, and installation-lock comparisons belong to preflight and state-management operations.
