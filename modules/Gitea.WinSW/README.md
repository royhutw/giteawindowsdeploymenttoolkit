# Gitea.WinSW

The current implementation slice stages an already acquired WinSW package binary into a version-specific directory after validating it against the authoritative Package Manifest.

`Install-GiteaWinSWBinary`:

- selects exactly one `winsw` / Windows amd64 entry by explicit version and release channel;
- loads and validates the same schema v2 manifest used by `Gitea.Download`;
- verifies the source file against its manifest SHA-256;
- stages the exact manifest `FileName` under `<DestinationRoot>\<Version>\` without renaming it;
- verifies the staged bytes again and never overwrites a different existing file;
- supports `-WhatIf` and returns a structured result.

This function does not download the package, inspect its executable format or embedded version, invoke WinSW, generate XML, install or control a Windows service, set ACLs, or implement upgrade/rollback. The WinSW release, executable naming, CLI, and XML behavior remain unverified until a specific release is selected and checked against its official documentation and disposable-VM tests. No production release is bundled or implied.
