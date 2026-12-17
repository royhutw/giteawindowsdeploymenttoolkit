# Gitea.Database

Current implementation provides `Test-GiteaSQLiteDatabasePath`, a read-only preflight for an explicitly supplied SQLite database file path. It verifies that the configured database directory and the file's parent directory already exist, the file path is lexically contained in the database directory, and whether a target already exists.

The function does not create directories or database files, open or parse an existing file, verify SQLite integrity, apply ACLs, or initialize the Gitea schema. An existing target is reported without modification; callers must not overwrite it without an explicitly approved lifecycle operation and appropriate validation and backup. Gitea itself owns schema initialization. PostgreSQL installation and connection checks are not implemented.

Path containment uses the shared lexical check and does not resolve junctions or symbolic links. This preflight does not validate ACLs or establish that a path is safe against reparse-point redirection; those checks belong to the security/preflight workflow before any database operation.
