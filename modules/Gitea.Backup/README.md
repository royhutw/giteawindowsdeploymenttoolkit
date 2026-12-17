# Gitea.Backup

The current implementation slice is `Test-GiteaBackupTargetPaths`, a read-only preflight for an explicitly supplied backup destination and source paths. It rejects lexical overlap between the destination and any supplied source path, reports whether the destination is absent, empty, or non-empty, and rejects files where a directory is expected or reparse points in the destination path chain.

The preflight does not create, delete, or change files or directories. Non-empty destinations are flagged for review without returning their contents. Callers must provide all source paths that need protection; this command does not determine whether that list includes every database, repository, data, configuration, or secret component.

This slice does not check free space, volume identity, destination ACLs, source-path reparse points, service state, database consistency, encryption, retention, archive contents, or backup manifests and hashes. It does not claim that a destination on another path is on another disk. Consistent backup, encrypted artifacts, manifest generation, and restore validation remain unimplemented pending approved policy and pinned-product verification.
