# Architectural Decision Records

## ADR-001: Harden Existing Modular Monolith (Option A)
- **Decision**: Retain Swift + `FleetCore` modular monolith, inject persistent `FleetStorage` in `FleetStore`, and unify `LiveAgentRun` with `DurableExecutionStateMachine`.
- **Rationale**: Lowest migration risk, zero external daemon dependencies, native macOS responsiveness.
