#!/usr/bin/env node
import fs from 'node:fs';
import path from 'node:path';

const [, , resultsPath = 'swift-test.log', knownPath = 'Tests/known-failures.json', exitCodeArg = '0'] = process.argv;
const testExitCode = Number.parseInt(exitCodeArg, 10);

function validateEntries(arr, label) {
  if (!Array.isArray(arr)) {
    throw new Error(`${label} in ${knownPath} must be a JSON array`);
  }
  const byId = new Map();
  for (const [idx, entry] of arr.entries()) {
    if (!entry || typeof entry !== 'object') {
      throw new Error(`${label}[${idx}] in ${knownPath} must be an object`);
    }
    for (const field of ['id', 'reason', 'since', 'reviewBy']) {
      if (typeof entry[field] !== 'string' || !entry[field].trim()) {
        throw new Error(`${label}[${idx}].${field} in ${knownPath} must be a non-empty string`);
      }
    }
    if (byId.has(entry.id)) {
      throw new Error(`Duplicate id in ${label} (${knownPath}): ${entry.id}`);
    }
    byId.set(entry.id, entry);
  }
  return byId;
}

function loadConfig(raw) {
  if (Array.isArray(raw)) {
    return {
      knownFailures: validateEntries(raw, 'knownFailures'),
      allowedSkips: new Map(),
    };
  }
  if (raw && typeof raw === 'object') {
    return {
      knownFailures: validateEntries(raw.knownFailures ?? [], 'knownFailures'),
      allowedSkips: validateEntries(raw.allowedSkips ?? [], 'allowedSkips'),
    };
  }
  throw new Error(`${knownPath} must be a JSON object or array`);
}

function parseSwiftTestLog(logText) {
  const passed = new Set();
  const failed = new Map();
  const skipped = new Set();
  let reportedTotal = null;

  // SwiftPM prints the '--build-system native' deprecation warning asynchronously
  // to stderr, which can split a Swift Testing result line mid-stream.
  const normalizedLog = logText.replace(
    /warning: '--build-system native' has been deprecated[^\r\n]*\r?\n/g,
    '',
  );

  for (const line of normalizedLog.split(/\r?\n/)) {
    const runSummary = /^\s*[✔✘]\s+Test run with (\d+) tests(?: in \d+ suites)?\b/.exec(line);
    if (runSummary) {
      reportedTotal = Number.parseInt(runSummary[1], 10);
      continue;
    }
    if (/\brecorded an issue at\b/.test(line)) {
      continue;
    }
    const swiftPass = /^\s*✔\s+Test\s+(.+?)\s+passed\b/.exec(line);
    if (swiftPass) {
      passed.add(swiftPass[1].trim());
      continue;
    }
    const swiftFail = /^\s*✘\s+Test\s+(.+?)\s+failed\b/.exec(line);
    if (swiftFail) {
      failed.set(swiftFail[1].trim(), line.trim());
      continue;
    }
    const swiftSkip = /^\s*(?:➜|◇|✘)\s+Test\s+(.+?)\s+skipped\b/.exec(line);
    if (swiftSkip) {
      skipped.add(swiftSkip[1].trim());
      continue;
    }
    const xcMatch = /^\s*Test Case\s+'([^']+)'\s+(passed|failed)\b/.exec(line);
    if (xcMatch) {
      if (xcMatch[2] === 'passed') passed.add(xcMatch[1].trim());
      else failed.set(xcMatch[1].trim(), line.trim());
    }
  }

  return { passed, failed, skipped, reportedTotal };
}

const knownRaw = JSON.parse(fs.readFileSync(path.resolve(knownPath), 'utf8'));
const { knownFailures, allowedSkips } = loadConfig(knownRaw);
const logText = fs.readFileSync(path.resolve(resultsPath), 'utf8');
const { passed, failed, skipped, reportedTotal } = parseSwiftTestLog(logText);

const parsedTotal = passed.size + failed.size + skipped.size;
const unexpectedFailures = [];
const knownMatches = [];
const staleKnownFailures = [];
const unexpectedSkips = [];
const allowedSkipMatches = [];

for (const [id, detail] of failed.entries()) {
  if (knownFailures.has(id)) {
    knownMatches.push(id);
  } else {
    unexpectedFailures.push({ id, detail });
  }
}

for (const [id, entry] of knownFailures.entries()) {
  if (passed.has(id) || !failed.has(id)) {
    staleKnownFailures.push({
      id,
      status: passed.has(id) ? 'passed' : 'not-failing',
      reason: entry.reason,
    });
  }
}

for (const id of skipped) {
  if (allowedSkips.has(id)) {
    allowedSkipMatches.push(id);
  } else {
    unexpectedSkips.push(id);
  }
}

console.log(
  `Test verification summary: ${passed.size} passed, ${knownMatches.length} known failures, ${unexpectedFailures.length} unexpected failures, ${allowedSkipMatches.length} allowed skips, ${unexpectedSkips.length} unexpected skips (parsed=${parsedTotal}, runnerReported=${reportedTotal ?? 'missing'}, swift test exit=${testExitCode}).`,
);

let hasError = false;

if (reportedTotal === null || parsedTotal !== reportedTotal) {
  console.error(`\nCount reconciliation FAILED: parsed=${parsedTotal} (passed=${passed.size}, failed=${failed.size}, skipped=${skipped.size}) != runner reported=${reportedTotal}`);
  hasError = true;
}

if (unexpectedFailures.length > 0) {
  console.error('\nUnexpected test failures:');
  console.error('| Test ID | Detail |');
  console.error('| --- | --- |');
  for (const item of unexpectedFailures) {
    console.error(`| ${item.id} | ${item.detail} |`);
  }
  hasError = true;
}

if (unexpectedSkips.length > 0) {
  console.error('\nUnexpected skipped tests (no silent skips allowed):');
  console.error('| Test ID |');
  console.error('| --- |');
  for (const id of unexpectedSkips) {
    console.error(`| ${id} |`);
  }
  hasError = true;
}

if (staleKnownFailures.length > 0) {
  console.error('\nStale entries in tests/known-failures.json (remove resolved tests):');
  console.error('| Test ID | Observed Status | Reason |');
  console.error('| --- | --- | --- |');
  for (const item of staleKnownFailures) {
    console.error(`| ${item.id} | ${item.status} | ${item.reason} |`);
  }
  hasError = true;
}

if (Number.isFinite(testExitCode) && testExitCode !== 0 && failed.size === 0) {
  console.error(`\nswift test exited with code ${testExitCode} without individual failing test markers (build/crash failure).`);
  hasError = true;
}

if (hasError) {
  process.exit(1);
}
