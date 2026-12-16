# Gitea.Config

Loads PSD1 files with `Import-PowerShellDataFile`, validates the configuration contract, normalizes configured paths, and computes safe configuration differences.

Public commands:

- `Import-GiteaConfiguration` loads and validates a PSD1 file, then returns its path values normalized to absolute paths. Invalid configuration is rejected before it can be used by operational modules.
- `Test-GiteaConfiguration` returns `IsValid`, path-specific `Errors`, and non-fatal policy `Warnings`.
- `Compare-GiteaConfiguration` returns deterministic added, removed, and changed property records. Values under sensitive property names are redacted.

Validation covers required sections and values, strict known-key sets, value types and enums, pinned versions, Windows paths, URL/TLS consistency, ports, path overlap, database/account requirements, Runner mode and labels, firewall ranges, and prohibited secret-bearing fields. It performs no host/service changes and does not check whether configured files, ports, accounts, or services exist; those are preflight responsibilities.
