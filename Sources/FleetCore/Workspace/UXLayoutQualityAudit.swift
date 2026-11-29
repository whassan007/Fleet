import Foundation

/// Evidence-based UX & layout sub-audit feeding the Quality Center's `uxUiAndAccessibility` dimension.
/// A criterion only counts toward the score when it was actually measured; existence in source is not evidence.
public enum UXCriterionID: String, Codable, Sendable, CaseIterable, Identifiable {
    case responsiveLayout = "responsive_layout"
    case visualHierarchy = "visual_hierarchy"
    case informationDensity = "information_density"
    case typographyReadability = "typography_readability"
    case componentOverlap = "component_overlap"
    case navigationEfficiency = "navigation_efficiency"
    case accessibility = "accessibility"
    case stateConsistency = "state_consistency"
    case interactionResponsiveness = "interaction_responsiveness"
    case layoutPersistence = "layout_persistence"

    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .responsiveLayout: "Responsive layout"
        case .visualHierarchy: "Visual hierarchy"
        case .informationDensity: "Information density"
        case .typographyReadability: "Typography readability"
        case .componentOverlap: "Component overlap"
        case .navigationEfficiency: "Navigation efficiency"
        case .accessibility: "Accessibility"
        case .stateConsistency: "State consistency"
        case .interactionResponsiveness: "Interaction responsiveness"
        case .layoutPersistence: "Layout persistence"
        }
    }
}

public enum UXEvidenceKind: String, Codable, Sendable { case automatedTest, measurement, screenshot, manualReview }

public enum UXCriterionStatus: String, Codable, Sendable { case verified, failed, untested }

public struct UXEvidence: Codable, Sendable, Equatable {
    public var kind: UXEvidenceKind
    /// Test name, measurement description or screenshot path.
    public var reference: String
    public var passed: Bool
    public var detail: String
    public init(kind: UXEvidenceKind, reference: String, passed: Bool, detail: String = "") {
        self.kind = kind; self.reference = reference; self.passed = passed; self.detail = detail
    }
}

public struct UXCriterionResult: Codable, Sendable, Equatable, Identifiable {
    public var id: UXCriterionID
    public var evidence: [UXEvidence]
    public var status: UXCriterionStatus {
        if evidence.isEmpty { return .untested }
        return evidence.allSatisfy(\.passed) ? .verified : .failed
    }
    /// 0–100 from evidence only; nil when untested.
    public var score: Double? {
        guard !evidence.isEmpty else { return nil }
        return Double(evidence.filter(\.passed).count) / Double(evidence.count) * 100
    }
}

public struct UXLayoutQualityReport: Codable, Sendable, Equatable {
    public var generatedAt: Date
    public var criteria: [UXCriterionResult]

    public init(generatedAt: Date = Date(), evidence: [UXCriterionID: [UXEvidence]]) {
        self.generatedAt = generatedAt
        criteria = UXCriterionID.allCases.map { UXCriterionResult(id: $0, evidence: evidence[$0] ?? []) }
    }

    public var verifiedCount: Int { criteria.filter { $0.status == .verified }.count }
    public var failedCount: Int { criteria.filter { $0.status == .failed }.count }
    public var untestedCount: Int { criteria.filter { $0.status == .untested }.count }

    /// Mean of measured criteria only. Untested criteria are reported, never assumed to pass.
    public var measuredScore: Double? {
        let s = criteria.compactMap(\.score)
        return s.isEmpty ? nil : s.reduce(0, +) / Double(s.count)
    }

    /// Fraction of criteria that have any evidence. A high score with low coverage is not a high-quality result.
    public var coverage: Double { Double(criteria.count - untestedCount) / Double(max(criteria.count, 1)) }

    public static func load(from url: URL) -> UXLayoutQualityReport? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return try? d.decode(Self.self, from: data)
    }

    public func write(to url: URL) throws {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        e.dateEncodingStrategy = .iso8601
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try e.encode(self).write(to: url, options: .atomic)
    }
}
