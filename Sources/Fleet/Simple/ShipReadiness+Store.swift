import FleetCore
import Foundation

extension FleetStore {
    /// Evaluates whether the active project is ready to deliver to a client using only real store state.
    /// Missing or unverified evidence produces `.notRun` checks and is never fabricated.
    var shipReadiness: ShipReadinessReport {
        var report = ShipReadinessEvaluator().evaluate(shipReadinessInputs)
        if let index = report.checks.firstIndex(where: { $0.id == "tests" }) {
            report.checks[index] = resolvedTestsCheck(base: report.checks[index])
        }
        return report
    }

    /// Maps live `FleetStore` state into pure `ShipReadinessEvaluator.Inputs`.
    /// Prefers `outcomeQualitySnapshot` (honest pipeline) and falls back to `unifiedQualitySnapshot`
    /// only when no outcome snapshot exists.
    var shipReadinessInputs: ShipReadinessEvaluator.Inputs {
        let uncommittedCount = resolvedUncommittedFileCount
        let (launchStatus, launchEvidence) = resolvedLaunchHealth
        let currentHeadCommit = resolvedCurrentHeadCommit

        if let outcome = outcomeQualitySnapshot {
            let gateChecks = resolvedQualityGateChecks(from: outcome)
            let failedGates = resolvedFailedMandatoryGates(from: outcome, existingChecks: gateChecks)
            let testsResult = resolvedTestsPassing(from: outcome)
            let blockerCount = resolvedOpenBlockingFindingsCount(from: outcome)
            let verifiedCommit = resolvedLastVerifiedCommit(from: outcome, currentHeadCommit: currentHeadCommit)

            return ShipReadinessEvaluator.Inputs(
                uncommittedFileCount: uncommittedCount,
                qualityGateResults: gateChecks,
                failedMandatoryGates: failedGates,
                testsPassing: testsResult,
                openBlockingFindingsCount: blockerCount,
                launchHealthStatus: launchStatus,
                launchEvidence: launchEvidence,
                lastVerifiedCommit: verifiedCommit,
                headCommit: currentHeadCommit
            )
        }

        let assessed = assessedQualitySnapshot
        let gateChecks = resolvedQualityGateChecks(from: assessed)
        let failedGates = resolvedFailedMandatoryGates(from: assessed, existingChecks: gateChecks)
        let testsResult = resolvedTestsPassing(from: assessed)
        let blockerCount = resolvedOpenBlockingFindingsCount(from: assessed)
        let verifiedCommit = resolvedLastVerifiedCommit(from: assessed)

        return ShipReadinessEvaluator.Inputs(
            uncommittedFileCount: uncommittedCount,
            qualityGateResults: gateChecks,
            failedMandatoryGates: failedGates,
            testsPassing: testsResult,
            openBlockingFindingsCount: blockerCount,
            launchHealthStatus: launchStatus,
            launchEvidence: launchEvidence,
            lastVerifiedCommit: verifiedCommit,
            headCommit: currentHeadCommit
        )
    }

    /// Collects real evidence lines from readiness checks, quality snapshot, pre-commit inspection, and launch status.
    var shipReadinessEvidence: [String] {
        let report = shipReadiness
        var lines: [String] = []
        var seen = Set<String>()

        func appendLine(_ raw: String) {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, seen.insert(trimmed).inserted else { return }
            lines.append(trimmed)
        }

        for check in report.checks {
            if let evidence = check.evidence {
                for line in evidence.components(separatedBy: .newlines) {
                    let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !trimmed.isEmpty {
                        appendLine("\(check.title): \(trimmed)")
                    }
                }
            }
        }

        if let outcome = outcomeQualitySnapshot {
            let branch = outcome.provenance.branch
            let sha = outcome.provenance.commitSHA
            if !branch.isEmpty || !sha.isEmpty {
                appendLine("Checked branch: \(branch) (\(sha))")
            }
            appendLine("Files inspected: \(outcome.inspectedFilesCount) (\(outcome.excludedFilesCount) excluded)")

            if let build = outcome.buildResult {
                if !build.command.isEmpty {
                    let exitText = build.exitCode.map { " (exit \($0))" } ?? ""
                    appendLine("Build command: \(build.command)\(exitText)")
                }
                if !build.summary.isEmpty {
                    appendLine("Build summary: \(build.summary)")
                }
            }

            if let test = outcome.testResult {
                if !test.command.isEmpty {
                    let exitText = test.exitCode.map { " (exit \($0))" } ?? ""
                    appendLine("Test command: \(test.command)\(exitText)")
                }
                if !test.summary.isEmpty {
                    appendLine("Test summary: \(test.summary)")
                }
            }

            if let pipeline = qualityPipeline ?? outcome.pipeline {
                for stage in pipeline.stages where stage.status.producedEvidence {
                    for item in stage.evidence {
                        appendLine("\(stage.id.title): \(item)")
                    }
                }
                if let reportPath = qualityReportURL?.path ?? pipeline.reportPath, !reportPath.isEmpty {
                    appendLine("Web report: \(reportPath)")
                }
            } else if let reportPath = qualityReportURL?.path, !reportPath.isEmpty {
                appendLine("Web report: \(reportPath)")
            }
        } else if let snapshot = assessedQualitySnapshot {
            if !snapshot.gitBranch.isEmpty || !snapshot.gitCommitSHA.isEmpty {
                appendLine("Checked branch: \(snapshot.gitBranch) (\(snapshot.gitCommitSHA))")
            }
            if let bundle = snapshot.evidenceBundle {
                appendLine("Files inspected: \(bundle.filesInspected) of \(bundle.filesDiscovered) discovered (\(bundle.linesOfCodeInspected) lines)")
                if !bundle.testResultsSummary.isEmpty {
                    appendLine("Test summary: \(bundle.testResultsSummary)")
                }
                for cmd in bundle.commandsExecuted {
                    appendLine("Executed command: \(cmd)")
                }
                for err in bundle.errorsAndWarnings {
                    appendLine("Warning: \(err)")
                }
            } else {
                let execEvidence = snapshot.executiveAnswers.whatEvidenceSupportsScore
                if !execEvidence.isEmpty {
                    appendLine("Audit evidence: \(execEvidence)")
                }
            }
        }

        if let inspection = lastPreCommitInspection {
            appendLine("Pre-commit check: \(inspection.summary)")
            if !inspection.changedFiles.isEmpty {
                appendLine("Changed files (\(inspection.changedFiles.count)): \(inspection.changedFiles.prefix(10).joined(separator: ", "))")
            }
            if !inspection.potentialSecretsDetected.isEmpty {
                appendLine("Potential secrets flagged: \(inspection.potentialSecretsDetected.joined(separator: ", "))")
            }
        } else if projectContext != nil, !changedProjectFiles.isEmpty {
            appendLine("Modified files (\(changedProjectFiles.count)): \(changedProjectFiles.prefix(10).joined(separator: ", "))")
        }

        if let launch = activeLaunchStatus {
            appendLine("Launch (\(launch.profile.id)): \(launch.message)")
        }

        return lines
    }

    // MARK: - OutcomeQualityCommandCenterSnapshot Adapter

    private func resolvedQualityGateChecks(from outcome: OutcomeQualityCommandCenterSnapshot) -> [ShipReadinessReport.Check] {
        var checks: [ShipReadinessReport.Check] = []
        var sawBuildGate = false

        for gate in outcome.qualityChecks {
            var status: ShipReadinessReport.Check.Status = switch gate.outcome {
            case .passed: .pass
            case .failed: .fail
            case .unverified: .notRun
            }

            var detail = gate.detail.trimmingCharacters(in: .whitespacesAndNewlines)
            let rawEvidence = gate.evidenceReference.trimmingCharacters(in: .whitespacesAndNewlines)
            var evidence: String? = rawEvidence.isEmpty ? nil : rawEvidence

            if gate.kind == .buildReproducibility {
                sawBuildGate = true
                if let buildResult = outcome.buildResult {
                    let probeStatus = resolvedProbeCheckStatus(from: buildResult)
                    if probeStatus == .fail || status == .fail {
                        status = .fail
                    } else if probeStatus == .notRun || status == .notRun {
                        status = .notRun
                    } else {
                        status = .pass
                    }
                    let summary = buildResult.summary.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !summary.isEmpty {
                        detail = summary
                    }
                    if let probeEv = resolvedProbeEvidence(from: buildResult) {
                        evidence = probeEv
                    }
                }
            } else if gate.kind == .regressionTesting {
                if let testResult = outcome.testResult {
                    let probeStatus = resolvedProbeCheckStatus(from: testResult)
                    if probeStatus == .fail || status == .fail {
                        status = .fail
                    } else if probeStatus == .notRun || status == .notRun {
                        status = .notRun
                    } else {
                        status = .pass
                    }
                    if let counts = formattedTestCounts(from: testResult) {
                        detail = counts
                    } else if probeStatus == .notRun {
                        let summary = testResult.summary.trimmingCharacters(in: .whitespacesAndNewlines)
                        detail = summary.isEmpty ? "Not run" : summary
                    } else {
                        let summary = testResult.summary.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !summary.isEmpty {
                            detail = summary
                        }
                    }
                    if let probeEv = resolvedProbeEvidence(from: testResult) {
                        evidence = probeEv
                    }
                }
            }

            if detail.isEmpty {
                detail = status == .notRun ? "Not run" : gate.kind.rawValue
            }

            let matchedFindings = outcome.findings.filter { finding in
                finding.status.isOpenOrActive
                    && finding.blocksRelease
                    && gateMatchesFinding(gate: gate.kind, finding: finding)
            }
            if !matchedFindings.isEmpty {
                let findingLines = matchedFindings
                    .prefix(5)
                    .map { "\($0.title) (\($0.filePath):\($0.lineRange))" }
                    .joined(separator: "\n")
                if let existing = evidence, !existing.isEmpty {
                    evidence = "\(existing)\n\(findingLines)"
                } else {
                    evidence = findingLines
                }
            }

            checks.append(
                ShipReadinessReport.Check(
                    id: gate.id,
                    title: gate.kind.rawValue,
                    detail: detail,
                    status: status,
                    evidence: evidence,
                    fixActionTitle: status == .fail ? "Start fix mission…" : nil,
                    isMandatory: gate.blocking
                )
            )
        }

        if !sawBuildGate, let buildResult = outcome.buildResult {
            let status = resolvedProbeCheckStatus(from: buildResult)
            let summary = buildResult.summary.trimmingCharacters(in: .whitespacesAndNewlines)
            let detail = summary.isEmpty ? (status == .notRun ? "Not run" : "Build check") : summary
            checks.append(
                ShipReadinessReport.Check(
                    id: QualityCheckDisplayKind.buildReproducibility.rawValue,
                    title: QualityCheckDisplayKind.buildReproducibility.rawValue,
                    detail: detail,
                    status: status,
                    evidence: resolvedProbeEvidence(from: buildResult),
                    fixActionTitle: status == .fail ? "Start fix mission…" : nil,
                    isMandatory: true
                )
            )
        }

        return checks
    }

    private func gateMatchesFinding(gate: QualityCheckDisplayKind, finding: OutcomeQualityFinding) -> Bool {
        switch gate {
        case .functionalCorrectness:
            return finding.primaryDimension == .functionalCorrectness || finding.severity == .p0
        case .criticalSecurityFindings:
            return finding.primaryDimension == .security
        case .privacyViolations:
            return finding.primaryDimension == .privacyAndDataGovernance
        case .dataIntegrityAndIsolation:
            return finding.primaryDimension == .dataArchitectureAndIntegrity
        case .regressionTesting:
            return finding.primaryDimension == .testingAndVerification
        case .criticalFeatureMaturity:
            return finding.primaryDimension == .featureMaturity
        case .buildReproducibility, .deploymentReadiness, .rollbackCapability, .projectSpecificSafety:
            return false
        }
    }

    private func resolvedFailedMandatoryGates(
        from outcome: OutcomeQualityCommandCenterSnapshot,
        existingChecks: [ShipReadinessReport.Check]
    ) -> [String] {
        var coveredFailures = Set(
            existingChecks
                .filter { $0.isMandatory && $0.status == .fail }
                .flatMap { ["\($0.title): \($0.detail)", $0.title, $0.detail] }
        )
        for gate in outcome.qualityChecks where gate.blocking && gate.outcome == .failed {
            coveredFailures.insert("\(gate.kind.rawValue): \(gate.detail)")
            coveredFailures.insert(gate.kind.rawValue)
            coveredFailures.insert(gate.detail)
        }

        var failures: [String] = []
        for reason in outcome.criticalBlockersCard.releaseBlockingConditions {
            let trimmed = reason.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty, !coveredFailures.contains(trimmed) {
                failures.append(trimmed)
            }
        }

        if let inspection = lastPreCommitInspection, !inspection.potentialSecretsDetected.isEmpty {
            let alreadyCoveredBySecretGate = existingChecks.contains {
                ($0.id == QualityCheckDisplayKind.criticalSecurityFindings.rawValue || $0.id == "gate-secrets")
                    && $0.isMandatory
                    && $0.status == .fail
            }
            if !alreadyCoveredBySecretGate {
                let summary = inspection.summary.trimmingCharacters(in: .whitespacesAndNewlines)
                let fallback = "Potential secret pattern detected in \(inspection.potentialSecretsDetected.joined(separator: ", "))."
                let text = summary.isEmpty ? fallback : summary
                if !failures.contains(text) {
                    failures.append(text)
                }
            }
        }

        return failures
    }

    private func resolvedTestsPassing(from outcome: OutcomeQualityCommandCenterSnapshot) -> Bool? {
        guard let testResult = outcome.testResult else {
            return nil
        }
        switch resolvedProbeCheckStatus(from: testResult) {
        case .pass:
            return true
        case .fail:
            return false
        case .warn, .notRun:
            return nil
        }
    }

    private func resolvedTestsCheck(base: ShipReadinessReport.Check) -> ShipReadinessReport.Check {
        if let outcome = outcomeQualitySnapshot {
            let detail = resolvedTestsCheckDetail(from: outcome, fallbackStatus: base.status)
            let evidence = resolvedProbeEvidence(from: outcome.testResult) ?? base.evidence
            return ShipReadinessReport.Check(
                id: base.id,
                title: base.title,
                detail: detail,
                status: base.status,
                evidence: evidence,
                fixActionTitle: base.status == .fail ? "Start fix mission…" : base.fixActionTitle,
                isMandatory: base.isMandatory
            )
        }

        if base.status == .notRun {
            return ShipReadinessReport.Check(
                id: base.id,
                title: base.title,
                detail: "Not run",
                status: .notRun,
                evidence: base.evidence,
                fixActionTitle: base.fixActionTitle,
                isMandatory: base.isMandatory
            )
        }
        return base
    }

    private func resolvedTestsCheckDetail(
        from outcome: OutcomeQualityCommandCenterSnapshot,
        fallbackStatus: ShipReadinessReport.Check.Status
    ) -> String {
        guard let testResult = outcome.testResult else {
            return "Not run"
        }
        guard testResult.status.producedEvidence else {
            return "Not run"
        }
        if let counts = formattedTestCounts(from: testResult) {
            return counts
        }
        let summary = testResult.summary.trimmingCharacters(in: .whitespacesAndNewlines)
        if !summary.isEmpty {
            return summary
        }
        switch fallbackStatus {
        case .pass:
            return "Tests passed"
        case .fail:
            return "Tests failed"
        case .warn, .notRun:
            return "Not run"
        }
    }

    private func formattedTestCounts(from probe: BuildTestProbeResult) -> String? {
        guard probe.status.producedEvidence else { return nil }
        if let passed = probe.testsPassed {
            let failed = probe.testsFailed ?? 0
            return "\(passed) passed, \(failed) failed"
        }
        if let failed = probe.testsFailed {
            let total = probe.testsTotal ?? failed
            let passed = max(0, total - failed)
            return "\(passed) passed, \(failed) failed"
        }
        if let total = probe.testsTotal, probe.status == .passed {
            return "\(total) passed, 0 failed"
        }
        return nil
    }

    private func resolvedProbeCheckStatus(from probe: BuildTestProbeResult) -> ShipReadinessReport.Check.Status {
        if probe.status == .failed || probe.timedOut {
            return .fail
        }
        if let code = probe.exitCode, code != 0 {
            return .fail
        }
        if probe.kind == .test, let failed = probe.testsFailed, failed > 0 {
            return .fail
        }
        switch probe.status {
        case .passed, .warning:
            return .pass
        case .failed:
            return .fail
        case .pending, .running, .skipped, .notMeasured:
            return .notRun
        }
    }

    private func resolvedProbeEvidence(from probe: BuildTestProbeResult?) -> String? {
        guard let probe else { return nil }
        var lines: [String] = []
        let cmd = probe.command.trimmingCharacters(in: .whitespacesAndNewlines)
        if !cmd.isEmpty {
            let exitSuffix = probe.exitCode.map { " (exit \($0))" } ?? (probe.timedOut ? " (timed out)" : "")
            lines.append("Command: \(cmd)\(exitSuffix)")
        }
        let summary = probe.summary.trimmingCharacters(in: .whitespacesAndNewlines)
        if !summary.isEmpty {
            lines.append(summary)
        }
        let tail = probe.outputTail
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .suffix(2)
        lines.append(contentsOf: tail)
        return lines.isEmpty ? nil : lines.joined(separator: "\n")
    }

    private func resolvedOpenBlockingFindingsCount(from outcome: OutcomeQualityCommandCenterSnapshot) -> Int? {
        let openBlocking = outcome.findings.filter { finding in
            finding.status.isOpenOrActive && (finding.severity == .p0 || finding.blocksRelease)
        }.count
        let count = max(0, max(outcome.criticalBlockersCard.unresolvedP0Count, openBlocking))
        if count > 0 {
            return count
        }
        let wasInspected = outcome.inspectedFilesCount > 0 || outcome.overallQualityCard.lastVerifiedAt != nil
        return wasInspected ? 0 : nil
    }

    private func resolvedLastVerifiedCommit(
        from outcome: OutcomeQualityCommandCenterSnapshot,
        currentHeadCommit: String?
    ) -> String? {
        let candidates: [String?] = [
            outcome.provenance.commitSHA,
            outcome.pipeline?.commitSHA,
            outcome.iterations.last?.commitSHA
        ]
        if let fullHex = candidates.compactMap({ $0 }).first(where: Self.isFullHexCommitSHA) {
            return fullHex
        }
        let cleaned = candidates
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && $0.uppercased() != "HEAD" && $0.lowercased() != "unknown" && $0.lowercased() != "unversioned" }

        if let head = currentHeadCommit, Self.isFullHexCommitSHA(head) {
            for candidate in cleaned where Self.isShortHexCommitSHA(candidate) {
                if head.lowercased().hasPrefix(candidate.lowercased()) {
                    return head
                }
            }
        }
        return cleaned.first
    }

    // MARK: - UnifiedQualityDashboardSnapshot Fallback

    private var assessedQualitySnapshot: UnifiedQualityDashboardSnapshot? {
        guard let snapshot = unifiedQualitySnapshot else { return nil }
        guard snapshot.readinessState != .notAssessed,
              snapshot.scoreQualification != .notAssessed,
              snapshot.scoreQualification != .unverified,
              snapshot.scoreQualification != .incomplete,
              snapshot.lifecycleState == .completed || snapshot.lifecycleState == .partiallyCompleted else {
            return nil
        }
        return snapshot
    }

    private var resolvedUncommittedFileCount: Int? {
        if projectContext != nil {
            return changedProjectFiles.count
        }
        if let inspection = lastPreCommitInspection {
            return inspection.changedFiles.filter { $0 != "HANDOFF.md" }.count
        }
        return nil
    }

    private var resolvedCurrentHeadCommit: String? {
        let candidates: [String?] = [
            projectContext?.headCommit,
            authoritativeProjectContext?.commitSHA,
            activeProjectIdentity?.currentCommitSHA
        ]
        if let fullHex = candidates.compactMap({ $0 }).first(where: Self.isFullHexCommitSHA) {
            return fullHex
        }
        return candidates
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first { !$0.isEmpty && $0.uppercased() != "HEAD" && $0.lowercased() != "unknown" && $0.lowercased() != "unversioned" }
    }

    private func resolvedQualityGateChecks(from snapshot: UnifiedQualityDashboardSnapshot?) -> [ShipReadinessReport.Check] {
        guard let snapshot else { return [] }
        let rawGates = snapshot.gitGateEvaluation.gates
        guard !rawGates.isEmpty else { return [] }

        // `ShipReadinessEvaluator` evaluates automated test execution separately under id "tests".
        // Avoid duplicating `gate-tests` when other mandatory quality gates are present.
        let hasOtherMandatoryGates = rawGates.contains { $0.id != "gate-tests" && $0.blocking }
        let gatesToMap = hasOtherMandatoryGates
            ? rawGates.filter { $0.id != "gate-tests" }
            : rawGates

        return gatesToMap.map { gate in
            let status: ShipReadinessReport.Check.Status = if gate.passed {
                .pass
            } else if gate.blocking {
                .fail
            } else {
                .warn
            }

            let matchedFindings = snapshot.findings.filter { gate.blockingFindingIDs.contains($0.id) }
            let evidence: String? = if !matchedFindings.isEmpty {
                matchedFindings
                    .map { "\($0.title) (\($0.affectedFile):\($0.lineRange))" }
                    .joined(separator: "\n")
            } else if !gate.blockingFindingIDs.isEmpty {
                gate.blockingFindingIDs.joined(separator: "\n")
            } else {
                nil
            }

            return ShipReadinessReport.Check(
                id: gate.id,
                title: gate.title,
                detail: gate.detail,
                status: status,
                evidence: evidence,
                fixActionTitle: gate.passed ? nil : "Start fix mission…",
                isMandatory: gate.blocking
            )
        }
    }

    private func resolvedFailedMandatoryGates(
        from snapshot: UnifiedQualityDashboardSnapshot?,
        existingChecks: [ShipReadinessReport.Check]
    ) -> [String] {
        let coveredFailures = Set(
            existingChecks
                .filter { $0.isMandatory && $0.status == .fail }
                .flatMap { ["\($0.title): \($0.detail)", $0.title, $0.detail] }
        )

        var failures: [String] = []
        if let snapshot {
            for reason in snapshot.blockingReasons {
                let trimmed = reason.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty, !coveredFailures.contains(trimmed) {
                    failures.append(trimmed)
                }
            }
        }

        if let inspection = lastPreCommitInspection, !inspection.potentialSecretsDetected.isEmpty {
            let alreadyCoveredBySecretGate = existingChecks.contains {
                $0.id == "gate-secrets" && $0.isMandatory && $0.status == .fail
            }
            if !alreadyCoveredBySecretGate {
                let summary = inspection.summary.trimmingCharacters(in: .whitespacesAndNewlines)
                let fallback = "Potential secret pattern detected in \(inspection.potentialSecretsDetected.joined(separator: ", "))."
                let text = summary.isEmpty ? fallback : summary
                if !failures.contains(text) {
                    failures.append(text)
                }
            }
        }

        return failures
    }

    private func resolvedTestsPassing(from snapshot: UnifiedQualityDashboardSnapshot?) -> Bool? {
        guard let snapshot else { return nil }

        if snapshot.gitGateEvaluation.gates.contains(where: { $0.id == "gate-tests" && !$0.passed }) {
            return false
        }

        guard let evidence = snapshot.evidenceBundle else { return nil }

        let testExitCodes = evidence.exitCodes.filter { key, _ in
            let lower = key.lowercased()
            return lower.contains("test")
                || lower.contains("pytest")
                || lower.contains("xctest")
                || lower.contains("jest")
                || lower.contains("vitest")
        }
        if !testExitCodes.isEmpty {
            return testExitCodes.values.allSatisfy { $0 == 0 }
        }

        let summary = evidence.testResultsSummary.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = summary.lowercased()
        // Discovering test files does not confirm that tests were executed and passed.
        guard !lower.isEmpty, !lower.contains("discovered") else {
            return nil
        }

        let strippedZeroFailures = lower
            .replacingOccurrences(of: "0 failed", with: "")
            .replacingOccurrences(of: "0 failures", with: "")
            .replacingOccurrences(of: "0 errors", with: "")
        if strippedZeroFailures.contains("fail") || strippedZeroFailures.contains("error") {
            return false
        }
        if lower.contains("pass") || lower.contains("succeeded") {
            return true
        }
        return nil
    }

    private func resolvedOpenBlockingFindingsCount(from snapshot: UnifiedQualityDashboardSnapshot?) -> Int? {
        guard let snapshot else { return nil }
        let openFromFindings = snapshot.findings.filter { finding in
            (finding.status == .open || finding.status == .reopened || finding.status == .recurring)
                && (finding.severity == .critical || finding.blocksRelease)
        }.count
        return max(0, max(snapshot.criticalBlockersCount, openFromFindings))
    }

    private var resolvedLaunchHealth: (status: ShipReadinessReport.Check.Status, evidence: String?) {
        guard let launch = activeLaunchStatus else {
            return (.notRun, nil)
        }
        let status: ShipReadinessReport.Check.Status
        if launch.isRunning {
            let lower = launch.message.lowercased()
            status = (lower.contains("warn") || lower.contains("risk")) ? .warn : .pass
        } else {
            status = .fail
        }
        let message = launch.message.trimmingCharacters(in: .whitespacesAndNewlines)
        let evidence = message.isEmpty ? launch.profile.healthCheckSummary : message
        return (status, evidence.isEmpty ? nil : evidence)
    }

    private func resolvedLastVerifiedCommit(from snapshot: UnifiedQualityDashboardSnapshot?) -> String? {
        guard let snapshot else { return nil }
        let candidates: [String?] = [
            snapshot.codeReviewReport?.preflight.resolvedCommitSHA,
            snapshot.codeReviewReport?.dashboardSection.reviewedCommitSHA,
            snapshot.evidenceBundle?.commitSHA,
            snapshot.gitGateEvaluation.commitSHA,
            snapshot.gitCommitSHA
        ]
        if let fullHex = candidates.compactMap({ $0 }).first(where: Self.isFullHexCommitSHA) {
            return fullHex
        }
        return candidates
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first { !$0.isEmpty }
    }

    private nonisolated static func isFullHexCommitSHA(_ raw: String) -> Bool {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (40...64).contains(trimmed.count) else { return false }
        let hexSet = CharacterSet(charactersIn: "0123456789abcdefABCDEF")
        return trimmed.unicodeScalars.allSatisfy { hexSet.contains($0) }
    }

    private nonisolated static func isShortHexCommitSHA(_ raw: String) -> Bool {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (7...39).contains(trimmed.count) else { return false }
        let hexSet = CharacterSet(charactersIn: "0123456789abcdefABCDEF")
        return trimmed.unicodeScalars.allSatisfy { hexSet.contains($0) }
    }
}
