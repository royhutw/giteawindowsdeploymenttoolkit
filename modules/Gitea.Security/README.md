# Gitea.Security

The current implementation slice is `Test-GiteaPrivateKeyLocation`. It performs a read-only check that a private key file exists, is outside an explicitly supplied repository root, and has no reparse point in either path chain. It returns only a status object and never reads or returns file contents. Paths are compared lexically after checking each existing path component for reparse points.

This command does not inspect ACLs, validate key or certificate contents, create or rotate keys, or provide a Secret Provider. Those behaviors require approved permission and provider policies and remain unimplemented. Unit tests use empty files under Pester's temporary test directory and do not access production key material.
