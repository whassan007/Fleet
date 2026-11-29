# Orchestration remediation status

Branch `fleet/orch-integrated`: `main` (`e1d3089`) + `fleet/planner-authority` + execution-audit fixes.
**Not merged into `main`, not pushed.**

## Verification

Mac Studio, Swift 6.2.3: 711 tests; the only failures are the six environment-dependent tests that also fail on
`e1d3089`. `scripts/bundle.sh` succeeded. One test is skipped on this toolchain. The comparison baseline for
`e1d3089` needed the same two-line `Int64` fix in `PlannerTests` to compile there.
No distributed end-to-end run was made.

## Execution audit, section 16

| Audit test | Status |
|---|---|
| Citation in a standalone paragraph | VERIFIED (unit) |
| Citation outside the transmitted range | VERIFIED (unit): does not ground a finding |
| Valid citation supporting a false claim; React optional callback | NOT IMPLEMENTED (no semantic verification) |
| Failed workers recovered, successful results kept | VERIFIED (unit), bounded recovery path only; the critic's context recovery still re-runs all |
| Saturated host gets no further admission | PARTIALLY VERIFIED: decision functions tested, the wait loop in `LiveAgentRun` is not |
| Stale cloud providers | PARTIALLY: stale/degraded/unknown no longer block; no refresh or quarantine |
| Cold model or large prompt called "stalled" | VERIFIED (unit) |
| Reasoning budget exhausted recovery | NOT IMPLEMENTED |
| Loop-back starts from previous output | NOT CHANGED |
| One authoritative lifecycle state | NOT IMPLEMENTED |
| One effective budget | PARTIALLY: limits are labelled truthfully and coverage is reported; file limits still differ by entry point |
| Wazir or DeepSeek unavailable, no bypass | NOT IMPLEMENTED: neither external tool is integrated |
| Control-plane-only policy | PARTIALLY, with a known bypass below |
| Consistent diagnostic export | PARTIALLY VERIFIED (unit); no real export was inspected |
| Distributed end-to-end run | NOT RUN |

## Known gaps

- **LM Link bypasses control-plane isolation.** An LM Studio endpoint on a remote machine can be linked to the
  control-plane Mac and execute there. The isolation check only inspects the URL.
- Objective-loop build and test commands still run on the control plane.
- Neither routing policy nor budgets are user-configurable. Idle models on one host are chosen alphabetically.
- With nothing loaded or sized, selection has little to go on; no capability measurements exist.
- Real `wazir` and `dsh` are not launched by Fleet (see `ORCHESTRATION_AUTHORITY_AUDIT.md`, written against `276d06e`).
- `HARDCODING_AUDIT.md` was also generated against `276d06e`. The gate baseline includes findings added by `e1d3089`.
- The fixes made in response to review were tested but not reviewed again.

## Who did what

| Worker | Task | Outcome |
|---|---|---|
| Gemini via `agy` | Evidence fix; watchdog and admission | Delivered; one serious gap fixed in review |
| Gemini via `agy` | Targeted recovery; diff review | No output; stopped and replaced by Claude subagents |
| Claude subagents | Review, recovery, budgets, diagnostics | Delivered; the review found five real defects |
| RTX `qwen3-coder:30b` | Diff review | "No defects" in seconds; not meaningful |
| DGX `qwen3.6:35b` | Diff review | Empty, then "no defects" in 1 s; not meaningful |
| LM Studio via Jetson `qwen3.5-4b` | Diff review | No answer; **ran on the control-plane Mac through LM Link** |

## Before merging

Uncommitted work in the main checkout touches `Sources/FleetCLI/RunCommand.swift`, which this branch also changes.
Committed `main` merges cleanly.
