# Gitea.Server

Current implementation provides read-only preflight commands:

- `Test-GiteaServerTargetPaths` validates absolute paths, rejects overlapping Server and Data targets, reports whether each target is absent, empty, or non-empty, and refuses a file or direct reparse point at either directory path. A non-empty target is reported as requiring review; the function does not identify whether its contents are managed by this toolkit.
- `Test-GiteaServerTcpPort` reports whether a TCP port currently appears in the operating system's active listener list. It does not bind or reserve the port; a clear result is only a point-in-time observation and does not guarantee a later bind will succeed.

Run configuration validation with `Gitea.Config` before calling this command. The sample `config.example.psd1` contains placeholder versions and is not a valid deployment configuration.

These limited checks do not validate permissions, ancestor reparse points, services, installation state, packages, Gitea binary version, or configuration compatibility. They do not create, delete, bind, or change directories, files, or ports. Binary preparation, `app.ini`, schema initialization, Admin setup, and health checks remain unimplemented; version-specific behavior must be verified against a pinned Gitea release before implementation.
