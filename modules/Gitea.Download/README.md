# Gitea.Download

Acquires explicitly pinned package files from one authoritative JSON package manifest. Online and Offline modes use the same validated package entry and verify acquired bytes against its SHA-256.

Public commands:

- `Import-GiteaPackageManifest` loads a JSON manifest and rejects malformed JSON, unsupported fields, invalid package metadata, duplicate identities/file names, and invalid PreRelease approval records.
- `Test-GiteaPackageManifest` returns structural validation results for schema version 2 manifests.
- `Test-GiteaPackageFile` checks a file against one validated package entry's expected SHA-256.
- `Get-GiteaPackage` selects a package by name, exact version, release channel, platform, and architecture from the manifest, then stages and verifies it before no-clobber placement in the existing destination directory.

Each package entry requires `Name`, `Version`, `ReleaseChannel`, `Platform`, `Architecture`, `Source`, `FileName`, and `SHA256`. PreRelease entries also require `Approval` with `ApprovedBy`, UTC `ApprovedAtUtc`, matching `PackageVersion`, matching `SHA256`, and `Rationale`. Stable entries must not contain `Approval`. Rationale must be sanitized and contain no secrets. Unknown fields are rejected.

The manifest is a versioned JSON lock file with `SchemaVersion: 2` and a `Packages` array. The module reads but never rewrites it; the package destination directory contains only acquired package files, not a second manifest that could become a competing source of truth. `Get-GiteaPackage` returns the path of the manifest it validated. Offline mode requires an existing package directory and the exact manifest `FileName`; it does not fall back to the network.

The module requires a public HTTPS source without URL credentials, query strings, or fragments; source URLs must also be reviewed to ensure their path contains no secrets. It does not choose release URLs, establish source authenticity, inspect archive contents or executable version/architecture, or verify signatures. The manifest's expected hash must come from a separately reviewed source; a hash obtained from the same untrusted server detects transfer corruption but does not prove publisher identity. Signature verification remains unimplemented until a pinned verification method and trust policy are approved.

The PreRelease Approval record is an auditable data record; the module validates required fields and version/hash consistency but does not cryptographically authenticate the approver. Manifest changes require the project's authorized human review process.
