# Gitea.State

Maintains the installation state document and the no-clobber `install.lock` marker.

Public commands:

- `Get-GiteaConfigurationHash` creates a deterministic SHA-256 configuration fingerprint while excluding values under secret-bearing property names.
- `Get-GiteaInstallationState` reads and validates state; a missing file is reported as `NOT_INSTALLED`, while malformed or changed state data is rejected.
- `Set-GiteaInstallationState` enforces the documented installation sequence, records stage history and fixed failure codes, and requires an explicitly retry-safe failure before resuming.
- `New-GiteaInstallationLock` writes the deployment identity and configuration hash without overwriting an existing lock.
- `Test-GiteaInstallationLock` checks the lock structure and integrity fingerprint, and optionally reports configuration drift.

State and lock JSON are written as UTF-8 without a BOM via a same-directory temporary file and atomic move/replace. The unkeyed integrity hash detects accidental corruption only; it does not prevent deliberate tampering. This module does not set or verify Windows ACLs, sign state, or manage an operation-wide mutex. Protect the configured state directory using the deployment's approved ACL policy; ACL enforcement and stronger integrity protection remain for the Security module.

Failure history stores only a fixed failure code and a constrained next-step value, not exception messages or process output. The caller must separately record detailed diagnostics through a secret-redacting logger.
