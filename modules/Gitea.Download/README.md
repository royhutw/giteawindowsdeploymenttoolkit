# Gitea.Download

Acquires explicitly pinned package files from a reviewed HTTPS source or an offline package directory, verifies SHA-256, and writes `packages.manifest.json` in the package cache.

Public commands:

- `Test-GiteaPackageManifest` validates schema version, package identity, source URL, file name, SHA-256, UTC acquisition date, and duplicate identities/file names. Unknown fields are rejected rather than silently discarded.
- `Test-GiteaPackageFile` checks a file against one package entry's expected SHA-256.
- `Get-GiteaPackage` stages an online or offline package, verifies its bytes before moving it into the existing destination directory, then atomically updates the package manifest.

Each package entry contains `Name`, `Version`, `Platform`, `Architecture`, `Source`, `FileName`, `SHA256`, and `DownloadedAtUtc`. The manifest is a versioned JSON object with a `Packages` array. The package cache directory must already exist. Existing destination files are never overwritten; an untracked verified file can be added only when its original download date is supplied. Offline imports require that original date unless an existing manifest entry already records it.

The module requires a public HTTPS source without URL credentials, query strings, or fragments; source URLs must also be reviewed to ensure their path contains no secrets. It does not choose release URLs, establish source authenticity, inspect archive contents or executable version/architecture, or verify signatures. The manifest's expected hash must come from a separately reviewed source; a hash obtained from the same untrusted server detects transfer corruption but does not prove publisher identity. Signature verification remains unimplemented until a pinned verification method and trust policy are approved.

If package bytes are downloaded and verified but writing the manifest fails, the verified package may remain in the cache without a manifest entry; a later run can verify the existing file and complete the manifest. No partial staging file is retained.

Serialize acquisitions that update the same package cache; the module atomically replaces the manifest but does not coordinate concurrent callers.
