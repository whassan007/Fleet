# Security & Privacy Policy (`C13`, `C19`, `C23`, `C27`)

## 1. Remote-Only MacBook Control Plane (`C19`)

`RemoteOnlyExecutionPolicy` (`Sources/FleetCore/ControlPlane/RemoteOnlyExecutionGuard.swift`) enforces:
- **No Local Inference**: `validateInferenceEndpoint(url:hostID:isLocalHost:)` rejects `localhost`, `127.0.0.1`, `::1`, `0.0.0.0`, and `hostID == "macbook"` with `RemoteExecutionPolicyViolation.localInferenceDenied`.
- **No Local Workload Execution**: `validateLocalExecution(command:hostID:)` rejects local shell workloads on `macbook` with `RemoteExecutionPolicyViolation.localWorkloadExecutionDenied`, while permitting SSH transport, git metadata reads, Wazir/DeepSeek supervision, and local MacBook Fleet self-build/test (`swift test --build-system native`, `./scripts/bundle.sh`).
- **Locked Feature Flag**: `FleetFeatureFlags.remoteOnlyExecution` defaults to `true`, is locked in `SettingsView.swift`, and `rollbackToSafeBaseline()` never disables it.

## 2. 🔒 Private Task Egress Guard (`C13`)

Tasks with `DeepSeekSecurityClassification.private` (`🔒`) or `privacySensitive == true` are restricted by `RemoteOnlyExecutionPolicy.validatePrivateTaskTarget(workerID:isCloudProvider:authorizedLocalClusterIDs:)` to authorized LAN/Tailscale open-weight cluster workers (`dgx`, `jetson`, `studio`, `rtx`, `gb10`, `legion`). Any cloud provider or unrecognized target throws `RemoteExecutionPolicyViolation.privateTaskEgressDenied`.

## 3. Monotonic Permission Inheritance (`C23`) & Fenced Leases (`C27`)

- **C23**: `DeepSeekSecurityClassification.constrained(byParent:)` enforces `public < internal < confidential < private < restricted` so subagents can never downgrade classification or widen permissions.
- **C27**: Remote worker execution requires an active fenced `WazirCapacityLease`; unleased execution throws `RemoteExecutionPolicyViolation.unleasedWorkerExecutionDenied`.

## 4. Zero Secrets & Audit Trail

- All policy decisions emit `RemoteOnlyAuditEvent` and `WazirAuditEntry` records into `FleetStorage`.
- `DSH_TELEMETRY_DISABLED: "1"` is set in `Resources/DeepSeekBridge/fleet-wazir.cordis.patch.yml`.
- Real IPs, tokens, credentials, and `HANDOFF.md` are strictly excluded from the repository.
