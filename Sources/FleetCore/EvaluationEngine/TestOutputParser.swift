import Foundation

/// Pure, deterministic parser for test runner console output.
///
/// Principle: only returns counts actually reported by a recognised summary format.
/// Never invents numbers; returns all-`nil` when no summary line is recognised.
public enum TestOutputParser: Sendable {
    public typealias Summary = (total: Int?, passed: Int?, failed: Int?, skipped: Int?)

    private struct Candidate {
        var lineIndex: Int
        var total: Int?
        var passed: Int?
        var failed: Int?
        var skipped: Int?
    }

    private struct TAPAccumulator {
        var lastMatchIndex: Int
        var total: Int?
        var passed: Int?
        var failed: Int?
        var skipped: Int?

        func toCandidate() -> Candidate {
            if passed != nil || failed != nil || skipped != nil {
                let p = passed ?? 0
                let f = failed ?? 0
                let s = skipped ?? 0
                let t = total ?? (p + f + s)
                return Candidate(lineIndex: lastMatchIndex, total: t, passed: p, failed: f, skipped: s)
            }
            return Candidate(lineIndex: lastMatchIndex, total: total, passed: nil, failed: nil, skipped: nil)
        }
    }

    private struct MochaAccumulator {
        var lastMatchIndex: Int
        var passed: Int?
        var failed: Int?
        var skipped: Int?

        func toCandidate() -> Candidate {
            let p = passed ?? 0
            let f = failed ?? 0
            let s = skipped ?? 0
            return Candidate(lineIndex: lastMatchIndex, total: p + f + s, passed: p, failed: f, skipped: s)
        }
    }

    /// Strips ANSI escape sequences (CSI, OSC, and 2-byte Fe sequences) from a string.
    public static func stripANSI(_ text: String) -> String {
        let pattern = "\u{001B}(?:\\[[0-?]*[ -/]*[@-~]|\\][^\u{0007}\u{001B}]*(?:\u{0007}|\u{001B}\\\\)|[@-Z\\\\-_])"
        return text.replacingOccurrences(of: pattern, with: "", options: .regularExpression)
    }

    /// Convenience overload accepting a single raw output string.
    public static func parse(_ output: String) -> Summary {
        parse(lines: [output])
    }

    /// Parses test runner output lines and returns `(total, passed, failed, skipped)`.
    /// Uses the last matching summary in the output (or sums across multiple `cargo` result lines).
    public static func parse(lines: [String]) -> Summary {
        let cleanedLines: [String] = lines.flatMap { rawLine -> [String] in
            let stripped = stripANSI(rawLine)
            return stripped
                .components(separatedBy: CharacterSet.newlines)
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        }

        guard !cleanedLines.isEmpty else {
            return (nil, nil, nil, nil)
        }

        var candidates: [Candidate] = []

        // Cargo accumulates across all `test result:` lines.
        var cargoLastIndex: Int?
        var cargoPassed = 0
        var cargoFailed = 0
        var cargoSkipped = 0

        // Multi-line block accumulators for TAP (`node --test`) and Mocha.
        var currentTAP: TAPAccumulator?
        var currentMocha: MochaAccumulator?

        // Track Swift Testing per-test failure lines (`✘ Test <name>(...) failed`) per run.
        var swiftTestingFailedTestLinesInCurrentRun = 0
        var totalSwiftTestingFailedTestLines = 0
        for line in cleanedLines where isSwiftTestingIndividualFailureLine(line) {
            totalSwiftTestingFailedTestLines += 1
        }

        for (index, line) in cleanedLines.enumerated() {
            // 1. TAP / `node --test` block tracking
            if let tapMatch = parseTAPStatLine(line) {
                var acc = currentTAP ?? TAPAccumulator(lastMatchIndex: index)
                acc.lastMatchIndex = index
                switch tapMatch.kind {
                case .tests: acc.total = tapMatch.value
                case .pass: acc.passed = tapMatch.value
                case .fail: acc.failed = tapMatch.value
                case .skipped: acc.skipped = tapMatch.value
                }
                currentTAP = acc
            } else if currentTAP != nil, !isTAPContinuationLine(line) {
                if let finished = currentTAP {
                    candidates.append(finished.toCandidate())
                }
                currentTAP = nil
            }

            // 2. Mocha block tracking
            if let mochaMatch = parseMochaStatLine(line) {
                var acc = currentMocha ?? MochaAccumulator(lastMatchIndex: index)
                acc.lastMatchIndex = index
                switch mochaMatch.kind {
                case .passing: acc.passed = mochaMatch.value
                case .failing: acc.failed = mochaMatch.value
                case .pending: acc.skipped = mochaMatch.value
                }
                currentMocha = acc
            } else if currentMocha != nil, !line.isEmpty {
                if let finished = currentMocha {
                    candidates.append(finished.toCandidate())
                }
                currentMocha = nil
            }

            if line.isEmpty {
                continue
            }

            // Track Swift Testing individual test failure lines.
            if isSwiftTestingIndividualFailureLine(line) {
                swiftTestingFailedTestLinesInCurrentRun += 1
            }

            // 3. Swift Testing summary
            if let swiftTesting = parseSwiftTestingSummary(
                line: line,
                index: index,
                failedLinesInRun: swiftTestingFailedTestLinesInCurrentRun,
                totalFailedLines: totalSwiftTestingFailedTestLines
            ) {
                candidates.append(swiftTesting)
                swiftTestingFailedTestLinesInCurrentRun = 0
                continue
            }

            // 4. XCTest summary
            if let xctest = parseXCTestSummary(line: line, index: index) {
                candidates.append(xctest)
                continue
            }

            // 5. Vitest summary
            if let vitest = parseVitestSummary(line: line, index: index) {
                candidates.append(vitest)
                continue
            }

            // 6. Jest summary
            if let jest = parseJestSummary(line: line, index: index) {
                candidates.append(jest)
                continue
            }

            // 7. pytest summary
            if let pytest = parsePytestSummary(line: line, index: index) {
                candidates.append(pytest)
                continue
            }

            // 8. cargo test summary (summed across multiple result lines)
            if let cargo = parseCargoResultLine(line: line) {
                cargoLastIndex = index
                cargoPassed += cargo.passed
                cargoFailed += cargo.failed
                cargoSkipped += cargo.skipped
                continue
            }
        }

        if let finishedTAP = currentTAP {
            candidates.append(finishedTAP.toCandidate())
        }
        if let finishedMocha = currentMocha {
            candidates.append(finishedMocha.toCandidate())
        }
        if let cargoIndex = cargoLastIndex {
            let total = cargoPassed + cargoFailed + cargoSkipped
            candidates.append(
                Candidate(
                    lineIndex: cargoIndex,
                    total: total,
                    passed: cargoPassed,
                    failed: cargoFailed,
                    skipped: cargoSkipped
                )
            )
        }

        guard let winner = candidates.max(by: { $0.lineIndex < $1.lineIndex }) else {
            return (nil, nil, nil, nil)
        }

        var total = winner.total
        let passed = winner.passed
        let failed = winner.failed
        let skipped = winner.skipped

        if total == nil, passed != nil || failed != nil || skipped != nil {
            total = (passed ?? 0) + (failed ?? 0) + (skipped ?? 0)
        }

        return (total: total, passed: passed, failed: failed, skipped: skipped)
    }

    // MARK: - Swift Testing

    private static func isSwiftTestingIndividualFailureLine(_ line: String) -> Bool {
        // Matches e.g. `✘ Test myFunc() failed after 0.001 seconds with 1 issue.`
        // Does NOT match `✘ Test run with 373 tests ... failed` or `✘ Suite ... failed`.
        let pattern = #"^[✘✗×✕❌]\s*Test\s+(?!run\s+with\b).+\bfailed\b"#
        return captureGroups(in: line, pattern: pattern, caseInsensitive: false) != nil
    }

    private static func parseSwiftTestingSummary(
        line: String,
        index: Int,
        failedLinesInRun: Int,
        totalFailedLines: Int
    ) -> Candidate? {
        let passPattern = #"^(?:[✔✓◇]\s*)?Test\s+run\s+with\s+(\d+)\s+tests?(?:\s+in\s+\d+\s+suites?)?\s+passed\s+after\s+[0-9.]+\s+seconds?\.?$"#
        if let groups = captureGroups(in: line, pattern: passPattern, caseInsensitive: true),
           let total = intGroup(groups, at: 1) {
            return Candidate(lineIndex: index, total: total, passed: total, failed: 0, skipped: 0)
        }

        let failPattern = #"^(?:[✘✗×✕❌]\s*)?Test\s+run\s+with\s+(\d+)\s+tests?(?:\s+in\s+\d+\s+suites?)?\s+failed\s+after\s+[0-9.]+\s+seconds?(?:\s+with\s+\d+\s+issues?)?\.?$"#
        if let groups = captureGroups(in: line, pattern: failPattern, caseInsensitive: true),
           let total = intGroup(groups, at: 1) {
            let failedCount = failedLinesInRun > 0 ? failedLinesInRun : totalFailedLines
            if failedCount > 0 {
                let passed: Int? = total >= failedCount ? (total - failedCount) : nil
                return Candidate(lineIndex: index, total: total, passed: passed, failed: failedCount, skipped: 0)
            } else {
                return Candidate(lineIndex: index, total: total, passed: nil, failed: nil, skipped: nil)
            }
        }

        return nil
    }

    // MARK: - XCTest

    private static func parseXCTestSummary(line: String, index: Int) -> Candidate? {
        let pattern = #"^Executed\s+(\d+)\s+tests?,\s+with\s+(?:(\d+)\s+tests?\s+skipped\s+and\s+)?(\d+)\s+failures?\s+\(\d+\s+unexpected\)\s+in\s+[0-9.]+(?:\s*\([0-9.]+\))?\s+seconds?\.?$"#
        guard let groups = captureGroups(in: line, pattern: pattern, caseInsensitive: true),
              let total = intGroup(groups, at: 1),
              let failed = intGroup(groups, at: 3) else {
            return nil
        }
        let skipped = intGroup(groups, at: 2) ?? 0
        let passed = max(0, total - failed - skipped)
        return Candidate(lineIndex: index, total: total, passed: passed, failed: failed, skipped: skipped)
    }

    // MARK: - Vitest

    private static func parseVitestSummary(line: String, index: Int) -> Candidate? {
        // Examples:
        // `Tests  12 passed | 1 failed | 2 skipped (15)`
        // `Tests  12 passed (12)`
        let headerPattern = #"^Tests\s+([^:]+)$"#
        guard let headerGroups = captureGroups(in: line, pattern: headerPattern, caseInsensitive: false),
              var body = stringGroup(headerGroups, at: 1) else {
            return nil
        }

        var explicitTotal: Int?
        let trailingTotalPattern = #"^(.*?)\s*\((\d+)\)\s*$"#
        if let totalGroups = captureGroups(in: body, pattern: trailingTotalPattern, caseInsensitive: false),
           let strippedBody = stringGroup(totalGroups, at: 1),
           let parsedTotal = intGroup(totalGroups, at: 2) {
            body = strippedBody
            explicitTotal = parsedTotal
        }

        let segments = body
            .components(separatedBy: "|")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }

        guard !segments.isEmpty else {
            return nil
        }

        var passed = 0
        var failed = 0
        var skipped = 0
        let segmentPattern = #"^(\d+)\s+(passed|failed|skipped|todo)$"#

        for segment in segments {
            guard let groups = captureGroups(in: segment, pattern: segmentPattern, caseInsensitive: true),
                  let count = intGroup(groups, at: 1),
                  let label = stringGroup(groups, at: 2)?.lowercased() else {
                return nil
            }
            switch label {
            case "passed":
                passed += count
            case "failed":
                failed += count
            case "skipped", "todo":
                skipped += count
            default:
                return nil
            }
        }

        let total = explicitTotal ?? (passed + failed + skipped)
        return Candidate(lineIndex: index, total: total, passed: passed, failed: failed, skipped: skipped)
    }

    // MARK: - Jest

    private static func parseJestSummary(line: String, index: Int) -> Candidate? {
        // Example: `Tests:       1 failed, 2 skipped, 12 passed, 15 total`
        let headerPattern = #"^Tests:\s+(.+)$"#
        guard let headerGroups = captureGroups(in: line, pattern: headerPattern, caseInsensitive: true),
              let body = stringGroup(headerGroups, at: 1) else {
            return nil
        }

        let segments = body
            .components(separatedBy: ",")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }

        guard !segments.isEmpty else {
            return nil
        }

        var passed = 0
        var failed = 0
        var skipped = 0
        var explicitTotal: Int?
        var matchedAnyPart = false
        let segmentPattern = #"^(\d+)\s+(passed|failed|skipped|pending|todo|total)$"#

        for segment in segments {
            guard let groups = captureGroups(in: segment, pattern: segmentPattern, caseInsensitive: true),
                  let count = intGroup(groups, at: 1),
                  let label = stringGroup(groups, at: 2)?.lowercased() else {
                return nil
            }
            switch label {
            case "passed":
                passed += count
                matchedAnyPart = true
            case "failed":
                failed += count
                matchedAnyPart = true
            case "skipped", "pending", "todo":
                skipped += count
                matchedAnyPart = true
            case "total":
                explicitTotal = count
            default:
                return nil
            }
        }

        let total = explicitTotal ?? (matchedAnyPart ? (passed + failed + skipped) : nil)
        guard total != nil else {
            return nil
        }

        return Candidate(
            lineIndex: index,
            total: total,
            passed: matchedAnyPart ? passed : nil,
            failed: matchedAnyPart ? failed : nil,
            skipped: matchedAnyPart ? skipped : nil
        )
    }

    // MARK: - pytest

    private static func parsePytestSummary(line: String, index: Int) -> Candidate? {
        // Example: `===== 12 passed, 1 failed, 2 skipped in 3.2s =====`
        let pattern = #"^(?:=+\s*)?(.+?)\s+in\s+[0-9.]+(?:\s*s|\s*seconds?)(?:\s*\([^)]+\))?(?:\s*=+)?$"#
        guard let groups = captureGroups(in: line, pattern: pattern, caseInsensitive: true),
              let body = stringGroup(groups, at: 1) else {
            return nil
        }

        let segments = body
            .components(separatedBy: ",")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }

        guard !segments.isEmpty else {
            return nil
        }

        var passed = 0
        var failed = 0
        var skipped = 0
        var hasTestOutcomeToken = false
        let segmentPattern = #"^(\d+)\s+([a-zA-Z_]+)$"#

        for segment in segments {
            guard let segGroups = captureGroups(in: segment, pattern: segmentPattern, caseInsensitive: true),
                  let count = intGroup(segGroups, at: 1),
                  let label = stringGroup(segGroups, at: 2)?.lowercased() else {
                return nil
            }
            switch label {
            case "passed":
                passed += count
                hasTestOutcomeToken = true
            case "failed", "error", "errors":
                failed += count
                hasTestOutcomeToken = true
            case "skipped":
                skipped += count
                hasTestOutcomeToken = true
            case "warning", "warnings", "xfailed", "xpassed", "deselected", "rerun", "reruns":
                break
            default:
                return nil
            }
        }

        guard hasTestOutcomeToken else {
            return nil
        }

        let total = passed + failed + skipped
        return Candidate(lineIndex: index, total: total, passed: passed, failed: failed, skipped: skipped)
    }

    // MARK: - cargo

    private static func parseCargoResultLine(line: String) -> (passed: Int, failed: Int, skipped: Int)? {
        // Example: `test result: ok. 12 passed; 0 failed; 1 ignored; ...`
        let headerPattern = #"^test\s+result:\s*(?:ok|FAILED)\.\s*(.+)$"#
        guard let groups = captureGroups(in: line, pattern: headerPattern, caseInsensitive: true),
              let body = stringGroup(groups, at: 1) else {
            return nil
        }

        let tokenMatches = allCaptureGroups(
            in: body,
            pattern: #"(\d+)\s+(passed|failed|ignored|skipped)\b"#,
            caseInsensitive: true
        )
        guard !tokenMatches.isEmpty else {
            return nil
        }

        var passed = 0
        var failed = 0
        var skipped = 0
        for match in tokenMatches {
            guard let count = intGroup(match, at: 1),
                  let label = stringGroup(match, at: 2)?.lowercased() else {
                continue
            }
            switch label {
            case "passed":
                passed += count
            case "failed":
                failed += count
            case "ignored", "skipped":
                skipped += count
            default:
                break
            }
        }

        return (passed: passed, failed: failed, skipped: skipped)
    }

    // MARK: - node --test / TAP

    private enum TAPStatKind {
        case tests
        case pass
        case fail
        case skipped
    }

    private static func parseTAPStatLine(_ line: String) -> (kind: TAPStatKind, value: Int)? {
        let pattern = #"^(?:#|ℹ)\s*(tests?|pass(?:ed)?|fail(?:ed|ures?)?|skip(?:ped)?):?\s+(\d+)$"#
        guard let groups = captureGroups(in: line, pattern: pattern, caseInsensitive: true),
              let rawKind = stringGroup(groups, at: 1)?.lowercased(),
              let value = intGroup(groups, at: 2) else {
            return nil
        }
        if rawKind.hasPrefix("test") {
            return (.tests, value)
        } else if rawKind.hasPrefix("pass") {
            return (.pass, value)
        } else if rawKind.hasPrefix("fail") {
            return (.fail, value)
        } else if rawKind.hasPrefix("skip") {
            return (.skipped, value)
        }
        return nil
    }

    private static func isTAPContinuationLine(_ line: String) -> Bool {
        if line.isEmpty { return true }
        return line.hasPrefix("#") || line.hasPrefix("ℹ")
    }

    // MARK: - Mocha

    private enum MochaStatKind {
        case passing
        case failing
        case pending
    }

    private static func parseMochaStatLine(_ line: String) -> (kind: MochaStatKind, value: Int)? {
        let passingPattern = #"^(\d+)\s+passing(?:\s*\([^)]+\))?$"#
        if let groups = captureGroups(in: line, pattern: passingPattern, caseInsensitive: true),
           let value = intGroup(groups, at: 1) {
            return (.passing, value)
        }

        let failingPattern = #"^(\d+)\s+failing$"#
        if let groups = captureGroups(in: line, pattern: failingPattern, caseInsensitive: true),
           let value = intGroup(groups, at: 1) {
            return (.failing, value)
        }

        let pendingPattern = #"^(\d+)\s+pending$"#
        if let groups = captureGroups(in: line, pattern: pendingPattern, caseInsensitive: true),
           let value = intGroup(groups, at: 1) {
            return (.pending, value)
        }

        return nil
    }

    // MARK: - Safe Regex Helpers

    private static func captureGroups(
        in text: String,
        pattern: String,
        caseInsensitive: Bool = false
    ) -> [String?]? {
        var options: NSRegularExpression.Options = []
        if caseInsensitive {
            options.insert(.caseInsensitive)
        }
        guard let regex = try? NSRegularExpression(pattern: pattern, options: options) else {
            return nil
        }
        let nsRange = NSRange(text.startIndex..<text.endIndex, in: text)
        guard let match = regex.firstMatch(in: text, options: [], range: nsRange) else {
            return nil
        }
        var groups: [String?] = []
        groups.reserveCapacity(match.numberOfRanges)
        for idx in 0..<match.numberOfRanges {
            let range = match.range(at: idx)
            if range.location != NSNotFound, let swiftRange = Range(range, in: text) {
                groups.append(String(text[swiftRange]))
            } else {
                groups.append(nil)
            }
        }
        return groups
    }

    private static func allCaptureGroups(
        in text: String,
        pattern: String,
        caseInsensitive: Bool = false
    ) -> [[String?]] {
        var options: NSRegularExpression.Options = []
        if caseInsensitive {
            options.insert(.caseInsensitive)
        }
        guard let regex = try? NSRegularExpression(pattern: pattern, options: options) else {
            return []
        }
        let nsRange = NSRange(text.startIndex..<text.endIndex, in: text)
        let matches = regex.matches(in: text, options: [], range: nsRange)
        return matches.map { match in
            var groups: [String?] = []
            groups.reserveCapacity(match.numberOfRanges)
            for idx in 0..<match.numberOfRanges {
                let range = match.range(at: idx)
                if range.location != NSNotFound, let swiftRange = Range(range, in: text) {
                    groups.append(String(text[swiftRange]))
                } else {
                    groups.append(nil)
                }
            }
            return groups
        }
    }

    private static func intGroup(_ groups: [String?], at index: Int) -> Int? {
        guard index >= 0, index < groups.count, let raw = groups[index] else {
            return nil
        }
        return Int(raw)
    }

    private static func stringGroup(_ groups: [String?], at index: Int) -> String? {
        guard index >= 0, index < groups.count else {
            return nil
        }
        return groups[index]
    }
}
