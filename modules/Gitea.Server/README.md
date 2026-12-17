# Gitea.Server

Current implementation provides `Test-GiteaServerTargetPaths`, a read-only preflight for the configured Server and Data directories. It validates absolute paths, rejects overlapping targets, reports whether each target is absent, empty, or non-empty, and refuses a file or direct reparse point at either directory path. A non-empty target is reported as requiring review; the function does not identify whether its contents are managed by this toolkit.

Run configuration validation with `Gitea.Config` before calling this command. The sample `config.example.psd1` contains placeholder versions and is not a valid deployment configuration.

This path-only preflight does not validate permissions, ancestor reparse points, ports, services, installation state, packages, Gitea binary version, or configuration compatibility. It does not create, delete, or change directories or files. Binary preparation, `app.ini`, schema initialization, Admin setup, and health checks remain unimplemented; version-specific behavior must be verified against a pinned Gitea release before implementation.
