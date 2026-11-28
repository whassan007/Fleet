import Foundation
import Testing
@testable import FleetCore

@Suite("Prompt Architect & Composer")
struct PromptArchitectTests {
    let engine = PromptArchitectEngine()

    @Test func buildMessagesIncludesProjectRepoContext() {
        let ctx = ProjectRepositoryContext(
            repoPath: "/Users/wael/Code/Fleet",
            gitBranch: "release/fleet-core-1.0.0-rc1",
            trackedFiles: ["Package.swift", "Sources/FleetCore/Config.swift"],
            dirtyHumanFiles: ["HANDOFF.md"],
            detectedBuildSystem: .swiftPackage
        )
        let msgs = engine.buildMessages(roughIdea: "Add caching layer", style: .featureImplementation, repoContext: ctx)
        #expect(msgs.count == 2)
        #expect(msgs[0].content.contains("Feature Implementation"))
        #expect(msgs[1].content.contains("/Users/wael/Code/Fleet"))
        #expect(msgs[1].content.contains("swiftPackage"))
        #expect(msgs[1].content.contains("HANDOFF.md"))
    }

    @Test func fallbackPromptSynthesizesStructuredGoal() {
        let out = engine.synthesizeStructuredFallbackPrompt(
            roughIdea: "Optimize scheduler",
            style: .optimizationLoop,
            repoContext: ProjectRepositoryContext(repoPath: "/Users/wael/Code/Fleet", gitBranch: "main")
        )
        #expect(out.contains("Optimize scheduler"))
        #expect(out.contains("Fleet"))
        #expect(out.contains("Optimization & Improvement Loop"))
    }

    @Test func codexIsRankedPrimaryPromptArchitectSource() {
        let local = PromptGeneratorSource.localModel(
            hostID: "macbook",
            hostName: "MacBook Pro",
            model: "qwen3-coder-next",
            runtime: .lmstudio,
            baseURL: URL(string: "http://127.0.0.1:1234")!,
            isLoaded: true
        )
        let agy = PromptGeneratorSource.cloudModel(
            providerID: "agy",
            providerName: "Gemini Antigravity",
            modelID: "gemini-4-argon-high",
            executablePath: "/Users/wael/.local/bin/agy"
        )
        let claude = PromptGeneratorSource.cloudModel(
            providerID: "claude",
            providerName: "Anthropic Claude",
            modelID: "claude-opus-5-5-high",
            executablePath: "/Users/wael/.local/bin/claude"
        )
        let codexSol = PromptGeneratorSource.cloudModel(
            providerID: "codex",
            providerName: "OpenAI Codex",
            modelID: "gpt-6.2-sol",
            executablePath: "/Users/wael/.local/bin/codex"
        )
        let codexAstra = PromptGeneratorSource.cloudModel(
            providerID: "codex",
            providerName: "OpenAI Codex",
            modelID: "gpt-6-astra",
            executablePath: "/Users/wael/.local/bin/codex"
        )

        let ranked = engine.rankSources([local, agy, claude, codexSol, codexAstra])
        #expect(ranked.first?.isCodex == true)
        #expect(ranked.first?.id == codexAstra.id)
        #expect(engine.selectPrimarySource(cloudSources: [agy, claude, codexSol, codexAstra], localSources: [local])?.id == codexAstra.id)
    }

    @Test func buildCodexArgumentsPassesModelAndReadOnlyEphemeralFlags() {
        let args = engine.buildCodexArguments(
            modelID: "gpt-6-astra",
            prompt: "Craft a clean engineering goal",
            repoPath: "/Users/wael/Code/Fleet"
        )
        #expect(args.contains("exec"))
        #expect(args.contains("--skip-git-repo-check"))
        #expect(args.contains("--ephemeral"))
        #expect(args.contains("-s"))
        #expect(args.contains("read-only"))
        #expect(args.contains("--color"))
        #expect(args.contains("never"))
        #expect(args.contains("-m"))
        #expect(args.contains("gpt-6-astra"))
        #expect(args.contains("-C"))
        #expect(args.contains("/Users/wael/Code/Fleet"))
        #expect(args.contains("-c"))
        #expect(args.contains("model_reasoning_effort=\"low\""))
        #expect(args.last == "Craft a clean engineering goal")
    }

    @Test func extractAcceptanceGatesParsesChecklistAndVerificationCommands() {
        let prompt = """
        # Feature Implementation: Improve Flow UI

        ## Acceptance Criteria
        - [ ] Satellites stop orbiting when a stage is done
        - [x] Unit tests pass via `swift test`
        - [ ] App bundle builds cleanly via `scripts/bundle.sh`
        """
        let gates = engine.extractAcceptanceGates(from: prompt)
        #expect(gates.count == 3)
        #expect(gates[0].title == "Satellites stop orbiting when a stage is done")
        #expect(gates[0].isAccepted == false)
        #expect(gates[1].isAccepted == true)
        #expect(gates[1].verificationCommand == "swift test")
        #expect(gates[2].verificationCommand == "scripts/bundle.sh")
    }

    @Test func extractAcceptanceGatesSynthesizesDefaultsWhenEmpty() {
        let ctx = ProjectRepositoryContext(repoPath: "/Users/wael/Code/Fleet", gitBranch: "main", detectedBuildSystem: .swiftPackage)
        let gates = engine.extractAcceptanceGates(from: "Simple prompt without checklist", repoContext: ctx)
        #expect(gates.count == 4)
        #expect(gates.contains { $0.verificationCommand == "swift test" })
    }

    @Test func estimateExecutionQuantifiesProgressAndWaves() {
        let active = engine.estimateExecution(
            for: "Build a new prompt studio",
            style: .engineeringGoal,
            activeProgress: 0.5,
            elapsedSeconds: 4.0,
            isCompleted: false
        )
        #expect(active.estimatedWaves == 3)
        #expect(active.estimatedSubtasks == 5)
        #expect(active.quantification.percentComplete == 50)
        #expect(active.estimatedDurationSeconds > 0)

        let done = engine.estimateExecution(
            for: "Build a new prompt studio",
            style: .conciseTask,
            activeProgress: 1.0,
            elapsedSeconds: 2.0,
            isCompleted: true
        )
        #expect(done.estimatedWaves == 2)
        #expect(done.estimatedSubtasks == 2)
        #expect(done.quantification.percentComplete == 100)
        #expect(done.quantification.remainingMinutes == 0)
    }

    @Test func fallbackPromptIncludesAcceptanceAndDurationBudget() {
        let out = engine.synthesizeStructuredFallbackPrompt(
            roughIdea: "Polish UX",
            style: .engineeringGoal,
            repoContext: ProjectRepositoryContext(repoPath: "/Users/wael/Code/Fleet", gitBranch: "main", detectedBuildSystem: .swiftPackage)
        )
        #expect(out.contains("## Implementation Waves"))
        #expect(out.contains("## Acceptance Criteria"))
        #expect(out.contains("## Verification & Duration Budget"))
        #expect(out.contains("swift test"))
    }
}
