# Gitea.Report

The current implementation slice is `New-GiteaDeploymentReport`. It formats the fixed deployment summary described in `Guide.md` as Markdown or JSON and returns the content to the caller; it does not write files or manage report-directory ACLs.

The function accepts only explicit scalar fields and fixed status choices. It rejects unsafe installation identifiers, unpinned version labels, unsupported status values, and `ROOT_URL` values with credentials, paths, query strings, fragments, or secret-like text. The report currently supports only an origin URL with the root path (`/`). Do not pass passwords, tokens, private keys, connection strings, process output, or arbitrary error text. Callers remain responsible for collecting trustworthy deployment state and storing the returned content in an appropriately protected location.

Operation and audit report rendering, persistence, retention, and integration with lifecycle entry points remain unimplemented.
