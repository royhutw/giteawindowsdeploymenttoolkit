# Gitea Windows Deployment Toolkit

PowerShell 5.1 toolkit for repeatable, auditable Gitea Server and Gitea Actions Runner lifecycle management on Windows.

## Repository Status

This repository is in the foundation phase. Several modules have tested, deliberately limited slices (configuration, logging, state, package acquisition, account setup, read-only preflight, and manifest-verified WinSW binary staging), but there is no end-to-end deployment flow or implemented lifecycle entry script. See the module READMEs and [Development Handover](docs/Development-Handover.md) for precise scope and known limitations.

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
