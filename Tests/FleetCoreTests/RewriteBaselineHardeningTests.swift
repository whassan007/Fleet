import Foundation
import Testing
@testable import FleetCore

@Suite("Rewrite Baseline Hardening")
struct RewriteBaselineHardeningTests {
    @Test("PhysicalMachineRegistry persists records, states, and heartbeats across FleetStorage restarts")
    func physicalMachineRegistryPersistsAcrossRestart() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("fleet-pmr-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let storage1 = try FleetStorage(location: .directory(dir))
        let reg1 = PhysicalMachineRegistry(storage: storage1)
        await reg1.registerOrUpdate(PhysicalMachineRecord(
            id: "dgx",
            name: "DGX Spark",
            os: .linux,
            endpoints: ["http://198.51.100.10:11434"],
            operationalState: .offline
        ))
        await reg1.recordHeartbeat(for: "dgx", at: Date(timeIntervalSince1970: 1_800_000_000))
        await reg1.setState(.available, for: "jetson")

        let storage2 = try FleetStorage(location: .directory(dir))
        let reg2 = PhysicalMachineRegistry(storage: storage2)
        let dgx = await reg2.machine("dgx")
        let jetson = await reg2.machine("jetson")

        #expect(dgx?.operationalState == .available)
        #expect(dgx?.endpoints == ["http://198.51.100.10:11434"])
        #expect(jetson?.operationalState == .available)
        #expect(await reg2.allMachines().count == 2)
    }

    @Test("FleetStorage handles concurrent multi-handle WAL writes with busy timeout")
    func fleetStorageHandlesConcurrentMultiHandleWrites() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("fleet-sqlite-wal-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let s1 = try FleetStorage(location: .directory(dir))
        let s2 = try FleetStorage(location: .directory(dir))

        try await withThrowingTaskGroup(of: Void.self) { group in
            group.addTask {
                for i in 0..<25 {
                    try s1.save("val-\(i)", namespace: "concurrent_test", id: "s1-\(i)")
                }
            }
            group.addTask {
                for i in 0..<25 {
                    try s2.save("val-\(i)", namespace: "concurrent_test", id: "s2-\(i)")
                }
            }
            try await group.waitForAll()
        }

        let reader = try FleetStorage(location: .directory(dir))
        let all = try reader.loadAll(String.self, namespace: "concurrent_test")
        #expect(all.count == 50)
    }

    @Test("ControlPlaneRuntime shares its persistent storage with PhysicalMachineRegistry")
    func controlPlaneSharesStorageWithMachineRegistry() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("fleet-cp-pmr-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let storage = try FleetStorage(location: .directory(dir))
        let cp = ControlPlaneRuntime(storage: storage)
        await cp.machineRegistry.setState(.available, for: "studio")

        let reloaded = PhysicalMachineRegistry(storage: storage)
        let studio = await reloaded.machine("studio")
        #expect(studio?.operationalState == .available)
    }
}
