# PowerShell Implementation Instructions

Apply these rules when editing PowerShell files:

- Target Windows PowerShell 5.1.
- Use approved verbs for public functions.
- Use `Set-StrictMode -Version Latest` and explicit `$ErrorActionPreference`.
- Provide clear Public and Private function boundaries for modules.
- Check process exit codes and capture concise, redacted errors.
- Use `Start-Process` or an equivalent safe invocation pattern with explicit argument arrays and quoting.
- Never include secrets in command-line arguments, logs, or process listings.
- Use `SupportsShouldProcess` for destructive or state-changing operations.
- Make operations idempotent and return structured, machine-readable result objects.
- Preserve existing files and services unless the operation explicitly authorizes modification.
- Validate paths, ACLs, services, accounts, and firewall state before and after changes.
