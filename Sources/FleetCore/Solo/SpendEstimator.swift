import Foundation

/// Estimates what a run cost. Local models cost $0 in API fees. Cloud models are priced per
/// million tokens with a conservative blended rate. Owner: codex-spend (to be expanded).
public enum SpendEstimator {
    public static func estimateCostUSD(tokens: Int, models: [String]) -> Double {
        guard tokens > 0, !models.isEmpty else { return 0 }
        let perModel = Double(tokens) / Double(models.count)
        return models.reduce(0) { $0 + perModel / 1_000_000 * blendedRatePerMillion(model: $1) }
    }

    public static func blendedRatePerMillion(model: String) -> Double {
        let m = model.lowercased()
        if m.contains("opus") { return 30 }
        if m.contains("sonnet") { return 6 }
        if m.contains("haiku") { return 2 }
        if m.contains("gpt-5") || m.contains("codex") || m.contains("o3") { return 8 }
        if m.contains("gemini") { return 5 }
        return 0 // local / self-hosted
    }
}
