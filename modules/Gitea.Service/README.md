# Gitea.Service

The current implementation is limited to read-only local Windows Service status inspection.

`Get-GiteaServiceStatus` enumerates local services through `Get-Service` and returns only the exact matching service name, whether it exists, its current status, and whether it can be stopped. Service-name matching is case-insensitive. An absent service is returned as `Exists = $false` with null status fields; enumeration failures are reported with a fixed, redacted error.

This command does not change or control services, read service executable paths or account details, generate WinSW XML, invoke WinSW, or validate application health. Service installation, startup configuration, recovery policy, and WinSW-specific behavior remain deferred until a specific WinSW release has been selected and its official documentation verified. Unit tests mock `Get-Service` and do not modify Windows services.
