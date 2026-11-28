# External Architecture Benchmarking

- **Temporal / Prefect**: Durable workflow checkpointing pattern — adopt pattern inside `DurableExecutionStateMachine` without adding external server dependencies.
- **OpenTelemetry**: Structured span/event correlation — adopt correlation IDs (`generationID`, `workflowID`) already started in `PromptDiagnosticEvent`.
- **Open Policy Agent**: Externalized policy gates — keep lightweight Swift `FrameworkPolicyRegistry`.
