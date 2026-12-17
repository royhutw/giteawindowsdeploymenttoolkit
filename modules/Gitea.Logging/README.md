# Gitea.Logging

Writes one structured event per line to a caller-supplied log file.

Public command:

- `Write-GiteaLogEvent` appends an operational or audit event as UTF-8 JSON Lines and supports `-WhatIf` / `-Confirm`. Each record contains a UTC timestamp, severity, operation and installation IDs, module, event type, action, target resource category, result, error code, and safe error summary.

The file path is explicit, and its parent directory must already exist. The module does not create directories, rotate logs, or set/verify ACLs. The caller must choose a protected destination, establish its ACL, and manage retention. Serialize concurrent writes to the same file.

The event schema is intentionally closed: modules, actions, target categories, severities, results, and error codes are validated against fixed values. Installation IDs accept only a bounded, non-secret identifier format. The command accepts no arbitrary message, exception text, process output, command line, connection string, or extra fields. Error summaries are fixed strings selected by error code; rejected input and file errors produce generic messages without echoing supplied values or paths.

Never pass passwords, tokens, private keys, Gitea `SECRET_KEY` / `INTERNAL_TOKEN`, `.runner` contents, secret-bearing connection strings, sensitive command lines, or unredacted process output. This module prevents such data from being added through free-form event fields; it does not inspect arbitrary content supplied through an external channel or establish the trustworthiness of a caller.
