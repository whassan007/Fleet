# Goal: Wazir-authorized, auditable orchestration (revision 2)

## Outcome
No model, provider or host is chosen by an unexplained literal. Every assignment is authorized by
Wazir, executed through the DeepSeek Harness lifecycle, recorded in a trace, and shown as recorded.

## Definitions
- **Routing literal**: a model, provider or host name, score, or priority in code that changes which
  worker runs. Move these to versioned policy data.
- **Keep**: protocol constants, parsers, security invariants, safety bounds. Annotate, do not remove.
- **DeepSeek Harness**: the lifecycle runtime (`dsh`, `DeepSeekHarnessRuntimeAdapter`). Never a model.
- **DeepSeek inference model**: an ordinary candidate. A preference for it is policy data, not code.
- **Wazir**: `WazirAuthorityBridge` is the in-app authority. Integrating the external `wazir` CLI
  instead is a separate decision that needs an ADR and the owner's approval. Do not build a third engine.

## Invariants (all phases)
1. Fail closed: a Wazir denial, error or missing lease stops the assignment and is recorded.
2. The control-plane Mac never runs inference, builds or tests, even if it is the only candidate
   or the user pins it.
3. No silent fallback: every substitution records what was wanted, what ran and why.
4. Unmeasured cost, latency or quality is shown as "unmeasured", never estimated into existence.
5. One routing implementation in FleetCore, used by GUI and CLI.
6. Persisted configuration carries a schema version and cannot restore removed routing.
7. No real addresses, user paths or secrets in code, fixtures, reports or traces.

## Phases (each is its own branch and review; stop at each gate)
| Phase | Scope | Exit evidence |
|---|---|---|
| 1 | Planner/worker selection moved from the view into a FleetCore policy with a decision record | Unit tests; no routing literal left in `WorkerPool` |
| 2 | Fail-closed authority: every GUI, CLI and objective-loop assignment goes through Wazir; no throwaway in-memory bridges; no default-to-one-host | Denial test proves nothing executes |
| 3 | Repository audit and migration of remaining routing literals (fallback chains, worker table, gateway defaults) | `reports/HARDCODING_AUDIT.md` plus a test that fails on new routing literals outside policy files |
| 4 | Decision traces (JSON) and the transparency fields in the UI; persisted-config migration | A displayed decision equals the runtime trace for the same run ID |
| 5 | Wazir and DeepSeek containers on the execution canvas: version, health, decisions, failures, timestamps from live state | Screenshot from a real run; patterns and loop-back unchanged |
| 6 | README, ADRs, AGENTS.md, diagrams, `reports/ORCHESTRATION_AUTHORITY_AUDIT.md`, live run | See below |

## Gates
- Build and test on a named remote Mac (`studio`), never on the control plane:
  `swift test --build-system native --build-path .build-test`, then `./scripts/bundle.sh`.
- Pass means no failure that is absent from the `main` baseline run on the same machine and toolchain.
- Live Lorecraft test: a read-only objective, on a named commit. It passes only if the trace shows a
  Wazir authorization and lease for every assignment, a harness session and checkpoint, remote hosts
  only, and an independent completion verdict.
- Merging to `main` requires the owner's approval, and no other agent holding uncommitted work there.

## Reporting
For each phase list what was verified (command and result), what was not, and what remains.
Source code, documentation and mock runs are not evidence of runtime behaviour.
