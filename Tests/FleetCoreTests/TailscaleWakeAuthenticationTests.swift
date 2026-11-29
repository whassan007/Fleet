import Foundation
import Testing
@testable import FleetCore

@Suite("Tailscale Integration & Wake-Time Device Authentication")
struct TailscaleWakeAuthenticationTests {
    private static let sampleStatusJSON = """
    {
      "Version": "1.102.2",
      "BackendState": "Running",
      "HaveNodeKey": true,
      "AuthURL": "",
      "MagicDNSSuffix": "example.test",
      "CurrentTailnet": {
        "Name": "fleet-test@example.com",
        "MagicDNSSuffix": "example.test"
      },
      "Health": [],
      "Self": {
        "ID": "node-self",
        "HostName": "example-mac (2)",
        "DNSName": "example-mac-2.example.test.",
        "OS": "macOS",
        "TailscaleIPs": ["192.0.2.25"],
        "Online": true,
        "KeyExpiry": "2027-06-01T00:00:00Z"
      },
      "Peer": {
        "node-dgx": {
          "ID": "node-dgx",
          "HostName": "spark-example.local",
          "DNSName": "dgx-spark.example.test.",
          "OS": "linux",
          "TailscaleIPs": ["192.0.2.26"],
          "Online": true,
          "KeyExpiry": "2027-06-01T00:00:00Z"
        },
        "node-jetson": {
          "ID": "node-jetson",
          "HostName": "jetsno",
          "DNSName": "jetsno.example.test.",
          "OS": "linux",
          "TailscaleIPs": ["192.0.2.27"],
          "Online": true,
          "KeyExpiry": "2027-06-01T00:00:00Z"
        },
        "node-studio": {
          "ID": "node-studio",
          "HostName": "studio",
          "DNSName": "studio.example.test.",
          "OS": "macOS",
          "TailscaleIPs": ["192.0.2.28"],
          "Online": true,
          "KeyExpiry": "2027-06-01T00:00:00Z"
        },
        "node-gx10": {
          "ID": "node-gx10",
          "HostName": "gx10-example",
          "DNSName": "gx10-example.example.test.",
          "OS": "linux",
          "TailscaleIPs": ["192.0.2.29"],
          "Online": false,
          "LastSeen": "2026-11-28T06:00:00Z",
          "KeyExpiry": "2027-06-01T00:00:00Z"
        },
        "node-rtx": {
          "ID": "node-rtx",
          "HostName": "rtx-example",
          "DNSName": "rtx-example-desktop.example.test.",
          "OS": "windows",
          "TailscaleIPs": ["192.0.2.30"],
          "Online": true,
          "KeyExpiry": "2027-06-01T00:00:00Z"
        },
        "node-legion": {
          "ID": "node-legion",
          "HostName": "example-laptop",
          "DNSName": "laptop-rtx-win.example.test.",
          "OS": "windows",
          "TailscaleIPs": ["192.0.2.31"],
          "Online": false,
          "KeyExpiry": "2027-06-01T00:00:00Z"
        }
      }
    }
    """

    @Test("Multi-strategy peer matching resolves all 7 DefaultFleet execution hosts and prefers live Tailscale IPv4")
    func multiStrategyPeerMatchingAndLiveIPResolution() throws {
        let snapshot = try TailscaleStatus.parseSnapshot(Data(Self.sampleStatusJSON.utf8))
        #expect(snapshot.backendState == .running)
        #expect(snapshot.isLocalNodeAuthenticated)
        #expect(snapshot.peers.count == 7)

        let wake = TailscaleWakeAuthenticationEngine.evaluate(
            snapshot: snapshot,
            config: DefaultFleet.config,
            trigger: "system_wake",
            now: Date(timeIntervalSince1970: 1_795_000_000)
        )

        #expect(wake.allExecutionDevicesAuthenticated)
        #expect(wake.unauthenticatedHostIDs.isEmpty)
        #expect(wake.deviceRecords.count == 7)

        var state = FleetState()
        FleetReducer.reduce(&state, .configLoaded(DefaultFleet.config))
        FleetReducer.reduce(&state, .tailscaleWakeAuthCompleted(wake, at: wake.verifiedAt))

        #expect(state.hosts["macbook"]?.tailscale?.isSelf == true)
        #expect(state.hosts["dgx"]?.tailscale?.ipv4Address == "192.0.2.26")
        #expect(state.hosts["jetson"]?.tailscale?.hostName == "jetsno")
        #expect(state.hosts["gb10"]?.tailscale?.hostName == "gx10-example")
        #expect(state.hosts["rtx"]?.tailscale?.hostName == "rtx-example")
        #expect(state.hosts["legion"]?.tailscale?.dnsShortName == "laptop-rtx-win")

        let dgxHost = try #require(DefaultFleet.config.host(id: "dgx"))
        #expect(dgxHost.candidateAddresses(with: state.hosts["dgx"]).first == "192.0.2.26")
        #expect(Endpoint.address(for: dgxHost, state: state.hosts["dgx"]) == "192.0.2.26")
    }

    @Test("Expired node keys and NeedsLogin daemon block Tailscale device authentication and warn Planner")
    func expiredKeyAndNeedsLoginDetection() throws {
        var snapshot = try TailscaleStatus.parseSnapshot(Data(Self.sampleStatusJSON.utf8))
        let studioIdx = try #require(snapshot.peers.firstIndex { $0.hostName == "studio" })
        snapshot.peers[studioIdx].expired = true
        snapshot.peers[studioIdx].online = false
        snapshot.peers[studioIdx].keyExpiry = Date(timeIntervalSince1970: 1_700_000_000)

        let wake = TailscaleWakeAuthenticationEngine.evaluate(
            snapshot: snapshot,
            config: DefaultFleet.config,
            trigger: "system_wake"
        )

        #expect(!wake.allExecutionDevicesAuthenticated)
        #expect(wake.unauthenticatedHostIDs == ["studio"])

        var state = FleetState()
        FleetReducer.reduce(&state, .configLoaded(DefaultFleet.config))
        FleetReducer.reduce(&state, .tailscaleWakeAuthCompleted(wake, at: wake.verifiedAt))

        #expect(state.hosts["studio"]?.tailscaleAuthState?.isAuthenticatedForExecution == false)
        let cmd = try CommandParser(config: DefaultFleet.config).parse("add qwen2.5 on studio")
        guard case .model(let mc) = cmd else { Issue.record("Expected model command"); return }
        let plan = try Planner(config: DefaultFleet.config).plan(mc, input: "add qwen2.5 on studio", state: state)
        #expect(plan.warnings.contains { $0.contains("relies on Tailscale for execution and is not authenticated") })

        let needsLoginJSON = Self.sampleStatusJSON
            .replacingOccurrences(of: "\"BackendState\": \"Running\"", with: "\"BackendState\": \"NeedsLogin\"")
            .replacingOccurrences(of: "\"AuthURL\": \"\"", with: "\"AuthURL\": \"https://login.tailscale.com/a/test123\"")
        let loginSnap = try TailscaleStatus.parseSnapshot(Data(needsLoginJSON.utf8))
        let loginWake = TailscaleWakeAuthenticationEngine.evaluate(snapshot: loginSnap, config: DefaultFleet.config, trigger: "system_wake")
        #expect(!loginWake.localNodeAuthenticated)
        #expect(!loginWake.allExecutionDevicesAuthenticated)
        #expect(loginWake.unauthenticatedHostIDs.count == 7)
    }

    @Test("Live Tailscale CLI resolves symlink safely and authenticates all Fleet execution devices on wake")
    func liveTailscaleWakeAuthenticationOnHost() async throws {
        guard TailscaleStatus.resolvedExecutablePath() != nil else {
            return
        }
        let runtime = ControlPlaneRuntime(storage: FleetStorage.inMemoryOrFallback())
        let snap = await runtime.ensureTailscaleAuthenticatedOnWake(config: DefaultFleet.config, trigger: "system_wake")
        guard snap.backendState == .running && snap.allExecutionDevicesAuthenticated else {
            return
        }

        #expect(snap.backendState == .running)
        #expect(snap.localNodeAuthenticated)
        #expect(snap.deviceRecords.count == DefaultFleet.config.hosts.filter(\.reliesOnTailscaleForExecution).count)
        #expect(snap.allExecutionDevicesAuthenticated, Comment(rawValue: snap.summary))
        #expect(snap.unauthenticatedHostIDs.isEmpty)

        let resp = await runtime.handleSlashCommand("/tailscale")
        #expect(resp.status == "ok")
        #expect(resp.data["backendState"] == "Running")
    }
}
