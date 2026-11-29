import Foundation
import Testing
@testable import FleetCore

@Suite("Cloud Service Budgets & Token Spend")
struct CloudServiceBudgetTests {
    /// Subscription prices are not API credit; defaults must not invent plan prices or user-specific paths.
    @Test func defaultCloudPlansDoNotInventPrices() {
        for s in CloudServicePlanConfig.defaultServices {
            #expect(s.monthlyPlanBudgetUSD == 0)
            #expect(s.additionalSpendLimitUSD == 0)
            #expect(s.totalBudgetCeilingUSD == 0)
            #expect(!s.executablePath.contains("/Users/"))
        }
    }

    @Test func configBackwardCompatibilitySeedsDefaultCloudServices() throws {
        let minimal = #"{"hosts":[{"id":"box","tailscaleIP":"192.0.2.22","runtimes":[{"kind":"ollama"}]}]}"#
        let cfg = try JSONDecoder().decode(FleetConfig.self, from: Data(minimal.utf8))
        #expect(cfg.cloudServices.count == 3)
        #expect(cfg.cloudServices.map(\.id) == ["agy", "codex", "claude"])
    }

    @Test func engineParsesClaudeStatsAndEnforcesBudget() throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("fleet-cloud-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmp.appendingPathComponent(".claude"), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmp) }

        let stats = """
        {
          "version": 2,
          "totalSessions": 12,
          "totalMessages": 340,
          "modelUsage": {
            "claude-opus-5-5": {
              "inputTokens": 1000000,
              "outputTokens": 2000000,
              "cacheReadInputTokens": 500000,
              "cacheCreationInputTokens": 100000
            }
          }
        }
        """
        try Data(stats.utf8).write(to: tmp.appendingPathComponent(".claude/stats-cache.json"))

        let engine = CloudServiceBudgetEngine(homeDirectory: tmp.path)
        let claudeCfg = CloudServicePlanConfig.defaultServices.first { $0.id == "claude" }!
        let snap = engine.discover(config: claudeCfg)

        #expect(snap.totalSessions == 12)
        #expect(snap.totalMessages == 340)
        #expect(snap.totalInputTokens == 1_000_000)
        #expect(snap.totalOutputTokens == 2_000_000)
        #expect(snap.discoveredModels.contains { $0.id == "claude-opus-5-5" })
        // Token counts are real; converting them into "spend" against a subscription price would be fabricated.
        #expect(snap.estimatedPlanSpendUSD == 0)
        #expect(snap.estimatedExtraSpendUSD == 0)
        // No Fleet cap configured → not blocked; a user cap is enforced.
        #expect(engine.canAllocateWithinBudget(snapshot: snap, estimatedCostUSD: 100.0))
        var capped = claudeCfg
        capped.additionalSpendLimitUSD = 5
        let cappedSnap = engine.discover(config: capped)
        #expect(!engine.canAllocateWithinBudget(snapshot: cappedSnap, estimatedCostUSD: 100.0))
    }

    @Test func missingStatsDoesNotFabricateModels() throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("fleet-cloud-empty-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        let engine = CloudServiceBudgetEngine(homeDirectory: tmp.path)
        let cfg = CloudServicePlanConfig.defaultServices.first { $0.id == "claude" }!
        #expect(engine.discover(config: cfg).discoveredModels.isEmpty)
    }
}
