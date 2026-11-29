import Foundation

/// Detects real build and test commands from files on disk and runs them via `ProcessRunner.stream`.
/// Never fabricates a command or a test count: missing commands or unlaunchable tools produce `.notMeasured`.
public enum RepositoryBuildTestProbe {

    /// Detects real build and test commands for a repository on disk.
    /// Returns `nil` for any command that is not backed by an actual manifest, script, or target.
    public static func commands(
        for buildSystem: BuildSystemKind,
        repoRoot: String
    ) -> (build: [String]?, test: [String]?) {
        let trimmedRoot = repoRoot.trimmingCharacters(in: .whitespacesAndNewlines)
        var isDirectory: ObjCBool = false
        guard !trimmedRoot.isEmpty,
              FileManager.default.fileExists(atPath: trimmedRoot, isDirectory: &isDirectory),
              isDirectory.boolValue else {
            return (nil, nil)
        }

        let rootURL = URL(fileURLWithPath: trimmedRoot)
        let fm = FileManager.default

        switch buildSystem {
        case .swiftPackage:
            let packageManifest = rootURL.appendingPathComponent("Package.swift").path
            guard fm.fileExists(atPath: packageManifest) else {
                return (nil, nil)
            }
            let buildPath = rootURL.appendingPathComponent(".build-fleet-qa").path
            return (
                build: ["swift", "build", "--build-path", buildPath],
                test: ["swift", "test", "--build-path", buildPath]
            )

        case .node:
            return detectNodeCommands(at: rootURL, fileManager: fm)

        case .python:
            guard hasPytestConfigOrTests(at: rootURL, fileManager: fm) else {
                return (nil, nil)
            }
            return (
                build: nil,
                test: ["python3", "-m", "pytest", "-q"]
            )

        case .rust:
            let cargoManifest = rootURL.appendingPathComponent("Cargo.toml").path
            guard fm.fileExists(atPath: cargoManifest) else {
                return (nil, nil)
            }
            return (
                build: ["cargo", "build"],
                test: ["cargo", "test"]
            )

        case .make:
            return detectMakeCommands(at: rootURL, fileManager: fm)

        case .generic:
            return (nil, nil)
        }
    }

    /// Runs a real build or test command via `ProcessRunner.stream` (resolved through `/usr/bin/env`),
    /// streaming each output line to `onLine` and retaining the last 40 lines.
    public static func run(
        _ kind: BuildTestProbeResult.Kind,
        command: [String],
        repoRoot: String,
        timeout: TimeInterval = 300,
        onLine: @Sendable (String) -> Void = { _ in }
    ) async -> BuildTestProbeResult {
        let cleanedCommand = command.filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        guard let executableName = cleanedCommand.first else {
            return .notMeasured(kind, "No \(kind.rawValue) command found for this project.")
        }

        let commandLine = cleanedCommand.joined(separator: " ")
        let label = displayLabel(for: cleanedCommand)

        if Task.isCancelled {
            return BuildTestProbeResult(
                kind: kind,
                command: commandLine,
                exitCode: nil,
                timedOut: false,
                durationSeconds: 0,
                outputTail: [],
                status: .notMeasured,
                summary: "Could not launch \(label): task was cancelled before execution."
            )
        }

        let trimmedRoot = repoRoot.trimmingCharacters(in: .whitespacesAndNewlines)
        var isDirectory: ObjCBool = false
        guard !trimmedRoot.isEmpty,
              FileManager.default.fileExists(atPath: trimmedRoot, isDirectory: &isDirectory),
              isDirectory.boolValue else {
            return BuildTestProbeResult(
                kind: kind,
                command: commandLine,
                exitCode: nil,
                timedOut: false,
                durationSeconds: 0,
                outputTail: [],
                status: .notMeasured,
                summary: "Could not launch \(label): repository directory does not exist."
            )
        }

        let environment: [String: String] = [
            "CI": "1",
            "NO_COLOR": "1",
            "FORCE_COLOR": "0"
        ]

        let startedAt = Date()
        let stream = ProcessRunner.stream(
            "/usr/bin/env",
            cleanedCommand,
            timeout: timeout,
            environment: environment,
            workingDirectory: URL(fileURLWithPath: trimmedRoot)
        )

        var allLines: [String] = []
        var outputTail: [String] = []
        var exitCode: Int32?
        var timedOut = false
        var wasCancelled = false
        var launchError: String?

        do {
            for try await event in stream {
                if Task.isCancelled {
                    wasCancelled = true
                    break
                }
                switch event {
                case .stdout(let line), .stderr(let line):
                    onLine(line)
                    allLines.append(line)
                    outputTail.append(line)
                    if outputTail.count > QualityPipelineRun.logTailLimit {
                        outputTail.removeFirst(outputTail.count - QualityPipelineRun.logTailLimit)
                    }
                case .exit(let code):
                    exitCode = code
                }
            }
            if Task.isCancelled && exitCode == nil {
                wasCancelled = true
            }
        } catch is CancellationError {
            wasCancelled = true
        } catch let error as FleetError {
            if error.message.lowercased().contains("timed out") {
                timedOut = true
            } else if Task.isCancelled {
                wasCancelled = true
            } else {
                launchError = error.message
            }
        } catch {
            if Task.isCancelled {
                wasCancelled = true
            } else if error.localizedDescription.lowercased().contains("timed out") {
                timedOut = true
            } else {
                launchError = error.localizedDescription
            }
        }

        let durationSeconds = max(0, Date().timeIntervalSince(startedAt))
        let durationText = formatDuration(durationSeconds)

        if let launchError {
            return BuildTestProbeResult(
                kind: kind,
                command: commandLine,
                exitCode: nil,
                timedOut: false,
                durationSeconds: durationSeconds,
                outputTail: outputTail,
                status: .notMeasured,
                summary: "Could not launch \(label): \(launchError)"
            )
        }

        if isEnvLaunchFailure(exitCode: exitCode, executable: executableName, lines: outputTail) {
            return BuildTestProbeResult(
                kind: kind,
                command: commandLine,
                exitCode: nil,
                timedOut: false,
                durationSeconds: durationSeconds,
                outputTail: outputTail,
                status: .notMeasured,
                summary: "Could not launch \(label): '\(executableName)' was not found or is not executable."
            )
        }

        var testsTotal: Int?
        var testsPassed: Int?
        var testsFailed: Int?
        var testsSkipped: Int?

        if kind == .test {
            let parsed = TestOutputParser.parse(lines: allLines)
            testsTotal = parsed.total
            testsPassed = parsed.passed
            testsFailed = parsed.failed
            testsSkipped = parsed.skipped
        }

        if timedOut {
            return BuildTestProbeResult(
                kind: kind,
                command: commandLine,
                exitCode: exitCode,
                timedOut: true,
                durationSeconds: durationSeconds,
                testsTotal: testsTotal,
                testsPassed: testsPassed,
                testsFailed: testsFailed,
                testsSkipped: testsSkipped,
                outputTail: outputTail,
                status: .failed,
                summary: "\(label) timed out after \(formatDuration(timeout))."
            )
        }

        if wasCancelled {
            return BuildTestProbeResult(
                kind: kind,
                command: commandLine,
                exitCode: exitCode,
                timedOut: false,
                durationSeconds: durationSeconds,
                testsTotal: testsTotal,
                testsPassed: testsPassed,
                testsFailed: testsFailed,
                testsSkipped: testsSkipped,
                outputTail: outputTail,
                status: .failed,
                summary: "\(label) was cancelled after \(durationText)."
            )
        }

        guard let resolvedExitCode = exitCode else {
            return BuildTestProbeResult(
                kind: kind,
                command: commandLine,
                exitCode: nil,
                timedOut: false,
                durationSeconds: durationSeconds,
                outputTail: outputTail,
                status: .notMeasured,
                summary: "Could not launch \(label): process ended without reporting an exit status."
            )
        }

        let status: QualityPipelineStageStatus = (resolvedExitCode == 0) ? .passed : .failed
        let summary = buildSummary(
            kind: kind,
            label: label,
            exitCode: resolvedExitCode,
            durationText: durationText,
            testsTotal: testsTotal,
            testsPassed: testsPassed,
            testsFailed: testsFailed,
            testsSkipped: testsSkipped
        )

        return BuildTestProbeResult(
            kind: kind,
            command: commandLine,
            exitCode: resolvedExitCode,
            timedOut: false,
            durationSeconds: durationSeconds,
            testsTotal: testsTotal,
            testsPassed: testsPassed,
            testsFailed: testsFailed,
            testsSkipped: testsSkipped,
            outputTail: outputTail,
            status: status,
            summary: summary
        )
    }

    // MARK: - Node Detection

    private static func detectNodeCommands(
        at rootURL: URL,
        fileManager fm: FileManager
    ) -> (build: [String]?, test: [String]?) {
        let packageJSONURL = rootURL.appendingPathComponent("package.json")
        guard fm.fileExists(atPath: packageJSONURL.path),
              let data = try? Data(contentsOf: packageJSONURL),
              let rootObject = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let scripts = rootObject["scripts"] as? [String: Any] else {
            return (nil, nil)
        }

        let manager: String
        if fm.fileExists(atPath: rootURL.appendingPathComponent("pnpm-lock.yaml").path) {
            manager = "pnpm"
        } else if fm.fileExists(atPath: rootURL.appendingPathComponent("yarn.lock").path) {
            manager = "yarn"
        } else {
            manager = "npm"
        }

        let buildCommand: [String]?
        if let rawBuild = scripts["build"] as? String,
           !rawBuild.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            buildCommand = [manager, "run", "build"]
        } else {
            buildCommand = nil
        }

        let testCommand: [String]?
        if let rawTest = scripts["test"] as? String,
           isRealNodeTestScript(rawTest) {
            testCommand = [manager, "test"]
        } else {
            testCommand = nil
        }

        return (build: buildCommand, test: testCommand)
    }

    private static func isRealNodeTestScript(_ script: String) -> Bool {
        let trimmed = script.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        if trimmed == #"echo "Error: no test specified" && exit 1"# {
            return false
        }
        let lower = trimmed.lowercased()
        if lower.contains("no test specified") && lower.contains("exit 1") {
            return false
        }
        return true
    }

    // MARK: - Python (Pytest) Detection

    private static func hasPytestConfigOrTests(
        at rootURL: URL,
        fileManager fm: FileManager
    ) -> Bool {
        let directConfigFiles = ["pytest.ini", ".pytest.ini", "conftest.py"]
        for fileName in directConfigFiles {
            if fm.fileExists(atPath: rootURL.appendingPathComponent(fileName).path) {
                return true
            }
        }

        let configFilesWithPytestSection = ["pyproject.toml", "setup.cfg", "tox.ini"]
        for fileName in configFilesWithPytestSection {
            let fileURL = rootURL.appendingPathComponent(fileName)
            if fm.fileExists(atPath: fileURL.path),
               let content = try? String(contentsOf: fileURL, encoding: .utf8),
               content.lowercased().contains("pytest") {
                return true
            }
        }

        for dirName in ["tests", "test"] {
            var isDir: ObjCBool = false
            let dirPath = rootURL.appendingPathComponent(dirName).path
            if fm.fileExists(atPath: dirPath, isDirectory: &isDir), isDir.boolValue {
                return true
            }
        }

        let skippedDirectories: Set<String> = [
            ".git", ".hg", ".svn", ".venv", "venv", "env",
            "node_modules", "__pycache__", ".tox", ".nox",
            ".pytest_cache", ".mypy_cache", "build", "dist",
            ".build", ".build-fleet-qa"
        ]

        guard let enumerator = fm.enumerator(
            at: rootURL,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsPackageDescendants]
        ) else {
            return false
        }

        var inspectedCount = 0
        while let itemURL = enumerator.nextObject() as? URL {
            inspectedCount += 1
            if inspectedCount > 2_000 { break }

            let name = itemURL.lastPathComponent
            if skippedDirectories.contains(name) {
                enumerator.skipDescendants()
                continue
            }

            let lower = name.lowercased()
            if lower == "conftest.py" ||
               (lower.hasPrefix("test_") && lower.hasSuffix(".py")) ||
               (lower.hasSuffix("_test.py")) {
                return true
            }
        }

        return false
    }

    // MARK: - Makefile Detection

    private static func detectMakeCommands(
        at rootURL: URL,
        fileManager fm: FileManager
    ) -> (build: [String]?, test: [String]?) {
        let candidateNames = ["Makefile", "makefile", "GNUmakefile"]
        guard let makefileURL = candidateNames
            .map({ rootURL.appendingPathComponent($0) })
            .first(where: { fm.fileExists(atPath: $0.path) }),
              let content = try? String(contentsOf: makefileURL, encoding: .utf8) else {
            return (nil, nil)
        }

        let targets = parseMakeTargets(from: content)
        guard !targets.isEmpty else {
            return (nil, nil)
        }

        let nonBuildLifecycleTargets: Set<String> = [
            "test", "tests", "check", "clean", "distclean", "mostlyclean",
            "realclean", "install", "uninstall", "format", "fmt", "lint",
            "help", "doc", "docs"
        ]
        let hasBuildTarget = targets.contains("build")
            || targets.contains("all")
            || targets.contains("default")
            || !targets.subtracting(nonBuildLifecycleTargets).isEmpty
        let hasTestTarget = targets.contains("test")

        return (
            build: hasBuildTarget ? ["make"] : nil,
            test: hasTestTarget ? ["make", "test"] : nil
        )
    }

    private static func parseMakeTargets(from content: String) -> Set<String> {
        let ignoredDirectives: Set<String> = [
            "include", "-include", "sinclude", "ifdef", "ifndef",
            "ifeq", "ifneq", "else", "endif", "define", "endef",
            "export", "unexport", "override", "vpath"
        ]
        var targets: Set<String> = []

        for rawLine in content.split(whereSeparator: \.isNewline) {
            // Recipe lines in Make begin with a tab character.
            if rawLine.first == "\t" { continue }

            let withoutComment = rawLine.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false).first ?? ""
            let line = withoutComment.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty, let colonIndex = line.firstIndex(of: ":") else { continue }

            // Exclude := and ::= variable assignments, as well as any = before the colon.
            let afterColon = line[line.index(after: colonIndex)...]
            if afterColon.first == "=" { continue }
            if afterColon.hasPrefix(":=") { continue }

            let lhs = line[..<colonIndex].trimmingCharacters(in: .whitespaces)
            guard !lhs.isEmpty,
                  !lhs.contains("="),
                  !lhs.contains("$"),
                  !lhs.contains("%") else {
                continue
            }

            let tokens = lhs.split(whereSeparator: \.isWhitespace).map(String.init)
            if let first = tokens.first, ignoredDirectives.contains(first) {
                continue
            }

            for token in tokens where !token.hasPrefix(".") && !token.isEmpty {
                targets.insert(token)
            }
        }

        return targets
    }

    // MARK: - Formatting & Launch Diagnosis

    private static func displayLabel(for command: [String]) -> String {
        var filtered: [String] = []
        var index = 0
        while index < command.count {
            if command[index] == "--build-path", index + 1 < command.count {
                index += 2
                continue
            }
            filtered.append(command[index])
            index += 1
        }
        return filtered.isEmpty ? command.joined(separator: " ") : filtered.joined(separator: " ")
    }

    private static func isEnvLaunchFailure(
        exitCode: Int32?,
        executable: String,
        lines: [String]
    ) -> Bool {
        guard exitCode == 127 || exitCode == 126 else { return false }
        let execBase = (executable as NSString).lastPathComponent.lowercased()
        for line in lines {
            let lower = line.lowercased()
            if lower.hasPrefix("env:") &&
               (lower.contains("no such file or directory") ||
                lower.contains("permission denied") ||
                (!execBase.isEmpty && lower.contains(execBase))) {
                return true
            }
        }
        return false
    }

    private static func formatDuration(_ seconds: TimeInterval) -> String {
        let clamped = max(0, seconds)
        if clamped >= 1.0 || clamped == 0 {
            return "\(Int(clamped.rounded()))s"
        }
        return String(format: "%.1fs", clamped)
    }

    private static func buildSummary(
        kind: BuildTestProbeResult.Kind,
        label: String,
        exitCode: Int32,
        durationText: String,
        testsTotal: Int?,
        testsPassed: Int?,
        testsFailed: Int?,
        testsSkipped: Int?
    ) -> String {
        switch kind {
        case .build:
            if exitCode == 0 {
                return "\(label) succeeded in \(durationText)"
            } else {
                return "\(label) failed (exit \(exitCode)) in \(durationText)"
            }

        case .test:
            if exitCode == 0 {
                if let passed = testsPassed {
                    let failed = testsFailed ?? 0
                    if let skipped = testsSkipped, skipped > 0 {
                        return "\(label): \(passed) passed, \(failed) failed, \(skipped) skipped in \(durationText)"
                    }
                    return "\(label): \(passed) passed, \(failed) failed in \(durationText)"
                } else if let total = testsTotal {
                    return "\(label): \(total) tests ran, 0 failed in \(durationText)"
                } else {
                    return "\(label) passed (exit 0, test counts not parsed) in \(durationText)"
                }
            } else {
                if let passed = testsPassed, let failed = testsFailed {
                    return "\(label) failed (exit \(exitCode)): \(passed) passed, \(failed) failed in \(durationText)"
                } else if let failed = testsFailed {
                    return "\(label) failed (exit \(exitCode)): \(failed) failed in \(durationText)"
                } else {
                    return "\(label) failed (exit \(exitCode)) in \(durationText)"
                }
            }
        }
    }
}
