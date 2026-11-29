import Foundation

public enum FleetReleaseCategory: String, Codable, Sendable, CaseIterable, Hashable, Identifiable {
    case orchestration = "Orchestration & Routing"
    case quality = "Quality & Intelligence"
    case resilience = "Resilience & Recovery"
    case git = "Git & Release Automation"
    case integrations = "Hub & Model Integrations"
    case experience = "Operator Experience"

    public var id: String { rawValue }

    public var symbol: String {
        switch self {
        case .orchestration: "point.3.connected.trianglepath.dotted"
        case .quality: "checkmark.seal.fill"
        case .resilience: "cross.case.fill"
        case .git: "arrow.triangle.pull"
        case .integrations: "shippingbox.and.arrow.backward.fill"
        case .experience: "sparkles"
        }
    }
}

public struct FleetReleaseHighlight: Codable, Sendable, Equatable, Identifiable, Hashable {
    public var id: String
    public var category: FleetReleaseCategory
    public var title: String
    public var summary: String

    public init(id: String, category: FleetReleaseCategory, title: String, summary: String) {
        self.id = id
        self.category = category
        self.title = title
        self.summary = summary
    }
}

public struct FleetReleaseVersion: Codable, Sendable, Equatable, Identifiable, Hashable {
    public var version: String
    public var tag: String
    public var build: Int
    public var date: String
    public var headline: String
    public var overview: String
    public var isLatest: Bool
    public var highlights: [FleetReleaseHighlight]

    public var id: String { tag }

    public init(
        version: String,
        tag: String,
        build: Int,
        date: String,
        headline: String,
        overview: String,
        isLatest: Bool = false,
        highlights: [FleetReleaseHighlight]
    ) {
        self.version = version
        self.tag = tag
        self.build = build
        self.date = date
        self.headline = headline
        self.overview = overview
        self.isLatest = isLatest
        self.highlights = highlights
    }

    public func toPublicMarkdown() -> String {
        var lines: [String] = [
            "## \(tag) (\(date)) — \(headline)",
            "",
            overview,
            ""
        ]
        for h in highlights {
            lines.append("- **[\(h.category.rawValue)] \(h.title)**: \(h.summary)")
        }
        return lines.joined(separator: "\n")
    }

    public func toShareableAnnouncement() -> String {
        let bullets = highlights.prefix(5).map { "• \($0.title): \($0.summary)" }.joined(separator: "\n")
        return """
        Fleet \(tag) is out — \(headline)

        \(overview)

        Highlights:
        \(bullets)
        """
    }
}

public enum FleetReleaseNotesCatalog {
    public static let currentVersion = "3.1.0"
    public static let currentVersionTag = "v3.1.0"
    public static let currentBuild = 13

    public static let releases: [FleetReleaseVersion] = [
        FleetReleaseVersion(
            version: "3.1.0",
            tag: "v3.1.0",
            build: 13,
            date: "2026-11-29",
            headline: "Live Wazir V3.0 Daemon Cluster, Cross-Language DSSE Verification & Subprocess ACP",
            overview: "Adds live HTTP daemon cluster support (:4801 wazir-gov, :4800 wazir-orch, :4802 wazir-ver), unified TS-to-Swift SPKI Ed25519 DSSE verification, SubprocessAcpTransport, and NVIDIA fleet endpoint probing.",
            isLatest: true,
            highlights: [
                FleetReleaseHighlight(
                    id: "3.1.0-daemons",
                    category: .orchestration,
                    title: "Live 3-Daemon Wazir V3.0 Cluster & Embedded Rekor",
                    summary: "Ships Wazir's HTTP daemon cluster (:4800/:4801/:4802) with embedded RFC 6962 Rekor inclusion proofs so /v3 status, /v3 verify, and /v3 gate execute live end-to-end."
                ),
                FleetReleaseHighlight(
                    id: "3.1.0-wire",
                    category: .quality,
                    title: "Cross-Language TS ↔ Swift CryptoKit DSSE Gate",
                    summary: "Unifies DSSE payload decoding and sha256:<spki> Ed25519 display-only signature inspection between TypeScript WazirVerifierProcess and Swift WazirV3SignatureInspector."
                ),
                FleetReleaseHighlight(
                    id: "3.1.0-acp-nvidia",
                    category: .resilience,
                    title: "Subprocess ACP Transport & NVIDIA Fleet Probing",
                    summary: "Adds SubprocessAcpTransport for pinned deepseek-harness child processes and probeNvidiaFleetEndpoints with automatic gemini_fallback."
                )
            ]
        ),
        FleetReleaseVersion(
            version: "3.0.0",
            tag: "v3.0.0",
            build: 12,
            date: "2026-11-29",
            headline: "Wazir V3.0 Authority Split & Thin Fleet Presentation",
            overview: "Supersedes Fleet-owned trust planes with Wazir V3.0 three-principal separation (wazir-gov, wazir-orch, wazir-ver), DSSE/in-toto v1 + Rekor attestations, Rego/SWE-bench/monotone-down Verifier gates, and DeepSeek ACP untrusted harness quarantine.",
            isLatest: false,
            highlights: [
                FleetReleaseHighlight(
                    id: "3.0.0-authority",
                    category: .orchestration,
                    title: "Three-Principal Wazir V3.0 Kernel & Verifier",
                    summary: "Splits governance (wazir-gov), orchestration (wazir-orch), and verification (wazir-ver) across distinct OS principals and Ed25519 keys with fail-closed signed leases and fencing."
                ),
                FleetReleaseHighlight(
                    id: "3.0.0-attestation",
                    category: .quality,
                    title: "DSSE / in-toto v1 + Rekor Release Gate",
                    summary: "FleetCLI and Fleet.app enforce signed Wazir V3.0 PASSED attestations for the current commit SHA and Rego rubric version via /v3 status, /v3 gate, and /v3 verify."
                ),
                FleetReleaseHighlight(
                    id: "3.0.0-harness",
                    category: .resilience,
                    title: "Untrusted DeepSeek ACP Quarantine & NVIDIA Stack",
                    summary: "Quarantines DeepSeek Harness via ACP with worktree containment and adopts Apache-2.0/MIT/BSD-3 NVIDIA Dynamo, TensorRT-LLM, Model Optimizer, and DCGM."
                )
            ]
        ),
        FleetReleaseVersion(
            version: "1.8.0",
            tag: "v1.8.0",
            build: 11,
            date: "2026-11-28",
            headline: "Execution Integrity, Harness Enforcement & Diagnostic Attribution Accuracy",
            overview: "Enforces agentic capability classification, OS-aware worker runtime handshakes, 11-stage execution lifecycle gates, tool-backed source provenance classification, accurate diagnostic error attribution, and bounded 2-attempt recovery.",
            isLatest: false,
            highlights: [
                FleetReleaseHighlight(
                    id: "1.8.0-harness",
                    category: .orchestration,
                    title: "Agentic Capability Gate & Runtime Handshake",
                    summary: "Blocks inference-only dispatch on repository tasks without a DeepSeek Harness adapter and verifies worker worktree mapping, git revision, permissions, and evidence capture preflight."
                ),
                FleetReleaseHighlight(
                    id: "1.8.0-lifecycle",
                    category: .resilience,
                    title: "11-Stage Execution Lifecycle & Bounded Recovery",
                    summary: "Enforces evidence-backed lifecycle transitions, Wazir lease fencing, source reference provenance classification, and bounded 2-attempt recovery without repeating identical failing configs."
                ),
                FleetReleaseHighlight(
                    id: "1.8.0-diagnostics",
                    category: .quality,
                    title: "Accurate Diagnostic Attribution & Delivery States",
                    summary: "Separates diagnostic triggers from execution failure codes, detection components, and origin components while reporting explicit Wazir/DeepSeek measurement states and delivery statuses."
                )
            ]
        ),
        FleetReleaseVersion(
            version: "1.7.0",
            tag: "v1.7.0",
            build: 10,
            date: "2026-11-28",
            headline: "Comprehensive Execution Observability, Diagnostic Exports & Contradiction Intelligence",
            overview: "Makes every piece of Fleet execution data accessible, selectable, copyable, and exportable with 1-click 25-section reports, per-node context menus, secret redaction, streaming ZIP diagnostic bundles, and deterministic contradiction detection.",
            isLatest: false,
            highlights: [
                FleetReleaseHighlight(
                    id: "1.7.0-observability",
                    category: .experience,
                    title: "1-Click Full Execution Report & Failure Diagnostics",
                    summary: "Copy complete 25-section Markdown reports, compact failure diagnostics, logs, prompts, model responses, evidence, timelines, and configurations from the Flow toolbar."
                ),
                FleetReleaseHighlight(
                    id: "1.7.0-nodes",
                    category: .orchestration,
                    title: "Per-Node Context Menus & Streaming ZIP Bundles",
                    summary: "Right-click any graph node to copy prompts, raw model responses, parsed outputs, metrics, errors, dependencies, or export complete redacted ZIP diagnostic bundles."
                ),
                FleetReleaseHighlight(
                    id: "1.7.0-contradictions",
                    category: .quality,
                    title: "Deterministic Contradiction Detector & Control-Plane Isolation",
                    summary: "Detects illegal transitions, critic/verifier contradictions, ambiguous loop counters, and enforces MacBook Pro control-plane-only orchestration."
                )
            ]
        ),
        FleetReleaseVersion(
            version: "1.6.1",
            tag: "v1.6.1",
            build: 9,
            date: "2026-11-28",
            headline: "P0 Prompt Composer Crash Fix, Gate Hardening & Reliability Telemetry",
            overview: "Eliminates duplicate-key runtime traps in Prompt Composer, hardens acceptance gate validation, adds pre-crash diagnostic journaling and session recovery, and surfaces 12 measured reliability metrics in Quality Center.",
            isLatest: false,
            highlights: [
                FleetReleaseHighlight(
                    id: "1.6.1-gates",
                    category: .resilience,
                    title: "Authoritative Acceptance Gate Validation",
                    summary: "Enforces deterministic gate deduplication, conflict blocking, cross-project isolation, and request-correlated async cancellation."
                ),
                FleetReleaseHighlight(
                    id: "1.6.1-recovery",
                    category: .resilience,
                    title: "Crash Recovery & Remote Job Reconciliation",
                    summary: "Adds bounded pre-crash diagnostic journaling, session lifecycle markers, crash-loop safe mode, and Master DB crash reporting."
                ),
                FleetReleaseHighlight(
                    id: "1.6.1-quality",
                    category: .quality,
                    title: "Quality Center Reliability & Stability Tab",
                    summary: "Exposes 12 measured reliability metrics with denominators, observation periods, data sources, and crash fingerprint evidence links."
                )
            ]
        ),
        FleetReleaseVersion(
            version: "1.6.0",
            tag: "v1.6.0",
            build: 8,
            date: "2026-11-28",
            headline: "Outcome-Driven Quality, Persistent Learning & Solo-Operator Experience",
            overview: "Introduces an outcome-driven Quality Command Center, cross-session persistent learning, and streamlined solo-operator workflows.",
            isLatest: false,
            highlights: [
                FleetReleaseHighlight(
                    id: "1.6-quality",
                    category: .quality,
                    title: "Outcome-Driven Quality Command Center",
                    summary: "Track product maturity, review integrity, and evidence-backed quality scores from a unified workspace."
                ),
                FleetReleaseHighlight(
                    id: "1.6-learning",
                    category: .quality,
                    title: "Persistent Cross-Session Learning",
                    summary: "Retain validated routing and orchestration lessons across sessions so model selection improves over time."
                ),
                FleetReleaseHighlight(
                    id: "1.6-ux",
                    category: .experience,
                    title: "In-App Public Release Notes",
                    summary: "Browse version history, filter by capability area, and copy public-ready release announcements in one click."
                )
            ]
        ),
        FleetReleaseVersion(
            version: "1.5.0",
            tag: "v1.5.0",
            build: 7,
            date: "2026-11-28",
            headline: "Simple Mode & Mission Control for Solo Operators",
            overview: "Adds a focused Simple Mode alongside the full Wired Control Plane, with mission tracking, team rosters, and ship-readiness checks.",
            highlights: [
                FleetReleaseHighlight(
                    id: "1.5-simple",
                    category: .experience,
                    title: "Simple Mode & Command Palette",
                    summary: "Five streamlined views (Today, Missions, Ship, Team, Business) with a unified safety control and quick command palette."
                ),
                FleetReleaseHighlight(
                    id: "1.5-missions",
                    category: .orchestration,
                    title: "Mission Ledger & Live Observers",
                    summary: "Track active and historical missions with persistent state, notifications, and one-click project switching."
                )
            ]
        ),
        FleetReleaseVersion(
            version: "1.4.0",
            tag: "v1.4.0",
            build: 6,
            date: "2026-11-28",
            headline: "Architecture & Quality Audits, Adaptive Critique Cascade & Prompt Studio",
            overview: "Delivers 1-click architecture and quality audits, a redesigned dark-theme Prompt Studio, and multi-tier critique cascades.",
            highlights: [
                FleetReleaseHighlight(
                    id: "1.4-audit",
                    category: .quality,
                    title: "1-Click Project Architecture & Quality Audits",
                    summary: "Generate weighted domain scorecards, verified findings, remediation backlogs, and interactive HTML dashboards."
                ),
                FleetReleaseHighlight(
                    id: "1.4-cascade",
                    category: .orchestration,
                    title: "Adaptive 5-Tier Critique Cascade",
                    summary: "Automatically escalate critique and synthesis to higher-capacity local or frontier models when needed."
                ),
                FleetReleaseHighlight(
                    id: "1.4-flow",
                    category: .experience,
                    title: "Flow Telemetry & Stationary Completed Stages",
                    summary: "Clear per-node duration, token spend, and operator acceptance badges with calm completed-stage visuals."
                )
            ]
        ),
        FleetReleaseVersion(
            version: "1.3.0",
            tag: "v1.3.0",
            build: 5,
            date: "2026-11-28",
            headline: "AI Prompt Architect, Hugging Face Hub & Unsloth Integration",
            overview: "Brings AI-assisted prompt crafting, unified progress quantification, Hugging Face Hub deployment, and Unsloth fine-tuning support.",
            highlights: [
                FleetReleaseHighlight(
                    id: "1.3-hf",
                    category: .integrations,
                    title: "Hugging Face Hub & Unsloth Studio",
                    summary: "Search Hugging Face Hub, deploy Unsloth Dynamic 2.0 GGUF models across your fleet, and generate QLoRA training scripts."
                ),
                FleetReleaseHighlight(
                    id: "1.3-autorun",
                    category: .orchestration,
                    title: "Auto-Run Default & GPU-First Allocation",
                    summary: "Non-destructive workflows auto-run by default and prioritize dedicated GPU nodes and dual-runtime hosts."
                )
            ]
        ),
        FleetReleaseVersion(
            version: "1.2.0",
            tag: "v1.2.0",
            build: 4,
            date: "2026-11-28",
            headline: "Meta-Orchestration, 8 Operating Modes & Self-Improvement",
            overview: "Introduces composable orchestration patterns, 8 versioned operating modes, and bounded L1/L2/L3 self-improvement loops.",
            highlights: [
                FleetReleaseHighlight(
                    id: "1.2-patterns",
                    category: .orchestration,
                    title: "10 Composable Orchestration Patterns",
                    summary: "Support sequential, fan-out/fan-in, DAG, hierarchical team, peer review, and bounded loop topologies."
                ),
                FleetReleaseHighlight(
                    id: "1.2-governance",
                    category: .quality,
                    title: "Governance & Tamper-Evident Audit Trail",
                    summary: "Enforce A0-A5 authority levels, secret redaction, prompt-injection sanitization, and hash-chained audit logs."
                )
            ]
        ),
        FleetReleaseVersion(
            version: "1.1.0",
            tag: "v1.1.0",
            build: 3,
            date: "2026-11-28",
            headline: "Git Operations Workbench & Fault-Tolerant Recovery",
            overview: "Adds distributed Git repository reconciliation, 3-level conflict intelligence, and deterministic failure recovery.",
            highlights: [
                FleetReleaseHighlight(
                    id: "1.1-git",
                    category: .git,
                    title: "Git Operations & Reconciliation Workbench",
                    summary: "Multi-repo discovery, commit DAGs, 3-level conflict analysis, isolated worktree simulation, and rollback checkpoints."
                ),
                FleetReleaseHighlight(
                    id: "1.1-recovery",
                    category: .resilience,
                    title: "Deterministic Recovery Supervisor & Circuit Breakers",
                    summary: "Classify failures, detect correlated incidents, trip circuit breakers, and repair task graphs without losing verified work."
                )
            ]
        ),
        FleetReleaseVersion(
            version: "1.0.0",
            tag: "v1.0.0",
            build: 1,
            date: "2026-11-27",
            headline: "Distributed Local & Cloud Compute Control Plane",
            overview: "Initial release of Fleet: a native macOS control plane and CLI for managing local and cloud AI inference.",
            highlights: [
                FleetReleaseHighlight(
                    id: "1.0-fleet",
                    category: .orchestration,
                    title: "Unified Local & Cloud Compute",
                    summary: "Manage Ollama, LM Studio, MLX, llama.cpp, vLLM, and frontier cloud providers from one native macOS app and CLI."
                ),
                FleetReleaseHighlight(
                    id: "1.0-storage",
                    category: .resilience,
                    title: "Durable SQLite Storage & Multi-Instance Support",
                    summary: "Transactional SQLite WAL persistence and independent Fleet instances per project repository."
                )
            ]
        )
    ]

    public static func fullPublicMarkdown() -> String {
        var lines: [String] = [
            "# Fleet Release Notes",
            "",
            "High-level, public changelog for **Fleet** — the native macOS control plane for distributed local and cloud AI orchestration.",
            ""
        ]
        for release in releases {
            lines.append(release.toPublicMarkdown())
            lines.append("")
            lines.append("---")
            lines.append("")
        }
        return lines.joined(separator: "\n")
    }
}
