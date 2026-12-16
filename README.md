# Gitea Windows Deployment Toolkit

PowerShell 5.1 toolkit for repeatable, auditable Gitea Server and Gitea Actions Runner lifecycle management on Windows.

## Repository Status

This repository is currently in the specification and foundation phase. The implementation scripts and modules will be added incrementally after the architecture and test plan are approved.

## Specification

- Architecture and lifecycle requirements: [Guide.md](Guide.md)
- Example deployment configuration: [config/config.example.psd1](config/config.example.psd1)
- Configuration schema: [config/schema/config.schema.md](config/schema/config.schema.md)
- Copilot repository rules: [.github/copilot-instructions.md](.github/copilot-instructions.md)

## Intended Entry Points

The planned entry points are `Install.ps1`, `Configure.ps1`, `Backup.ps1`, `Restore.ps1`, `Upgrade.ps1`, `Uninstall.ps1`, and `Test-Deployment.ps1`. They are not implemented in this foundation phase.

## Development Baseline

- Windows PowerShell 5.1
- PSD1 configuration
- Pester tests
- Disposable Windows Server VM integration tests
- Official Gitea, Runner, PostgreSQL, and service-wrapper versions pinned before implementation
