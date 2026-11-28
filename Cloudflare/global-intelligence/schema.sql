-- Fleet Global Product Intelligence D1 Schema
CREATE TABLE IF NOT EXISTS installations (
    installation_pseudonym_id TEXT PRIMARY KEY,
    enrolled_at_utc TEXT NOT NULL,
    last_seen_utc TEXT NOT NULL,
    app_version TEXT NOT NULL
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
