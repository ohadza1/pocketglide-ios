// Modified by ohadza1 for PocketGlide from JuanQuenga/skydive-ios (1f6c41b). See MODIFICATIONS.md.
#if os(iOS)
import Foundation
@preconcurrency import NetworkExtension

/// Host-app controller. Retain one instance per embedded provider identifier.
/// Starting the VPN does not establish pairing or a developer-service session.
@MainActor
public final class CellUseTunnelController {
    public let providerBundleIdentifier: String
    private var manager: NETunnelProviderManager?
    private var busy = false
    private var cancelled = false

    public init(providerBundleIdentifier: String) {
        self.providerBundleIdentifier = providerBundleIdentifier
    }

    public var status: NEVPNStatus { manager?.connection.status ?? .invalid }

    public private(set) var restartCount = 0

    /// Cycle only a saved, enabled profile matching this provider and route.
    /// Never save preferences or request consent during recovery.
    public func restartExisting(configuration: TunnelConfiguration = .standard) async throws {
        try await start(configuration:configuration, displayName:"", existingOnly:true, restart:true)
    }

    /// Saves the profile (iOS can ask for consent), starts it, and waits for connected.
    /// The timeout covers tunnel startup, not time spent in the system consent dialog.
    public func connect(configuration: TunnelConfiguration = .standard,
                        displayName: String = "cell-use local connection",
                        existingOnly: Bool = false) async throws {
        try await start(configuration:configuration, displayName:displayName, existingOnly:existingOnly, restart:false)
    }

    private func start(configuration: TunnelConfiguration, displayName: String,
                       existingOnly: Bool, restart: Bool) async throws {
        guard !busy else { throw TunnelError.operationInProgress }
        guard !providerBundleIdentifier.isEmpty else { throw TunnelError.invalidConfiguration }
        busy = true
        cancelled = false
        defer { busy = false }

        if restart {
            // Observe shutdown on the same connection that started the tunnel.
            // Loading another manager mid-shutdown can leave its status stale.
            guard let previous = manager, previous.isEnabled,
                  let profile = previous.protocolConfiguration as? NETunnelProviderProtocol,
                  profile.providerBundleIdentifier == providerBundleIdentifier,
                  (try? TunnelConfiguration(providerValues:profile.providerConfiguration)) == configuration
            else { throw TunnelError.invalidConfiguration }
            try checkCancellation()
            restartCount += 1
            let connection = previous.connection
            if connection.status != .disconnected && connection.status != .disconnecting &&
                connection.status != .invalid {
                connection.stopVPNTunnel()
            }
            // stopVPNTunnel returns before iOS removes the local route.
            let deadline = ContinuousClock.now.advanced(by:.seconds(8))
            while connection.status != .disconnected && connection.status != .invalid {
                try checkCancellation()
                guard ContinuousClock.now < deadline else { throw TunnelError.connectionTimedOut }
                try await Task.sleep(for:.milliseconds(80))
            }
            try checkCancellation()
        }
        let saved = try await NETunnelProviderManager.loadAllFromPreferences()
        try checkCancellation()
        let matches = saved.filter {
            ($0.protocolConfiguration as? NETunnelProviderProtocol)?.providerBundleIdentifier
                == providerBundleIdentifier
        }
        guard matches.count <= 1 else { throw TunnelError.invalidConfiguration }
        let manager = matches.first ?? NETunnelProviderManager()
        self.manager = manager
        let existing = manager.protocolConfiguration as? NETunnelProviderProtocol
        let existingConfiguration = try? TunnelConfiguration(providerValues: existing?.providerConfiguration)
        // A previous connection can still be stopping when the host retries.
        // Wait for that same profile rather than asking the user to retry again.
        if manager.connection.status == .disconnecting {
            let deadline = ContinuousClock.now.advanced(by: .seconds(15))
            while manager.connection.status == .disconnecting {
                try checkCancellation()
                guard ContinuousClock.now < deadline else { throw TunnelError.connectionTimedOut }
                try await Task.sleep(for: .milliseconds(150))
            }
        }
        let state = manager.connection.status
        if state == .connected || state == .connecting || state == .reasserting {
            guard existingConfiguration == configuration else { throw TunnelError.configurationInUse }
            try await waitUntilConnected(manager)
            return
        }
        guard state != .disconnecting else { throw TunnelError.operationInProgress }

        // A background shortcut must never create a profile or present VPN consent.
        // Reuse the saved configuration without a save/reload round trip.
        if existingConfiguration == configuration, manager.isEnabled, state == .disconnected {
            try checkCancellation()
            try manager.connection.startVPNTunnel()
            do { try await waitUntilConnected(manager) }
            catch { manager.connection.stopVPNTunnel(); throw error }
            return
        }
        guard !existingOnly else { throw TunnelError.invalidConfiguration }
        let tunnel = NETunnelProviderProtocol()
        tunnel.providerBundleIdentifier = providerBundleIdentifier
        tunnel.serverAddress = configuration.deviceAddress
        tunnel.providerConfiguration = configuration.providerValues
        tunnel.disconnectOnSleep = false
        manager.protocolConfiguration = tunnel
        manager.localizedDescription = displayName
        manager.isEnabled = true
        manager.isOnDemandEnabled = false
        try await manager.saveToPreferences()
        try checkCancellation()
        // Reload the saved configuration before requesting its connection.
        try await manager.loadFromPreferences()
        try checkCancellation()
        try manager.connection.startVPNTunnel()
        do {
            try await waitUntilConnected(manager)
        } catch {
            manager.connection.stopVPNTunnel()
            throw error
        }
    }

    /// Stops only the profile selected by this controller, including pending startup.
    public func disconnect() {
        cancelled = true
        manager?.connection.stopVPNTunnel()
    }

    private func checkCancellation() throws {
        try Task.checkCancellation()
        if cancelled { throw CancellationError() }
    }

    private func waitUntilConnected(_ manager: NETunnelProviderManager) async throws {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: .seconds(15))
        var sawStarting = false
        while clock.now < deadline {
            try checkCancellation()
            switch manager.connection.status {
            case .connected: return
            case .connecting, .reasserting: sawStarting = true
            case .invalid, .disconnecting: throw TunnelError.connectionStopped
            case .disconnected:
                if sawStarting { throw TunnelError.connectionStopped }
            @unknown default: throw TunnelError.connectionStopped
            }
            try await Task.sleep(for: .milliseconds(150))
        }
        throw TunnelError.connectionTimedOut
    }
}
#endif
