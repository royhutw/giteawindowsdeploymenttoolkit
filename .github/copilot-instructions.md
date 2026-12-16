# Repository Copilot Instructions

These instructions apply to all implementation and review work in this repository.

## Source of Truth

Before changing code, read `Guide.md` and the relevant file under `docs/` or `config/schema/`. Architecture decisions, lifecycle behavior, and security constraints in `Guide.md` take precedence over assumptions.

## Implementation Baseline

- Target Windows PowerShell 5.1. Do not use PowerShell 7-only syntax or APIs.
- Load PSD1 configuration with `Import-PowerShellDataFile`.
- Use `Set-StrictMode` and explicit error handling.
- Check every external process exit code.
- Use safe process invocation and argument quoting; never build sensitive commands from interpolated strings.
- Keep Server, Runner, database, data, backup, state, and security boundaries separate.
- Implement one module or one acceptance-sized feature at a time.

## Required Safety Rules

- Never place passwords, registration tokens, private keys, Gitea `SECRET_KEY`, Gitea `INTERNAL_TOKEN`, or `.runner` contents in PSD1, Git, logs, test output, or reports.
- Never guess Gitea, Runner, PostgreSQL, WinSW, or Windows CLI behavior. Verify pinned-version official documentation and integration tests.
- Never use `latest` for a formal installation.
- Never use LocalSystem or Administrator as the default service account.
- Never give Runner access to Gitea Data or database resources.
- Never describe Windows Host Runner Mode as isolated. It has no Job-level isolation.
- Never switch SQLite/PostgreSQL, restore, upgrade, or reset identities inside a general Install flow.
- Never overwrite existing data without explicit operation mode, preflight, validation, backup, and approval.
- Never modify real external hosts or services in integration tests. Use explicitly designated disposable test environments.

## State and Operations

- Preserve installation state and lock semantics; support safe resume after interruption.
- Keep Install, Configure, Backup, Restore, Upgrade, and Uninstall as separate operation modes.
- Destructive operations require explicit confirmation and a `WhatIf`/dry-run path.
- Enforce idempotency and do not re-create completed resources.
- Maintain audit logs and deployment reports without secret values.

## Testing

- Unit tests use Pester and must not require real production services or modify real Windows services.
- Integration tests belong in disposable Windows Server VMs.
- Test Pester changes alongside the smallest relevant module or function.
- Tests must cover failure paths, no-clobber behavior, secret redaction, state transitions, and external process exit codes.

## Documentation

- Update the relevant README, runbook, schema, or architecture document with implementation changes.
- Record unresolved CLI, version, permission, and release compatibility assumptions instead of guessing.
