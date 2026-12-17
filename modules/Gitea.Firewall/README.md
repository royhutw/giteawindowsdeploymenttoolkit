# Gitea.Firewall

The current implementation slice is `New-GiteaFirewallRulePlan`. It validates the supplied configuration with `Gitea.Config` and returns a deterministic, non-mutating plan containing only inbound TCP rules for the configured Gitea HTTP port and, when enabled, HTTPS port. Rule plans include the required name, description, profile, direction, protocol, local port, remote addresses, action, enabled state, and warnings for unrestricted remote ranges. PostgreSQL and optional Git SSH ports are never included.

The caller must supply explicit Windows Firewall profiles (`Domain`, `Private`, and/or `Public`) when firewall management is enabled. The configuration schema does not yet contain a profile field. This command does not create, inspect, update, or remove host firewall rules and does not establish ownership of an existing rule. Actual firewall changes, ownership verification, audit of before/after state, and disposable-VM integration tests remain unimplemented.
