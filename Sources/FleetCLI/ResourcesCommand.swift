import FleetCore
import Foundation

/// `fleet resources` — live resource discovery, verification and scheduling through the same
/// `ResourceStateStore` the app uses.
///
///   fleet resources [--json] [--ephemeral]
///   fleet resources --verify <profileID> <modelID>
///   fleet resources --schedule <role> [-n N] [--strategy balanced|costOptimized|performanceOptimized|qualityOptimized]
///                   [--local-only] [--project <id>]
///   fleet resources --add <providerID> <baseURL> [--name <display name>]   (key read from FLEET_RESOURCE_KEY)
enum ResourcesCommand {
    static func run(_ args: [String]) async -> Int32 {
        let json = args.contains("--json")
        let ephemeral = args.contains("--ephemeral")
        func value(after flag: String, _ offset: Int = 1) -> String? {
            guard let i = args.firstIndex(of: flag), i + offset < args.count else { return nil }
            return args[i + offset]
        }
        let storage: FleetStorage? = ephemeral ? nil : (try? FleetStorage(location: .directory(FleetStorage.defaultDirectory)))
        let vault: any CredentialVault = ephemeral ? InMemoryCredentialVault() : KeychainCredentialVault()
        let store = ResourceStateStore(storage: storage, vault: vault)
        await store.restore()
        let hosts = (try? ConfigStore().load().hosts) ?? []
        await store.syncHosts(hosts)
        await store.syncInstalledCLIs()

        if let provider = value(after: "--add"), let url = value(after: "--add", 2) {
            let id = "\(provider)-\(UUID().uuidString.prefix(6).lowercased())"
            let p = ConnectionProfile(id: id, providerID: provider, displayName: value(after: "--name") ?? "\(provider) \(url)", baseURL: url)
            let key = ProcessInfo.processInfo.environment["FLEET_RESOURCE_KEY"]
            switch await store.upsert(profile: p, secret: key) {
            case .failure(let e): print("add failed: \(e.kind.rawValue): \(e.message)"); return 1
            case .success: print("registered \(id)")
            }
        }

        let t0 = Date()
        await store.refreshAll()
        let elapsed = Date().timeIntervalSince(t0)

        if let pid = value(after: "--verify"), let model = value(after: "--verify", 2) {
            let r = await store.verify(profileID: pid, modelID: model)
            print("verify \(pid) \(model): \(r.success ? "OK" : "FAILED") \(r.totalMS.map { "\(Int($0)) ms" } ?? "") \(r.error.map { "\($0.kind.rawValue): \($0.message)" } ?? "")")
        }

        if let roleRaw = value(after: "--schedule") {
            guard let role = WorkloadRole(rawValue: roleRaw) else {
                print("unknown role; one of: " + WorkloadRole.allCases.map(\.rawValue).joined(separator: ", ")); return 2
            }
            let n = Int(value(after: "-n") ?? "1") ?? 1
            let strategy = SchedulingStrategy(rawValue: value(after: "--strategy") ?? "balanced") ?? .balanced
            for i in 0..<n {
                let d = await store.schedule(SchedulingRequest(taskID: "cli-\(i + 1)", role: role, projectID: value(after: "--project"),
                                                               strategy: strategy, localOnly: args.contains("--local-only")))
                print("task \(i + 1): \(d.explanation)")
                if args.contains("--explain") {
                    for c in d.candidates.prefix(12) {
                        print("    \(c.rejectedReason == nil ? String(format: "%.2f", c.score) : "  ✗ ") \(c.profileID) \(c.modelID) \(c.rejectedReason ?? "")")
                    }
                }
            }
        }

        let snap = await store.snapshot()
        if json {
            let rows = snap.profiles.map { p -> [String: String] in
                ["id": p.id, "provider": p.providerID, "status": p.effectiveStatus(now: snap.generatedAt).rawValue,
                 "models": "\(p.models.count)", "loaded": "\(p.models.filter { $0.availability >= .loaded }.count)",
                 "error": p.lastError?.message ?? ""]
            }
            if let data = try? JSONSerialization.data(withJSONObject: ["profiles": rows, "discoverySeconds": elapsed], options: [.prettyPrinted, .sortedKeys]) {
                print(String(decoding: data, as: UTF8.self))
            }
            return 0
        }
        print(String(format: "Discovered %d resources on %d machines in %.1f s", snap.profiles.count, snap.machines.count, elapsed))
        func pad(_ s: String, _ n: Int) -> String { s.count >= n ? String(s.prefix(n)) : s + String(repeating: " ", count: n - s.count) }
        print(pad("RESOURCE", 26) + pad("STATUS", 18) + pad("MODELS", 8) + pad("LOADED", 8) + pad("LATENCY", 10) + "QUOTA / NOTES")
        for p in snap.profiles {
            let st = p.effectiveStatus(now: snap.generatedAt)
            let lat = p.observation(ResourceMetricName.latency)?.value.map { "\(Int($0)) ms" } ?? "—"
            let quota = p.observation(ResourceMetricName.quota)?.provenance == .unsupported ? "quota not exposed"
                : (p.observation(ResourceMetricName.creditsRemaining)?.value.map { String(format: "$%.2f credits (provider)", $0) } ?? "")
            let note = p.lastError.map { "\($0.kind.rawValue): \($0.message)" } ?? quota
            print(pad(p.id, 26) + pad(st.label, 18) + pad("\(p.models.count)", 8)
                  + pad("\(p.models.filter { $0.availability >= .loaded }.count)", 8) + pad(lat, 10) + note)
        }
        if !snap.recommendations.isEmpty {
            print("\nRecommendations:")
            for r in snap.recommendations { print("  • \(r.title) — \(r.problem) (confidence \(Int(r.confidence * 100))%, n=\(r.sampleSize))") }
        }
        return 0
    }
}
