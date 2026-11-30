// Fleet Global Product Intelligence & Execution Telemetry Cloudflare Worker (Workers + D1)
export interface Env {
  DB: D1Database;
  ADMIN_ACCESS_TOKEN?: string;
}

const ALLOWED_TELEMETRY_KEYS = new Set([
  'schema_version', 'event_id', 'installation_pseudonym_id', 'event_type',
  'timestamp_utc', 'application_version', 'os_category', 'hardware_class',
  'model_category', 'workflow_category', 'duration_ms', 'outcome',
  'structured_error_code', 'quality_delta_bucket'
]);

const FORBIDDEN_PATTERNS = [
  /\/Users\//i,
  /\/home\//i,
  /C:\\Users\\/i,
  /sk-[A-Za-z0-9_-]{8,}/,
  /ghp_[A-Za-z0-9]{16,}/,
  /AKIA[0-9A-Z]{16}/,
  /\b192\.168\.\d+\.\d+\b/,
  /\b100\.\d+\.\d+\.\d+\b/,
  /"prompt_text"/i,
  /"source_code"/i,
  /"repository_url"/i,
];

const MAX_PAYLOAD_BYTES = 262_144; // 256 KB
const MIN_AGGREGATION_THRESHOLD = 5;

function jsonResponse(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: {
      'content-type': 'application/json; charset=utf-8',
      'cache-control': 'no-store',
      'x-content-type-options': 'nosniff'
    }
  });
}

function isAdminAuthorized(req: Request, env: Env): boolean {
  const cfJwt = req.headers.get('cf-access-jwt-assertion');
  if (cfJwt && cfJwt.length > 20) return true;
  const auth = req.headers.get('authorization') || '';
  if (env.ADMIN_ACCESS_TOKEN && auth === `Bearer ${env.ADMIN_ACCESS_TOKEN}`) return true;
  return false;
}

function containsForbiddenData(rawText: string): boolean {
  return FORBIDDEN_PATTERNS.some((re) => re.test(rawText));
}

export default {
  async fetch(request: Request, env: Env): Promise<Response> {
    const url = new URL(request.url);
    const path = url.pathname;
    const contentLength = Number(request.headers.get('content-length') || 0);
    if (contentLength > MAX_PAYLOAD_BYTES) {
      return jsonResponse({ error: 'PAYLOAD_TOO_LARGE', maxBytes: MAX_PAYLOAD_BYTES }, 413);
    }

    if (request.method === 'POST' && path === '/v1/telemetry/batch') {
      const installToken = request.headers.get('x-fleet-installation-id');
      if (!installToken) return jsonResponse({ error: 'MISSING_INSTALLATION_AUTH' }, 401);

      const rawBody = await request.text();
      if (rawBody.length > MAX_PAYLOAD_BYTES) {
        return jsonResponse({ error: 'PAYLOAD_TOO_LARGE', maxBytes: MAX_PAYLOAD_BYTES }, 413);
      }
      if (containsForbiddenData(rawBody)) {
        return jsonResponse({ error: 'FORBIDDEN_PRIVATE_DATA_DETECTED' }, 400);
      }

      const payload = JSON.parse(rawBody || '{}') as { events?: Record<string, unknown>[] };
      if (!payload || !Array.isArray(payload.events) || payload.events.length > 100) {
        return jsonResponse({ error: 'INVALID_BATCH_PAYLOAD' }, 400);
      }

      const acknowledgedIDs: string[] = [];
      for (const ev of payload.events) {
        for (const k of Object.keys(ev)) {
          if (!ALLOWED_TELEMETRY_KEYS.has(k)) {
            return jsonResponse({ error: 'FORBIDDEN_TELEMETRY_FIELD', field: k }, 400);
          }
        }
        const eventId = String(ev.event_id || '');
        if (!eventId) continue;

        await env.DB.prepare(
          `INSERT OR IGNORE INTO telemetry_events
           (event_id, installation_pseudonym_id, schema_version, event_type, timestamp_utc,
            application_version, os_category, hardware_class, model_category, workflow_category,
            duration_ms, outcome, structured_error_code, quality_delta_bucket)
           VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10, ?11, ?12, ?13, ?14)`
        )
          .bind(
            eventId,
            installToken,
            Number(ev.schema_version || 1),
            String(ev.event_type || ''),
            String(ev.timestamp_utc || ''),
            String(ev.application_version || ''),
            String(ev.os_category || 'macOS'),
            String(ev.hardware_class || 'unspecified'),
            String(ev.model_category || 'none'),
            String(ev.workflow_category || 'general'),
            Number(ev.duration_ms || 0),
            String(ev.outcome || 'other'),
            ev.structured_error_code ? String(ev.structured_error_code) : null,
            ev.quality_delta_bucket ? String(ev.quality_delta_bucket) : null
          )
          .run();
        acknowledgedIDs.push(eventId);
      }
      return jsonResponse({ accepted: acknowledgedIDs.length, acknowledgedIDs });
    }

    if (request.method === 'POST' && path === '/v1/diagnostics/report') {
      const installToken = request.headers.get('x-fleet-installation-id');
      if (!installToken) return jsonResponse({ error: 'MISSING_INSTALLATION_AUTH' }, 401);

      const rawBody = await request.text();
      if (rawBody.length > MAX_PAYLOAD_BYTES) {
        return jsonResponse({ error: 'PAYLOAD_TOO_LARGE', maxBytes: MAX_PAYLOAD_BYTES }, 413);
      }
      if (containsForbiddenData(rawBody)) {
        return jsonResponse({ error: 'FORBIDDEN_PRIVATE_DATA_DETECTED' }, 400);
      }
      const rep = JSON.parse(rawBody || '{}') as Record<string, unknown>;
      const reportID = String(rep.reportID || rep.report_id || '');
      if (!reportID) return jsonResponse({ error: 'MISSING_REPORT_ID' }, 400);

      await env.DB.prepare(
        `INSERT OR IGNORE INTO diagnostic_reports
         (report_id, installation_pseudonym_id, session_id, execution_id, pseudonymous_project_id,
          trigger_type, fleet_version, unified_state, error_code, error_category, severity,
          failing_component, context_valid, recovery_action, recovery_outcome,
          finding_count_discrepancy, payload_json, generated_at_utc)
         VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10, ?11, ?12, ?13, ?14, ?15, ?16, ?17, ?18)`
      )
        .bind(
          reportID,
          installToken,
          String(rep.sessionID || ''),
          String(rep.executionID || ''),
          String(rep.pseudonymousProjectID || ''),
          String(rep.trigger || ''),
          String(rep.fleetVersion || ''),
          String(rep.unifiedState || ''),
          String(rep.errorCode || ''),
          String(rep.errorCategory || ''),
          String(rep.severity || ''),
          String(rep.failingComponent || ''),
          rep.contextValid ? 1 : 0,
          String(rep.recoveryAction || 'none'),
          String(rep.recoveryOutcome || ''),
          Number(rep.findingCountDiscrepancy || 0),
          rawBody,
          String(rep.generatedAtUTC || new Date().toISOString())
        )
        .run();

      return jsonResponse({ acknowledgedID: reportID, status: 'Uploaded' });
    }

    if (request.method === 'POST' && path === '/v1/crash/report') {
      const installToken = request.headers.get('x-fleet-installation-id');
      if (!installToken) return jsonResponse({ error: 'MISSING_INSTALLATION_AUTH' }, 401);

      const rawBody = await request.text();
      if (rawBody.length > MAX_PAYLOAD_BYTES) {
        return jsonResponse({ error: 'PAYLOAD_TOO_LARGE', maxBytes: MAX_PAYLOAD_BYTES }, 413);
      }
      if (containsForbiddenData(rawBody)) {
        return jsonResponse({ error: 'FORBIDDEN_PRIVATE_DATA_DETECTED' }, 400);
      }
      const crash = JSON.parse(rawBody || '{}') as Record<string, unknown>;
      const crashID = String(crash.crash_id || crash.crashID || '');
      if (!crashID) return jsonResponse({ error: 'MISSING_CRASH_ID' }, 400);

      await env.DB.prepare(
        `INSERT OR IGNORE INTO crash_reports
         (crash_id, installation_pseudonym_id, app_version, build_number, os_category,
          component, crash_fingerprint, error_category, correlated_session_id, timestamp_utc)
         VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10)`
      )
        .bind(
          crashID,
          installToken,
          String(crash.app_version || ''),
          String(crash.build_number || ''),
          String(crash.os_category || 'macOS'),
          String(crash.component || 'unknown'),
          String(crash.crash_fingerprint || ''),
          String(crash.error_category || ''),
          crash.correlated_session_id ? String(crash.correlated_session_id) : null,
          String(crash.timestamp_utc || new Date().toISOString())
        )
        .run();

      return jsonResponse({ acknowledgedID: crashID, status: 'Uploaded' });
    }

    if (request.method === 'GET' && path === '/v1/intelligence/patterns') {
      const rows = await env.DB.prepare(
        `SELECT * FROM global_patterns WHERE sample_size >= ?1 ORDER BY sample_size DESC`
      )
        .bind(MIN_AGGREGATION_THRESHOLD)
        .all();
      return jsonResponse({ patterns: rows.results || [], minThreshold: MIN_AGGREGATION_THRESHOLD });
    }

    if (request.method === 'GET' && path === '/v1/intelligence/version') {
      return jsonResponse({ schemaVersion: 2, status: 'healthy' });
    }

    if (request.method === 'DELETE' && path === '/v1/telemetry/installation') {
      const installToken = request.headers.get('x-fleet-installation-id');
      if (!installToken) return jsonResponse({ error: 'MISSING_INSTALLATION_AUTH' }, 401);
      await env.DB.prepare(`DELETE FROM telemetry_events WHERE installation_pseudonym_id = ?1`).bind(installToken).run();
      await env.DB.prepare(`DELETE FROM diagnostic_reports WHERE installation_pseudonym_id = ?1`).bind(installToken).run();
      await env.DB.prepare(`DELETE FROM crash_reports WHERE installation_pseudonym_id = ?1`).bind(installToken).run();
      await env.DB.prepare(`DELETE FROM installations WHERE installation_pseudonym_id = ?1`).bind(installToken).run();
      return jsonResponse({ deleted: true });
    }

    if (path.startsWith('/v1/admin/')) {
      if (!isAdminAuthorized(request, env)) {
        return jsonResponse({ error: 'UNAUTHORIZED_ADMIN' }, 403);
      }
      await env.DB.prepare(
        `INSERT INTO audit_log (id, action, actor, timestamp_utc, detail) VALUES (?1, ?2, ?3, ?4, ?5)`
      )
        .bind(crypto.randomUUID(), 'admin_query', 'developer_admin', new Date().toISOString(), path)
        .run();

      if (path === '/v1/admin/overview' || path === '/v1/admin/analytics') {
        const totals = await env.DB.prepare(
          `SELECT COUNT(*) AS events, COUNT(DISTINCT installation_pseudonym_id) AS installations FROM telemetry_events`
        ).first();
        const diagnostics = await env.DB.prepare(
          `SELECT error_code, failing_component, COUNT(*) AS cnt FROM diagnostic_reports GROUP BY error_code, failing_component ORDER BY cnt DESC`
        ).all();
        return jsonResponse({ overview: totals, diagnosticClusters: diagnostics.results || [] });
      }
      const models = await env.DB.prepare(
        `SELECT model_category, outcome, COUNT(*) AS cnt FROM telemetry_events GROUP BY model_category, outcome`
      ).all();
      return jsonResponse({ endpoint: path, rows: models.results || [] });
    }

    return jsonResponse({ error: 'NOT_FOUND' }, 404);
  }
};
