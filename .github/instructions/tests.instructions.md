# Pester Test Instructions

- Organize unit tests under `tests/Unit/`, integration tests under `tests/Integration/`, migration tests under `tests/Migration/`, and shared data under `tests/Fixtures/`.
- Mock external commands in unit tests and assert exit-code handling.
- Never print or fixture plaintext passwords, tokens, private keys, or secret key values.
- Assert that redaction prevents secret exposure in logs and reports.
- Test schema validation, path conflicts, state transitions, lock behavior, and package hash checks.
- Integration tests must run in explicitly designated disposable Windows Server VMs.
- Migration tests must verify both SQLite and PostgreSQL restore behavior without modifying source or destination production hosts.
