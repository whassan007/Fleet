-- Fleet Global Product Intelligence & Execution Telemetry D1 Schema (v2)

CREATE TABLE IF NOT EXISTS installations (
    installation_pseudonym_id TEXT PRIMARY KEY,
    enrolled_at_utc TEXT NOT NULL,
    last_seen_utc TEXT NOT NULL,
    app_version TEXT NOT NULL,
    os_category TEXT NOT NULL DEFAULT 'macOS',
    architecture TEXT NOT NULL DEFAULT 'arm64'
);

CREATE TABLE IF NOT EXISTS analytics_sessions (
    session_id TEXT PRIMARY KEY,
    installation_pseudonym_id TEXT NOT NULL,
    app_version TEXT NOT NULL,
    started_at_utc TEXT NOT NULL,
    last_active_utc TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS project_fingerprints (
    pseudonymous_project_id TEXT PRIMARY KEY,
    installation_pseudonym_id TEXT NOT NULL,
    first_seen_utc TEXT NOT NULL,
    last_seen_utc TEXT NOT NULL,
    context_switch_issues INTEGER NOT NULL DEFAULT 0
);

CREATE TABLE IF NOT EXISTS execution_runs (
    execution_id TEXT PRIMARY KEY,
    parent_execution_id TEXT,
    installation_pseudonym_id TEXT NOT NULL,
    session_id TEXT NOT NULL,
    pseudonymous_project_id TEXT NOT NULL,
    app_version TEXT NOT NULL,
    workflow_category TEXT NOT NULL,
    orchestration_pattern TEXT NOT NULL,
    unified_state TEXT NOT NULL,
    context_valid INTEGER NOT NULL DEFAULT 1,
    loop_count INTEGER NOT NULL DEFAULT 1,
    attempt_count INTEGER NOT NULL DEFAULT 1,
    duration_ms INTEGER NOT NULL DEFAULT 0,
    total_tokens INTEGER NOT NULL DEFAULT 0,
    created_at_utc TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS execution_attempts (
    attempt_id TEXT PRIMARY KEY,
    execution_id TEXT NOT NULL,
    attempt_number INTEGER NOT NULL,
    outcome TEXT NOT NULL,
    recovery_triggered INTEGER NOT NULL DEFAULT 0,
    duration_ms INTEGER NOT NULL DEFAULT 0,
    created_at_utc TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS execution_stages (
    stage_id TEXT PRIMARY KEY,
    execution_id TEXT NOT NULL,
    stage_role TEXT NOT NULL,
    state TEXT NOT NULL,
    duration_ms INTEGER NOT NULL DEFAULT 0,
    tokens_used INTEGER NOT NULL DEFAULT 0,
    created_at_utc TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS worker_events (
    event_id TEXT PRIMARY KEY,
    execution_id TEXT NOT NULL,
    installation_pseudonym_id TEXT NOT NULL,
    worker_class TEXT NOT NULL,
    provider_category TEXT NOT NULL,
    model_category TEXT NOT NULL,
    outcome TEXT NOT NULL,
    latency_ms INTEGER NOT NULL DEFAULT 0,
    tokens_used INTEGER NOT NULL DEFAULT 0,
    error_code TEXT,
    timestamp_utc TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS context_validation_events (
    event_id TEXT PRIMARY KEY,
    execution_id TEXT NOT NULL,
    installation_pseudonym_id TEXT NOT NULL,
    pseudonymous_project_id TEXT NOT NULL,
    failing_component TEXT NOT NULL,
    is_valid INTEGER NOT NULL,
    mismatch_category TEXT,
    timestamp_utc TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS diagnostic_reports (
    report_id TEXT PRIMARY KEY,
    installation_pseudonym_id TEXT NOT NULL,
    session_id TEXT NOT NULL,
    execution_id TEXT NOT NULL,
    pseudonymous_project_id TEXT NOT NULL,
    trigger_type TEXT NOT NULL,
    fleet_version TEXT NOT NULL,
    unified_state TEXT NOT NULL,
    error_code TEXT NOT NULL,
    error_category TEXT NOT NULL,
    severity TEXT NOT NULL,
    failing_component TEXT NOT NULL,
    context_valid INTEGER NOT NULL,
    recovery_action TEXT NOT NULL,
    recovery_outcome TEXT NOT NULL,
    finding_count_discrepancy INTEGER NOT NULL DEFAULT 0,
    payload_json TEXT NOT NULL,
    generated_at_utc TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS recovery_events (
    recovery_id TEXT PRIMARY KEY,
    execution_id TEXT NOT NULL,
    installation_pseudonym_id TEXT NOT NULL,
    recovery_action TEXT NOT NULL,
    attempt_number INTEGER NOT NULL,
    succeeded INTEGER NOT NULL,
    timestamp_utc TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS model_metrics (
    metric_id TEXT PRIMARY KEY,
    installation_pseudonym_id TEXT NOT NULL,
    model_category TEXT NOT NULL,
    provider_category TEXT NOT NULL,
    invalid_evidence_count INTEGER NOT NULL DEFAULT 0,
    success_count INTEGER NOT NULL DEFAULT 0,
    failure_count INTEGER NOT NULL DEFAULT 0,
    avg_latency_ms INTEGER NOT NULL DEFAULT 0,
    updated_at_utc TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS user_behavior_events (
    event_id TEXT PRIMARY KEY,
    installation_pseudonym_id TEXT NOT NULL,
    session_id TEXT NOT NULL,
    pseudonymous_project_id TEXT,
    feature_id TEXT NOT NULL,
    action_id TEXT NOT NULL,
    screen_id TEXT NOT NULL,
    duration_ms INTEGER NOT NULL DEFAULT 0,
    abandoned INTEGER NOT NULL DEFAULT 0,
    timestamp_utc TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS feature_usage_metrics (
    feature_id TEXT PRIMARY KEY,
    total_uses INTEGER NOT NULL DEFAULT 0,
    failure_count INTEGER NOT NULL DEFAULT 0,
    abandonment_count INTEGER NOT NULL DEFAULT 0,
    avg_duration_ms INTEGER NOT NULL DEFAULT 0,
    updated_at_utc TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS crash_reports (
    crash_id TEXT PRIMARY KEY,
    installation_pseudonym_id TEXT NOT NULL,
    app_version TEXT NOT NULL,
    build_number TEXT NOT NULL DEFAULT '',
    os_category TEXT NOT NULL,
    component TEXT NOT NULL DEFAULT 'unknown',
    crash_fingerprint TEXT NOT NULL DEFAULT '',
    error_category TEXT NOT NULL,
    correlated_session_id TEXT,
    timestamp_utc TEXT NOT NULL
);
CREATE INDEX IF NOT EXISTS idx_crash_reports_install_ts ON crash_reports(installation_pseudonym_id, timestamp_utc);

CREATE TABLE IF NOT EXISTS product_learning_signals (
    signal_id TEXT PRIMARY KEY,
    category TEXT NOT NULL,
    title TEXT NOT NULL,
    recommendation TEXT NOT NULL,
    sample_size INTEGER NOT NULL,
    confidence REAL NOT NULL,
    affected_versions TEXT NOT NULL,
    updated_at_utc TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS telemetry_delivery_status (
    idempotency_key TEXT PRIMARY KEY,
    installation_pseudonym_id TEXT NOT NULL,
    payload_type TEXT NOT NULL,
    status TEXT NOT NULL,
    acknowledged_at_utc TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS telemetry_events (
    event_id TEXT PRIMARY KEY,
    installation_pseudonym_id TEXT NOT NULL,
    schema_version INTEGER NOT NULL,
    event_type TEXT NOT NULL,
    timestamp_utc TEXT NOT NULL,
    application_version TEXT NOT NULL,
    os_category TEXT NOT NULL,
    hardware_class TEXT NOT NULL,
    model_category TEXT NOT NULL,
    workflow_category TEXT NOT NULL,
    duration_ms INTEGER NOT NULL DEFAULT 0,
    outcome TEXT NOT NULL,
    structured_error_code TEXT,
    quality_delta_bucket TEXT
);

CREATE INDEX IF NOT EXISTS idx_telemetry_install ON telemetry_events(installation_pseudonym_id);
CREATE INDEX IF NOT EXISTS idx_telemetry_type_ts ON telemetry_events(event_type, timestamp_utc);
CREATE INDEX IF NOT EXISTS idx_diag_install_ts ON diagnostic_reports(installation_pseudonym_id, generated_at_utc);
CREATE INDEX IF NOT EXISTS idx_exec_runs_project ON execution_runs(pseudonymous_project_id, created_at_utc);

CREATE TABLE IF NOT EXISTS global_patterns (
    pattern_id TEXT PRIMARY KEY,
    category TEXT NOT NULL,
    title TEXT NOT NULL,
    recommendation TEXT NOT NULL,
    sample_size INTEGER NOT NULL,
    version TEXT NOT NULL,
    updated_at_utc TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS audit_log (
    id TEXT PRIMARY KEY,
    action TEXT NOT NULL,
    actor TEXT NOT NULL,
    timestamp_utc TEXT NOT NULL,
    detail TEXT NOT NULL
);
