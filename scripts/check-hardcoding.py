#!/usr/bin/env python3
"""Architectural regression gate for hardcoded orchestration decisions.

Scans tracked sources for the rule classes below. Findings already recorded in the
baseline are tolerated (a ratchet); any new one fails. Legitimate literals go in the
exception registry, which requires an owner, rationale and scope.

This is a line-based heuristic, not syntax-aware analysis: it can miss decisions
spread over several lines and can flag harmless text. It does not detect duplicated
scheduling logic or unversioned policies.

usage: check-hardcoding.py [--update-baseline] [--json OUT] [--self-test]
"""
import argparse
import collections
import fnmatch
import hashlib
import json
import pathlib
import re
import subprocess
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
CONFIG = ROOT / "config" / "hardcoding"
BASELINE = CONFIG / "baseline.json"
EXCEPTIONS = CONFIG / "exceptions.json"

SCAN = ("Sources/", "scripts/", "Cloudflare/", ".github/", "Resources/", "Package.swift")
SUFFIXES = (".swift", ".sh", ".py", ".ts", ".js", ".json", ".toml", ".yml", ".yaml", ".plist")
SKIP = ("scripts/check-hardcoding.py",)

PROVIDER = r"(gemini|claude|codex|openai|deepseek|qwen|nemotron|llama|gpt-|agentworld|antigravity|\bagy\b|ollama|lmstudio)"
HOSTID = r"\"(dgx|jetson|studio|gb10|rtx|legion|macbook|thor|spark)\""

RULES = {
    "ip-address": re.compile(r"(?<![\w.])(?!127\.0\.0\.1|0\.0\.0\.0|255\.)(?:\d{1,3}\.){3}\d{1,3}(?![\w.])"),
    "local-endpoint": re.compile(r"(https?://)?(localhost|127\.0\.0\.1)(:\d+)?"),
    "user-path": re.compile(r"(/Users/|/home/|[A-Z]:\\\\Users\\\\)(?!<|\$|\\\(|you\b|example\b|user\b)[A-Za-z][\w.-]*"),
    "host-identity": re.compile(HOSTID, re.I),
    "provider-preference": re.compile(
        r"(preferred|default|fallback|priority|rank|score)\w*[^\n]{0,80}\"[^\"\n]*" + PROVIDER
        + r"|\.contains\(\"[^\"\n]*" + PROVIDER, re.I),
    "fixed-allocation": re.compile(
        r"\b(maxAgents|agentCount|workerCount|maxWorkers|maxConcurren\w*|maxParallel\w*|concurrencyLimit|retryLimit|maxRetries|maxIterations)\b\s*[:=]\s*(Int\s*=\s*)?\d+", re.I),
}


def files():
    out = subprocess.run(["git", "ls-files", "-z"], cwd=ROOT, capture_output=True, check=True).stdout
    for name in out.decode().split("\0"):
        if name.startswith(SCAN) and name.endswith(SUFFIXES) and name not in SKIP:
            yield name


def redact(text):
    """Never copy addresses or user names into committed artifacts."""
    text = RULES["ip-address"].sub("<ip>", text)
    return re.sub(r"(/Users/|/home/)[A-Za-z][\w.-]*", r"\1<user>", text)


def scan_line(line):
    stripped = line.strip()
    if stripped.startswith("//") or stripped.startswith("#"):
        # Comments cannot route work, but they can still leak addresses and paths.
        return [r for r in ("ip-address", "user-path") if RULES[r].search(line)]
    return [rule for rule, rx in RULES.items() if rx.search(line)]


def fingerprint(path, rule, line):
    return hashlib.sha256(f"{path}\0{rule}\0{' '.join(line.split())}".encode()).hexdigest()[:16]


def scan():
    found = []
    for name in files():
        try:
            lines = (ROOT / name).read_text(encoding="utf-8").splitlines()
        except (UnicodeDecodeError, OSError):
            continue
        for number, line in enumerate(lines, 1):
            for rule in scan_line(line):
                found.append({
                    "fingerprint": fingerprint(name, rule, line), "rule": rule, "file": name,
                    "line": number, "text": redact(line.strip())[:200],
                })
    return found


def load_exceptions():
    if not EXCEPTIONS.exists():
        return []
    entries = json.loads(EXCEPTIONS.read_text())["exceptions"]
    for entry in entries:
        missing = [k for k in ("rule", "path", "owner", "rationale", "scope") if not str(entry.get(k, "")).strip()]
        if missing:
            sys.exit(f"exception registry: entry {entry} is missing {', '.join(missing)}")
    return entries


def excepted(finding, entries):
    return any(e["rule"] == finding["rule"] and fnmatch.fnmatch(finding["file"], e["path"])
               and e.get("match", "") in finding["text"] for e in entries)


def new_findings(found, baseline):
    """Findings beyond the count the baseline allows for each fingerprint."""
    budget = collections.Counter(baseline)
    fresh = []
    for finding in found:
        if budget[finding["fingerprint"]] > 0:
            budget[finding["fingerprint"]] -= 1
        else:
            fresh.append(finding)
    return fresh


def self_test():
    cases = {
        "ip-address": 'let host = "' + ".".join(["10", "1", "2", "3"]) + '"',
        "local-endpoint": 'URL(string: "http://localhost:11434")',
        "user-path": 'let p = "/' + "Users" + '/somebody/Code"',
        "host-identity": 'if h == "dgx" { return 1 }',
        "provider-preference": 'static let preferredPlanners = ["gemini-x"]',
        "fixed-allocation": "let maxWorkers = 8",
    }
    for rule, line in cases.items():
        assert rule in scan_line(line), f"{rule} did not match {line!r}"
    assert not scan_line("let total = items.count"), "false positive on plain code"
    one = {"fingerprint": "a"}
    assert new_findings([one, one], ["a"]) == [one], "a duplicated violation must count as new"
    print("self-test passed")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--update-baseline", action="store_true")
    parser.add_argument("--json", metavar="OUT")
    parser.add_argument("--self-test", action="store_true")
    args = parser.parse_args()
    if args.self_test:
        return self_test()

    entries = load_exceptions()
    found = [f for f in scan() if not excepted(f, entries)]
    if args.json:
        pathlib.Path(args.json).write_text(json.dumps(found, indent=1) + "\n")
    if args.update_baseline:
        CONFIG.mkdir(parents=True, exist_ok=True)
        BASELINE.write_text(json.dumps(
            {"version": 1, "fingerprints": sorted(f["fingerprint"] for f in found)}, indent=1) + "\n")
        print(f"baseline written: {len(found)} tolerated findings")
        return
    if not BASELINE.exists():
        sys.exit("no baseline; run with --update-baseline and review the result")
    fresh = new_findings(found, json.loads(BASELINE.read_text())["fingerprints"])
    for f in fresh:
        print(f"{f['file']}:{f['line']}: new {f['rule']}: {f['text']}")
    print(f"{len(found)} findings, {len(fresh)} new")
    sys.exit(1 if fresh else 0)


if __name__ == "__main__":
    main()
