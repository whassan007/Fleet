import Foundation

// Shared contract for the honest quality-assessment pipeline.
//
// Principle: a number is shown only when something actually measured it. A dimension or gate
// with no real check is `notMeasured` and is excluded from aggregate scores; it is never
// "passed" by default.

/// Ordered stages of a quality assessment run. The UI renders them as a pipeline.
public enum QualityPipelineStageID: String, CaseIterable, Codable, Sendable, Identifiable {
    case resolveProject
    case scanRepository
    case securityAndPrivacy
    case codeQuality
    case documentation
    case build
    case tests
    case featureMaturity
    case releaseGates
    case scoring
    case report

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .resolveProject: "Resolve project"
        case .scanRepository: "Scan repository"
        case .securityAndPrivacy: "Security & privacy scan"
        case .codeQuality: "Code quality scan"
        case .documentation: "Documentation check"
        case .build: "Build"
        case .tests: "Run tests"
        case .featureMaturity: "Feature maturity"
        case .releaseGates: "Release gates"
        case .scoring: "Score from evidence"
        case .report: "Write web report"
        }
    }

    public var systemImage: String {
        switch self {
        case .resolveProject: "folder"
        case .scanRepository: "doc.text.magnifyingglass"
        case .securityAndPrivacy: "lock.shield"
        case .codeQuality: "chevron.left.forwardslash.chevron.right"
        case .documentation: "book"
        case .build: "hammer"
        case .tests: "checklist"
        case .featureMaturity: "square.stack.3d.up"
        case .releaseGates: "flag.checkered"
        case .scoring: "gauge.with.dots.needle.50percent"
        case .report: "safari"
        }
    }
}

public enum QualityPipelineStageStatus: String, Codable, Sendable, Equatable {
    case pending
    case running
    case passed
    case warning
    case failed
    /// Deliberately not run (e.g. quick mode skips build and tests). Never counts as a pass.
    case skipped
    /// No real check exists or it could not run (tool missing). Never counts as a pass.
    case notMeasured

    public var isTerminal: Bool { self != .pending && self != .running }
    /// Whether the stage produced real evidence (pass, warn or fail all are evidence).
    public var producedEvidence: Bool { self == .passed || self == .warning || self == .failed }
}

public struct QualityPipelineStage: Codable, Sendable, Identifiable, Equatable {
    public var id: QualityPipelineStageID
    public var status: QualityPipelineStageStatus
    /// One plain-language line: what was checked and what was found.
    public var detail: String
    public var startedAt: Date?
    public var finishedAt: Date?
    /// Concrete evidence references (file paths, command lines, counts).
    public var evidence: [String]
    /// Last lines of live output (build/test logs). Capped at `QualityPipelineRun.logTailLimit`.
    public var logTail: [String]

    public init(id: QualityPipelineStageID, status: QualityPipelineStageStatus = .pending, detail: String = "",
                startedAt: Date? = nil, finishedAt: Date? = nil, evidence: [String] = [], logTail: [String] = []) {
        self.id = id
        self.status = status
        self.detail = detail
        self.startedAt = startedAt
        self.finishedAt = finishedAt
        self.evidence = evidence
        self.logTail = logTail
    }

    public var duration: TimeInterval? {
        guard let startedAt else { return nil }
        return (finishedAt ?? Date()).timeIntervalSince(startedAt)
    }
}

/// Whether the run executes the project's build and test commands.
public enum QualityAssessmentDepth: String, Codable, Sendable, CaseIterable {
    /// Static scans only. Build and test stages are `skipped`; their gates are unverified.
    case quick
    /// Static scans plus the project's real build and test commands.
    case full
}

public struct QualityPipelineRun: Codable, Sendable, Equatable {
    public static let logTailLimit = 40

    public var runID: String
    public var projectName: String
    public var projectPath: String
    public var commitSHA: String
    public var depth: QualityAssessmentDepth
    public var startedAt: Date
    public var finishedAt: Date?
    public var stages: [QualityPipelineStage]
    /// Absolute path of the generated `index.html`, once written.
    public var reportPath: String?

    public init(runID: String, projectName: String, projectPath: String, commitSHA: String,
                depth: QualityAssessmentDepth, startedAt: Date = Date()) {
        self.runID = runID
        self.projectName = projectName
        self.projectPath = projectPath
        self.commitSHA = commitSHA
        self.depth = depth
        self.startedAt = startedAt
        self.finishedAt = nil
        self.stages = QualityPipelineStageID.allCases.map { QualityPipelineStage(id: $0) }
        self.reportPath = nil
    }

    public func stage(_ id: QualityPipelineStageID) -> QualityPipelineStage? {
        stages.first { $0.id == id }
    }

    public var isFinished: Bool { finishedAt != nil }
    public var currentStage: QualityPipelineStage? { stages.first { $0.status == .running } }
    public var completedCount: Int { stages.filter { $0.status.isTerminal }.count }
    public var progressFraction: Double { stages.isEmpty ? 0 : Double(completedCount) / Double(stages.count) }

    public mutating func start(_ id: QualityPipelineStageID, detail: String = "", at date: Date = Date()) {
        guard let i = stages.firstIndex(where: { $0.id == id }) else { return }
        stages[i].status = .running
        stages[i].startedAt = date
        stages[i].finishedAt = nil
        if !detail.isEmpty { stages[i].detail = detail }
    }

    public mutating func finish(_ id: QualityPipelineStageID, _ status: QualityPipelineStageStatus,
                                detail: String, evidence: [String] = [], at date: Date = Date()) {
        guard let i = stages.firstIndex(where: { $0.id == id }) else { return }
        if stages[i].startedAt == nil { stages[i].startedAt = date }
        stages[i].status = status
        stages[i].detail = detail
        stages[i].finishedAt = date
        stages[i].evidence = evidence
    }

    public mutating func appendLog(_ id: QualityPipelineStageID, _ line: String) {
        guard let i = stages.firstIndex(where: { $0.id == id }) else { return }
        stages[i].logTail.append(line)
        if stages[i].logTail.count > Self.logTailLimit {
            stages[i].logTail.removeFirst(stages[i].logTail.count - Self.logTailLimit)
        }
    }

    /// Marks every non-terminal stage `notMeasured` (e.g. after an early failure) and ends the run.
    public mutating func close(at date: Date = Date()) {
        for i in stages.indices where !stages[i].status.isTerminal {
            stages[i].status = .notMeasured
            if stages[i].detail.isEmpty { stages[i].detail = "Did not run." }
            stages[i].finishedAt = date
        }
        finishedAt = date
    }
}

/// Receives a snapshot after every pipeline change. Called from any task; hop to the main actor in UI code.
public typealias QualityPipelineObserver = @Sendable (QualityPipelineRun) -> Void

/// Result of really running a project's build or test command.
public struct BuildTestProbeResult: Codable, Sendable, Equatable {
    public enum Kind: String, Codable, Sendable { case build, test }

    public var kind: Kind
    /// The exact command line that ran, e.g. "swift build". Empty when nothing could run.
    public var command: String
    public var exitCode: Int32?
    public var timedOut: Bool
    public var durationSeconds: Double
    /// Parsed from real output. nil when the output format was not recognised (never guessed).
    public var testsTotal: Int?
    public var testsPassed: Int?
    public var testsFailed: Int?
    public var testsSkipped: Int?
    public var outputTail: [String]
    public var status: QualityPipelineStageStatus
    /// Plain-language reason, e.g. "No test command found for this project".
    public var summary: String

    public init(kind: Kind, command: String, exitCode: Int32? = nil, timedOut: Bool = false,
                durationSeconds: Double = 0, testsTotal: Int? = nil, testsPassed: Int? = nil,
                testsFailed: Int? = nil, testsSkipped: Int? = nil, outputTail: [String] = [],
                status: QualityPipelineStageStatus, summary: String) {
        self.kind = kind
        self.command = command
        self.exitCode = exitCode
        self.timedOut = timedOut
        self.durationSeconds = durationSeconds
        self.testsTotal = testsTotal
        self.testsPassed = testsPassed
        self.testsFailed = testsFailed
        self.testsSkipped = testsSkipped
        self.outputTail = outputTail
        self.status = status
        self.summary = summary
    }

    public static func notMeasured(_ kind: Kind, _ summary: String) -> BuildTestProbeResult {
        BuildTestProbeResult(kind: kind, command: "", status: .notMeasured, summary: summary)
    }

    public static func skipped(_ kind: Kind) -> BuildTestProbeResult {
        BuildTestProbeResult(kind: kind, command: "", status: .skipped,
                             summary: "Skipped in quick mode. Run a full assessment to build and test.")
    }
}
