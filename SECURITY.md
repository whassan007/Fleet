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
