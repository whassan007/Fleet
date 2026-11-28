// Fleet Global Product Intelligence Cloudflare Worker (Workers + D1)
export interface Env {
  DB: D1Database;
  ADMIN_ACCESS_TOKEN?: string;
}

const ALLOWED_KEYS = new Set([
  'schema_version', 'event_id', 'installation_pseudonym_id', 'event_type',
  'timestamp_utc', 'application_version', 'os_category', 'hardware_class',
  'model_category', 'workflow_category', 'duration_ms', 'outcome',
  'structured_error_code', 'quality_delta_bucket'
]);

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

export default {
  async fetch(request: Request, env: Env): Promise<Response> {
    const url = new URL(request.url);
    const path = url.pathname;

    if (request.method === 'POST' && path === '/v1/telemetry/batch') {
      const installToken = request.headers.get('x-fleet-installation-id');
      if (!installToken) return jsonResponse({ error: 'MISSING_INSTALLATION_AUTH' }, 401);

      const payload = (await request.json().catch(() => null)) as { events?: Record<string, unknown>[] } | null;
      if (!payload || !Array.isArray(payload.events) || payload.events.length > 100) {
        return jsonResponse({ error: 'INVALID_BATCH_PAYLOAD' }, 400);
      }

      let accepted = 0;
      for (const ev of payload.events) {
        for (const k of Object.keys(ev)) {
          if (!ALLOWED_KEYS.has(k)) {
            return jsonResponse({ error: 'FORBIDDEN_TELEMETRY_FIELD', field: k }, 400);
          }
        }
        await env.DB.prepare(
          `INSERT OR IGNORE INTO telemetry_events
           (event_id, installation_pseudonym_id, schema_version, event_type, timestamp_utc,
            application_version, os_category, hardware_class, model_category, workflow_category,
            duration_ms, outcome, structured_error_code, quality_delta_bucket)
           VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10, ?11, ?12, ?13, ?14)`
        )
          .bind(
            String(ev.event_id || ''),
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
        accepted += 1;
      }
      return jsonResponse({ accepted });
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
      return jsonResponse({ schemaVersion: 1, status: 'healthy' });
    }

    if (request.method === 'DELETE' && path === '/v1/telemetry/installation') {
      const installToken = request.headers.get('x-fleet-installation-id');
      if (!installToken) return jsonResponse({ error: 'MISSING_INSTALLATION_AUTH' }, 401);
      await env.DB.prepare(`DELETE FROM telemetry_events WHERE installation_pseudonym_id = ?1`).bind(installToken).run();
      await env.DB.prepare(`DELETE FROM installations WHERE installation_pseudonym_id = ?1`).bind(installToken).run();
      return jsonResponse({ deleted: true });
    }

    if (path.startsWith('/v1/admin/')) {
      if (!isAdminAuthorized(request, env)) {
        return jsonResponse({ error: 'UNAUTHORIZED_ADMIN' }, 403);
      }
      if (path === '/v1/admin/overview') {
        const totals = await env.DB.prepare(
          `SELECT COUNT(*) AS events, COUNT(DISTINCT installation_pseudonym_id) AS installations FROM telemetry_events`
        ).first();
        return jsonResponse({ overview: totals });
      }
      const models = await env.DB.prepare(
        `SELECT model_category, outcome, COUNT(*) AS cnt FROM telemetry_events GROUP BY model_category, outcome`
      ).all();
      return jsonResponse({ endpoint: path, rows: models.results || [] });
    }

    return jsonResponse({ error: 'NOT_FOUND' }, 404);
  }
};
