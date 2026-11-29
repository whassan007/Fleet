# ADR-005: Wazir V3.0 Authority Split & Thin Fleet Presentation Boundary

- **Status**: Accepted
- **Date**: 2026-11-29
- **Supersedes**: Fleet-owned trust plane in `authority-model-v2.md` and `ADR-002` in-process authority simulation (`WazirAuthorityBridge`)
- **Repositories**: `/Users/wael/Code/wazir` (V3.0 Governance Kernel, Orchestrator, Verifier) & `/Users/wael/Code/Fleet` (Thin Presentation & Operator CLI)

## Context
In V2, `FleetCore` hosted in-process authority models (`WazirAuthorityBridge`, `DeepSeekHarnessRuntimeAdapter`) while `wazir` carried an AGPL-3.0 copy of PolyForm-NC `Fleet` (`apps/wazir-fleet`). This created both a license conflict (AGPL-3.0 vs PolyForm-NC) and a split-brain trust boundary where the UI app could locally self-certify runs.

## Decision
In **Wazir V3.0**:
1. **License Decoupling**: Remove `wazir/apps/wazir-fleet` and retire `wa fleet:sync`. Fleet (PolyForm-NC) never links AGPL-3.0 code; Wazir runs strictly out-of-process behind typed HTTP/SSE contracts.
2. **Three-Process Privilege & Key Separation**:
   - **Governance Kernel (`wazir-gov`)**: Dedicated OS user & Ed25519 key (`Ed25519-gov`). Owns `PolicyEngine`, append-only hash-chained ledger, hierarchical budgets, and signed fenced capacity leases.
   - **Wazir Orchestrator (`wazir-orch`)**: Dedicated OS user & Ed25519 key (`Ed25519-orch`). Owns scheduler, `worktreeManager`, checkpoints, and untrusted harness drivers (DeepSeek Harness via ACP, NVIDIA Dynamo/TensorRT-LLM/DCGM). Must present a valid `wazir-gov`-signed lease for every stage.
   - **Wazir Verifier (`wazir-ver`)**: Dedicated OS user & Ed25519 key (`Ed25519-ver`). Re-runs deterministic checks in its own isolated sandbox, evaluates an OPA WASM Rego rubric, applies the SWE-bench `FAIL_TO_PASS`/`PASS_TO_PASS` grading rule, runs a **monotone-down** LLM judge (can only lower a verdict, never raise it), and signs verdicts as **DSSE/`in-toto`** attestations logged to a self-hosted **Rekor** transparency log.
3. **Release Gate Invariant**: Production release requires a `wazir-ver`-signed `PASSED` DSSE attestation logged in Rekor matching both the run's `commitSHA` and the current `rubricVersion`.
4. **Thin Fleet**: `Fleet` (`Sources/Fleet`, `Sources/FleetCLI`) is a pure presentation and operator control surface (`WazirV3Client`) that displays kernel/verifier-attested state and never holds local scheduling, budget, or verification authority.
5. **External & NVIDIA Stack Policy**:
   - **Adopted**: DeepSeek Harness via ACP (MIT, pinned), `sigstore-js`, Rekor, OPA WASM, NVIDIA Dynamo, TensorRT-LLM, Model Optimizer, DCGM, NemoClaw/OpenShell (evaluation), NeMo Guardrails (optional).
   - **Excluded**: Restate (BSL 1.1), LiteLLM non-MIT parts, NVIDIA Helix (competing control plane), NVIDIA Evaluator (deprecated December 2026).
