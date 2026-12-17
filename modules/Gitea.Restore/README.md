# Gitea.Restore

The current implementation slice is `Test-GiteaRestoreTargetPaths`, a read-only preflight for multiple independent restore destination roots. It rejects overlapping restore targets and targets that overlap any caller-supplied protected path, reports whether each target is absent, empty, or non-empty, and rejects files where directories are expected or reparse points in a target path chain.

Non-empty targets are flagged for review and are never modified. The caller must supply all relevant destination roots and protected paths, including the backup source and any existing data that must be preserved. The command performs lexical path comparisons; it does not verify protected-path existence, resolve protected-path reparse points, or determine volume identity.

This slice does not read or validate a Backup Manifest, inspect archive contents or hashes, check source/target version or database compatibility, validate free space or ports, request destructive-operation approval, change ACLs, restore files or databases, or switch traffic. A complete Restore operation remains a separately approved destructive workflow and requires a defined manifest contract and disposable-VM validation.
