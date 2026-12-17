# Gitea.Runner

The current implementation slice is `Test-GiteaRunnerTargetPaths`, a read-only preflight for the configured Runner installation path and work directory. It verifies absolute paths, requires the work directory to be under the Runner path, rejects overlap with Gitea Data or Database paths, and reports whether the Runner and work-directory targets are absent, empty, or non-empty.

The preflight does not create, delete, or change files or directories. It rejects files where directories are expected and reparse points anywhere in either target path chain. Non-empty targets are flagged for review without returning their contents.

Runner executable naming, configuration format, registration commands and token transport are version-specific and remain unimplemented pending a pinned Runner release and official documentation review. The module does not register or start a Runner, manage service identities or ACLs, inspect `.runner` credentials, or claim that Windows Host Runner jobs are isolated.
