import Foundation

/// Deterministic invariant: the Mac running Fleet never serves a workload.
/// Deliberately has no configuration switch.
public enum ControlPlaneIsolation {
    /// True when `url` points at the control plane itself: loopback, this machine's
    /// own name, or any address enrolled for a host marked `isLocal`.
    public static func isControlPlaneEndpoint(
        _ url: URL,
        hosts: [HostConfig] = [],
        machineName: String = ProcessInfo.processInfo.hostName
    ) -> Bool {
        guard var host = url.host?.lowercased(), !host.isEmpty else { return true }
        host = host.trimmingCharacters(in: CharacterSet(charactersIn: "[]."))
        if host == "localhost" || host.hasSuffix(".localhost") || host == "::1" || host == "0.0.0.0" { return true }
        let octets = host.split(separator: ".")
        if octets.count == 4, octets.first == "127", octets.allSatisfy({ UInt8($0) != nil }) { return true }
        if host == machineName.lowercased() { return true }
        return hosts.filter(\.isLocal).contains { local in
            if [local.tailscaleIP, local.lanIP].contains(where: { $0?.lowercased() == host }) { return true }
            guard let name = local.tailscaleName?.lowercased(), !name.isEmpty else { return false }
            return host == name || (host.hasPrefix(name + ".") && host.hasSuffix(".ts.net"))
        }
    }
}
