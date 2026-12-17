# Backup and Restore

Backup and restore are separate operations. Implementations must preserve a consistent database, repository, data, configuration, secret, manifest, and service-state set.

The current [Gitea.Backup module](../modules/Gitea.Backup/README.md) implements only a read-only destination path preflight. It does not create backups, establish service or database consistency, generate manifests or hashes, encrypt artifacts, or enforce retention. The [Gitea.Restore module](../modules/Gitea.Restore/README.md) implements only a read-only preflight for independent restore destination roots; it does not validate backup contents or modify target data.

See [Guide.md](../Guide.md) for the detailed workflow and migration acceptance requirements.
