#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

# Run the iOS controller against an asynchronous VPN connection on the Mac.
sed -e '/^#if os(iOS)/d' -e '/^#endif/d' -e '/import NetworkExtension/d' \
    Sources/CellUseTunnel/CellUseTunnelController.swift > "$tmp/controller.swift"
cat > "$tmp/profile.swift" <<'SWIFT'
import Foundation

public enum NEVPNStatus { case invalid, disconnected, connecting, connected, reasserting, disconnecting }
@MainActor final class TestConnection {
    var status = NEVPNStatus.connected
    var starts = 0, stops = 0
    func stopVPNTunnel() {
        stops += 1
        // iOS may still report connected immediately after a stop request.
        Task {
            try? await Task.sleep(for:.milliseconds(15))
            status = .disconnecting
            try? await Task.sleep(for:.milliseconds(100))
            status = .disconnected
        }
    }
    func startVPNTunnel() throws {
        precondition(status == .disconnected)
        starts += 1
        status = .connected
    }
}
@MainActor final class NETunnelProviderProtocol {
    var providerBundleIdentifier: String?
    var providerConfiguration: [String:Any]?
    var serverAddress: String?
    var disconnectOnSleep = false
}
@MainActor final class NETunnelProviderManager {
    static var saved = [NETunnelProviderManager]()
    static func loadAllFromPreferences() async throws -> [NETunnelProviderManager] { saved }
    let connection = TestConnection()
    var protocolConfiguration: Any?
    var localizedDescription: String?
    var isEnabled = true, isOnDemandEnabled = false
    func saveToPreferences() async throws { fatalError("Recovery changed a profile") }
    func loadFromPreferences() async throws { fatalError("Unexpected profile save") }
    init(_ name: String = "") {
        guard !name.isEmpty else {
            connection.status = .invalid
            isEnabled = false
            return
        }
        let p = NETunnelProviderProtocol()
        p.providerBundleIdentifier = name
        p.providerConfiguration = TunnelConfiguration.standard.providerValues
        protocolConfiguration = p
    }
}
@main struct Check {
    @MainActor static func main() async throws {
        let controller = CellUseTunnelController(providerBundleIdentifier:"test.skydive")
        let other = NETunnelProviderManager("unrelated")
        let local = NETunnelProviderManager("test.skydive")
        NETunnelProviderManager.saved = [other,local]
        try await controller.connect(existingOnly:true)
        try await controller.restartExisting()
        precondition(local.connection.stops == 1 && local.connection.starts == 1)
        precondition(controller.status == .connected)
        local.isEnabled = false
        do { try await controller.restartExisting(); fatalError() } catch TunnelError.invalidConfiguration {}
        local.isEnabled = true
        let restart = Task { try await controller.restartExisting() }
        while local.connection.stops == 1 { await Task.yield() }
        restart.cancel()
        do { try await restart.value; fatalError() } catch is CancellationError {}
        precondition(local.connection.starts == 1 && local.connection.stops == 2)
        while local.connection.status != .disconnected { await Task.yield() }
        NETunnelProviderManager.saved = [other]
        do { try await controller.restartExisting(); fatalError() } catch TunnelError.invalidConfiguration {}
        precondition(other.connection.stops == 0 && other.connection.starts == 0)
        print("Delayed VPN shutdown, disabled and removed profiles, cancellation and provider isolation passed")
    }
}
SWIFT
swiftc -swift-version 6 Sources/CellUseTunnel/TunnelConfiguration.swift \
    "$tmp/controller.swift" "$tmp/profile.swift" -o "$tmp/check"
"$tmp/check"
