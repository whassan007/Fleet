# Security Threat Model — Fleet

- Local & Tailscale HTTP endpoints use `NSAllowsArbitraryLoads`.
- Cloud CLIs run via `ProcessRunner` with explicit argument arrays (no shell interpolation).
- GitHub & conflict engines scan for tokens and prompt injection.
- **Action**: Enforce credential redaction in all diagnostic exports and persistent logs.
