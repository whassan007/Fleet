# Security Policy

## Supported Versions
| Version | Supported |
|---|---|
| 1.5.x | Yes |
| 1.4.x | Security fixes only |
| < 1.4 | No |

## Security Controls
- **No Shell Interpolation**: Subprocess execution uses `ProcessRunner` with explicit executable paths and argument arrays.
- **Credential & Secret Redaction**: `GitHubIntegrationService`, `PreCommitInspectionReport`, `UserBehavioralLearningStore`, and `StartupAndCrashResilienceEngine` automatically redact token patterns (`ghp_`, `sk-`, `AKIA`) before persistence or UI display.
- **Protected Branches & Dirty Files**: `GitWorktreeCoordinator` and `GitHubIntegrationService` block unapproved merges to protected branches and prevent agents from overwriting uncommitted human modifications.
- **Governance Barriers**: `PersistentLearningRegistry` and `GenericAuditAssuranceEngine` block policy candidates or rubric changes that weaken safety or evaluation gates.

## Reporting a Vulnerability
Do not open a public issue with sensitive credentials or exploit payloads. Report security issues privately to the repository maintainers with reproduction steps and affected commit SHA.

## Public repository privacy

Keep host configuration, generated reports, execution logs, screenshots, databases,
build outputs, credentials, and `HANDOFF.md` local. The `reports/` directory is ignored
because even successful audits can contain private hostnames, addresses, paths, or prompts.
Use RFC 5737 documentation addresses, `example.test` DNS names, and synthetic account
names in examples. Production paths must come from configuration or the current environment.

Run `python3 scripts/check-repo-privacy.py --staged` before publishing; CI runs the same
check on tracked contents. Also run a dedicated secret scanner such as Gitleaks with
redacted output when auditing a release. Pattern checks cannot recognize every personal
hostname or secret, so manually review new fixtures and public artifacts.

Removing a file in a new commit does not remove its previous versions. A confirmed
historical exposure requires reviewing all public branches, tags, pull requests, release
assets, and GitHub caches. History replacement changes commit IDs and requires coordinated
publication; any exposed live credentials must also be revoked.
