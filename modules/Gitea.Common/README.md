# Gitea.Common

Shared utilities used by other modules:

- `Resolve-GiteaPath` normalizes a path and reports an explicit error if it is invalid.
- `Test-GiteaPathWithinRoot` checks lexical path containment using Windows case-insensitive comparison.
- `New-GiteaDirectory` creates a directory idempotently, refuses file conflicts, and supports `-WhatIf` / `-Confirm`.
- `Invoke-GiteaProcess` starts a fully qualified executable without a shell, quotes each argument, drains redirected streams, enforces a timeout, and returns the exit code in a structured result.

`Invoke-GiteaProcess` does not log process arguments or output. Stream capture is opt-in with `-CaptureOutput`; returned output is limited to 1 MiB per stream. Captured streams are buffered in memory while the child runs, so callers must only enable capture for bounded, known non-sensitive output. Never pass passwords, tokens, private keys, or other secrets as process arguments.

Path containment is lexical and does not resolve junctions or symbolic links. Callers handling security-sensitive paths must validate reparse points and ACLs separately.
