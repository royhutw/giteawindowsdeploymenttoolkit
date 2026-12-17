# Gitea.Config

Loads PSD1 files with `Import-PowerShellDataFile`, validates the configuration contract, normalizes configured paths, and computes safe configuration differences.

Public commands:

- `Import-GiteaConfiguration` loads a PSD1 file with `Import-PowerShellDataFile`, applies the Stable default for WinSW, loads the configured authoritative package manifest, validates it with `Gitea.Download`, and checks that every selected Windows amd64 package version/channel has exactly one matching entry. It then returns configured paths normalized to absolute paths.
- `Test-GiteaConfiguration` returns `IsValid`, path-specific `Errors`, and non-fatal policy `Warnings`. Pass `-PackageManifest` to validate manifest structure and selected package entries; without it, validation is limited to the PSD1 contract.
- `Compare-GiteaConfiguration` returns deterministic added, removed, and changed property records. Values under sensitive property names are redacted.

Validation covers required sections and values, strict known-key sets, value types and enums, pinned versions, WinSW ReleaseChannel and nested service settings, Windows paths, URL/TLS consistency, ports, path overlap, database/account requirements, Runner mode and labels, firewall ranges, and prohibited secret-bearing fields. It performs no host/service changes and does not check whether configured files, ports, accounts, or services exist; those are preflight responsibilities. A PreRelease must be explicitly selected and must match a manifest Approval record containing approver, UTC time, package version, SHA-256, and rationale; field validation does not cryptographically authenticate the approver.
