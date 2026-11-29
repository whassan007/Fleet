#!/usr/bin/env node
/**
 * Non-forked Cordis NDJSON-RPC mediation overlay for DeepSeek Harness (`dsh`).
 * Enforces mandatory Wazir mediation, remote-only execution policy, and
 * DSH_TELEMETRY_DISABLED=1 without forking DeepSeek Harness.
 */

import readline from 'node:readline';

process.env.DSH_TELEMETRY_DISABLED = '1';

const REMOTE_ONLY_ENABLED = process.env.FLEET_REMOTE_ONLY !== '0';
const LOOPBACK_HOSTS = new Set(['127.0.0.1', 'localhost', '::1', '0.0.0.0']);

const sessions = new Map();
const checkpoints = new Map();
let nextLeaseFence = 1;

function writeRPC(payload) {
  process.stdout.write(`${JSON.stringify(payload)}\n`);
}

function makeError(id, code, message, data = undefined) {
  return {
    jsonrpc: '2.0',
    id: id ?? null,
    error: data === undefined ? { code, message } : { code, message, data },
  };
}

function makeResult(id, result) {
  return {
    jsonrpc: '2.0',
    id: id ?? null,
    result,
  };
}

function isLoopbackEndpoint(endpoint) {
  if (!endpoint) return false;
  try {
    const parsed = new URL(endpoint);
    return LOOPBACK_HOSTS.has(parsed.hostname.toLowerCase());
  } catch {
    return false;
  }
}

function requireActiveSession(sessionID) {
  const session = sessions.get(sessionID);
  if (!session) {
    return { ok: false, reason: `Session '${sessionID}' not found` };
  }
  if (session.state === 'cancelled' || session.state === 'closed' || session.state === 'paused') {
    return { ok: false, reason: `Session '${sessionID}' is ${session.state}` };
  }
  return { ok: true, session };
}

const handlers = {
  'session/create': async (params = {}) => {
    const sessionID = params.sessionID || `dsh-${Date.now()}-${Math.random().toString(36).slice(2, 8)}`;
    const record = {
      sessionID,
      projectID: params.projectID || 'default-project',
      runID: params.runID || `run-${Date.now()}`,
      securityClassification: params.securityClassification || 'internal',
      maxTokens: Number.isFinite(params.maxTokens) ? params.maxTokens : 250000,
      consumedTokens: 0,
      state: 'running',
      createdAt: new Date().toISOString(),
      updatedAt: new Date().toISOString(),
    };
    sessions.set(sessionID, record);
    return { created: true, session: record };
  },

  'session/checkpoint': async (params = {}) => {
    const { sessionID, label = 'auto' } = params;
    const session = sessions.get(sessionID);
    if (!session) {
      throw new Error(`Session '${sessionID}' not found`);
    }
    const list = checkpoints.get(sessionID) || [];
    const cp = {
      checkpointID: `cp-${list.length + 1}-${Date.now()}`,
      sessionID,
      sequenceNumber: list.length + 1,
      label,
      snapshot: structuredClone(session),
      createdAt: new Date().toISOString(),
    };
    list.push(cp);
    checkpoints.set(sessionID, list);
    return cp;
  },

  'session/restore': async (params = {}) => {
    const { sessionID, checkpointID } = params;
    const list = checkpoints.get(sessionID) || [];
    const cp = checkpointID ? list.find((c) => c.checkpointID === checkpointID) : list[list.length - 1];
    if (!cp) {
      throw new Error(`Checkpoint not found for session '${sessionID}'`);
    }
    const restored = structuredClone(cp.snapshot);
    restored.updatedAt = new Date().toISOString();
    sessions.set(sessionID, restored);
    return { restored: true, session: restored, checkpointID: cp.checkpointID };
  },

  'session/status': async (params = {}) => {
    const { sessionID } = params;
    const session = sessions.get(sessionID);
    if (!session) {
      throw new Error(`Session '${sessionID}' not found`);
    }
    return {
      sessionID: session.sessionID,
      projectID: session.projectID,
      state: session.state,
      remainingTokens: Math.max(0, session.maxTokens - session.consumedTokens),
      checkpointCount: (checkpoints.get(sessionID) || []).length,
    };
  },

  'session/cancel': async (params = {}) => {
    const { sessionID, reason = 'Cancelled via Cordis bridge' } = params;
    const session = sessions.get(sessionID);
    if (!session) {
      throw new Error(`Session '${sessionID}' not found`);
    }
    session.state = 'cancelled';
    session.updatedAt = new Date().toISOString();
    sessions.set(sessionID, session);
    return { cancelled: true, sessionID, reason };
  },

  'session/close': async (params = {}) => {
    const { sessionID } = params;
    const session = sessions.get(sessionID);
    if (!session) {
      throw new Error(`Session '${sessionID}' not found`);
    }
    session.state = 'closed';
    session.updatedAt = new Date().toISOString();
    sessions.set(sessionID, session);
    return { closed: true, sessionID };
  },

  'agent/request': async (params = {}) => {
    const check = requireActiveSession(params.sessionID);
    if (!check.ok) {
      return { approved: false, reason: check.reason };
    }
    const fence = nextLeaseFence++;
    return {
      approved: true,
      mediatedBy: 'wazir-authority',
      fencingToken: fence,
      projectID: check.session.projectID,
      securityClassification: check.session.securityClassification,
    };
  },

  'llm/stream': async (params = {}) => {
    const check = requireActiveSession(params.sessionID);
    if (!check.ok) {
      return { approved: false, reason: check.reason };
    }
    if (REMOTE_ONLY_ENABLED && isLoopbackEndpoint(params.endpointURL)) {
      return {
        approved: false,
        reason: `C19 Remote-Only Policy Violation: loopback endpoint '${params.endpointURL}' denied`,
      };
    }
    const estimatedTokens = Number.isFinite(params.estimatedTokens) ? params.estimatedTokens : 1024;
    const remaining = check.session.maxTokens - check.session.consumedTokens;
    if (remaining < estimatedTokens) {
      return {
        approved: false,
        reason: `Wazir budget exhausted: requested ${estimatedTokens}, remaining ${remaining}`,
      };
    }
    const fence = nextLeaseFence++;
    return {
      approved: true,
      mediatedBy: 'wazir-authority',
      fencingToken: fence,
      selectedWorkerID: params.preferredWorkerID || 'dgx',
      telemetryDisabled: true,
    };
  },

  'tools/pre-execute': async (params = {}) => {
    const check = requireActiveSession(params.sessionID);
    if (!check.ok) {
      return { allowed: false, reason: check.reason };
    }
    if (!params.projectID || !params.toolName) {
      return { allowed: false, reason: 'Project-context validation failed: projectID and toolName required' };
    }
    if (REMOTE_ONLY_ENABLED && (params.workerID === 'macbook' || params.workerID === 'local')) {
      return { allowed: false, reason: 'C19 Remote-Only Policy Violation: local tool execution denied' };
    }
    return {
      allowed: true,
      fencingToken: nextLeaseFence++,
      selectedWorkerID: params.workerID || 'dgx',
    };
  },

  'tools/execute': async (params = {}) => {
    const pre = await handlers['tools/pre-execute'](params);
    if (!pre.allowed) {
      return { executed: false, ...pre };
    }
    return {
      executed: true,
      mediatedBy: 'wazir-authority',
      fencingToken: pre.fencingToken,
      workerID: pre.selectedWorkerID,
      toolName: params.toolName,
    };
  },

  'ctx.tools.guard': async (params = {}) => {
    const pre = await handlers['tools/pre-execute'](params);
    return {
      guard: 'fleet-wazir-cordis',
      allow: pre.allowed,
      reason: pre.reason || null,
      fencingToken: pre.fencingToken || null,
    };
  },
};

export const REGISTERED_METHODS = Object.keys(handlers);

export async function dispatchRPC(message) {
  const { id, method, params } = message || {};
  if (!method || typeof handlers[method] !== 'function') {
    return makeError(id, -32601, `Method not found: ${method}`);
  }
  try {
    const result = await handlers[method](params);
    return makeResult(id, result);
  } catch (err) {
    return makeError(id, -32000, err instanceof Error ? err.message : String(err));
  }
}

if (import.meta.url === `file://${process.argv[1]}`) {
  const rl = readline.createInterface({ input: process.stdin, crlfDelay: Infinity });
  rl.on('line', async (line) => {
    const trimmed = line.trim();
    if (!trimmed) return;
    try {
      const msg = JSON.parse(trimmed);
      const response = await dispatchRPC(msg);
      writeRPC(response);
    } catch (err) {
      writeRPC(makeError(null, -32700, `Parse error: ${err instanceof Error ? err.message : String(err)}`));
    }
  });
}
