import Foundation
import Testing
@testable import FleetCore

struct ControlPlaneIsolationTests {
    private let hosts = [
        HostConfig(id: "desk", name: "Desk", os: .macos, tailscaleIP: "192.0.2.10", tailscaleName: "desk-mac",
                   lanIP: "192.0.2.11", isLocal: true),
        HostConfig(id: "worker", name: "Worker", os: .linux, tailscaleIP: "192.0.2.20", tailscaleName: "worker-box"),
    ]

    private func isLocal(_ string: String) -> Bool {
        guard let url = URL(string: string) else { return false }
        return ControlPlaneIsolation.isControlPlaneEndpoint(url, hosts: hosts, machineName: "Desk-Mac.local")
    }

    @Test func everyAddressOfTheControlPlaneIsRejected() {
        for url in ["http://localhost:1234", "http://127.0.0.1:1234", "http://127.8.8.8", "http://[::1]:11434",
                    "http://0.0.0.0:8080", "http://desk-mac.local:1234", "http://192.0.2.10:11434",
                    "http://192.0.2.11:11434", "http://desk-mac:11434", "http://desk-mac.tail0000." + "ts.net:11434"] {
            #expect(isLocal(url), "\(url)")
        }
    }

    @Test func remoteWorkersAreAllowed() {
        for url in ["http://192.0.2.20:11434", "http://worker-box:11434", "http://127.example.com"] {
            #expect(!isLocal(url), "\(url)")
        }
    }

    @Test func guardCannotBeBypassedWithANonStandardLoopbackAddress() async {
        let policy = RemoteOnlyExecutionPolicy()
        await #expect(throws: RemoteExecutionPolicyViolation.self) {
            try await policy.validateInferenceEndpoint(url: URL(fileURLWithPath: "/").appendingPathComponent("x"))
        }
        await #expect(throws: RemoteExecutionPolicyViolation.self) {
            guard let url = URL(string: "http://127.0.0.2:1234") else { return }
            try await policy.validateInferenceEndpoint(url: url)
        }
    }
}
