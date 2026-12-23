// Modified by ohadza1 for PocketGlide from JuanQuenga/skydive-ios (1f6c41b). See MODIFICATIONS.md.
import Foundation
import DeviceHubCore
import DeviceHubMedia
import NetworkExtension

enum GlideReconnectError: Error {
    case tunnel, unavailable, discovery, localService, choose, pairing, network, portrait, busy
}

@MainActor extension ProbeModel {
    var readyToStream: Bool {
        readyForSkydive(fromShortcut:false)
    }

    func readyForSkydive(fromShortcut:Bool) -> Bool {
        guard canStartSkydive(fromShortcut:fromShortcut), let frame = latestFrame,
              frame.metadata.orientation == .portrait else { return false }
        return (0...1.5).contains(-frame.metadata.receivedAt.timeIntervalSinceNow)
    }

    private func ensureTunnel(existingOnly: Bool) async throws {
        try Task.checkCancellation()
        guard localConnection.status != .connected else { return }
        do { try await localConnection.connect(displayName:"PocketGlide",existingOnly:existingOnly) }
        catch { try Task.checkCancellation(); throw GlideReconnectError.tunnel }
        try Task.checkCancellation()
    }

    // Called only following an explicit Start. Never start pairing here.
    func restorePhone(fromShortcut:Bool = false, cellularOnly: () -> Bool = { false },
                      wifiAvailable: () -> Bool = { false }) async throws {
        try Task.checkCancellation()
        if readyForSkydive(fromShortcut:fromShortcut) { return }
        guard agentRun?.active != true, !pairing else { throw GlideReconnectError.busy }
        // Allow a returning foreground session to deliver its next frame.
        for _ in 0..<10 where closing || hasSession || connecting {
            try await Task.sleep(for:.milliseconds(150))
            if readyForSkydive(fromShortcut:fromShortcut) { return }
        }
        guard !closing else { throw GlideReconnectError.busy }
        let firstEvent = await routeEventSequence()
        // Stop already closed the transport. Keep the idle paired client.
        if hasSession || connecting || discoveryActive { await stop() }
        try Task.checkCancellation()
        try await ensureTunnel(existingOnly:fromShortcut)
        await prepare()
        try Task.checkCancellation()
        guard initialized else { throw GlideReconnectError.network }
        startDiscovery()
        let saved = UserDefaults.standard.string(forKey:"glide.lastPhone")
        for _ in 0..<60 where devices.isEmpty {
            try await Task.sleep(for:.milliseconds(40))
        }
        try Task.checkCancellation()
        guard !devices.isEmpty else { throw GlideReconnectError.pairing }
        let selected: DeviceSummary
        if let saved, let match = devices.first(where:{ $0.id.rawValue == saved }) {
            selected = match
        } else if saved == nil && devices.count == 1 {
            // Upgrade from builds that saved only the connected-once flag.
            selected = devices[0]
        } else {
            throw GlideReconnectError.choose
        }
        func monitorTunnel() -> Bool { wifiAvailable() || cellularOnly() }
        var attemptEvent = firstEvent
        var retriedDiscovery = false
        var restartedTunnel = false
        do {
            while true {
                do {
                    try await waitForPhone(selected,fromShortcut:fromShortcut,
                                           firstAttempt:!retriedDiscovery && !restartedTunnel,
                                           checkFailureSince:attemptEvent,
                                           monitorTunnel:monitorTunnel)
                    return
                } catch GlideReconnectError.tunnel {
                    // The paired phone was selected, but the local route failed.
                    // Retry the saved tunnel once on either path before considering data recovery.
                    try Task.checkCancellation()
                    guard !restartedTunnel, monitorTunnel() else { throw GlideReconnectError.tunnel }
                    if discoveryActive || connecting || hasSession { await stop() }
                    try Task.checkCancellation()
                    guard monitorTunnel() else { throw GlideReconnectError.tunnel }
                    do { try await localConnection.restartExisting() }
                    catch { try Task.checkCancellation(); throw GlideReconnectError.tunnel }
                    restartedTunnel = true
                } catch GlideReconnectError.discovery {
                    // An empty Bonjour result on its own calls for a browser refresh.
                    guard !retriedDiscovery, !restartedTunnel else { throw GlideReconnectError.discovery }
                    retriedDiscovery = true
                    try Task.checkCancellation()
                    if discoveryActive { await stop() }
                    try await ensureTunnel(existingOnly:true)
                }
                try Task.checkCancellation()
                attemptEvent = await routeEventSequence()
                try Task.checkCancellation()
                startDiscovery()
            }
        } catch {
            if !closing && (hasSession || connecting) { await stop() }
            try Task.checkCancellation()
            if case GlideReconnectError.discovery = error, localConnection.status != .connected {
                throw GlideReconnectError.tunnel
            }
            // Only a fresh refusal from the paired phone through the restored
            // tunnel can authorize the shortcut to interrupt cellular data.
            if let failure = error as? GlideReconnectError, failure == .tunnel || failure == .discovery,
               restartedTunnel, cellularOnly(), localConnection.status == .connected,
               await localServiceUnavailable(since:attemptEvent) {
                try Task.checkCancellation()
                throw GlideReconnectError.localService
            }
            throw error
        }
    }

    func waitForPhone(_ selected: DeviceSummary, fromShortcut:Bool = false, firstAttempt:Bool = false,
                      checkFailureSince:Int? = nil, monitorTunnel:() -> Bool = { false }) async throws {
        var deadline = ContinuousClock.now.advanced(by:.seconds(firstAttempt ? 4 : (fromShortcut ? 7 : 20)))
        var nextCheck = ContinuousClock.now.advanced(by:.milliseconds(400))
        var requested = false
        while ContinuousClock.now < deadline {
            try Task.checkCancellation()
            if monitorTunnel(), localConnection.status != .connected {
                throw GlideReconnectError.tunnel
            }
            if requested && readyForSkydive(fromShortcut:fromShortcut) {
                UserDefaults.standard.set(selected.id.rawValue,forKey:"glide.lastPhone")
                UserDefaults.standard.set(true,forKey:"glide.connectedOnce")
                return
            }
            if !requested, (fromShortcut || !backgrounded), canStart, discoveryActive,
               let target = devices.first(where:{ $0.id == selected.id && $0.reachability == .reachable }) {
                connect(to:target)
                requested = true
                deadline = ContinuousClock.now.advanced(by:.seconds(fromShortcut ? 12 : 25))
            }
            if !requested, let checkFailureSince, ContinuousClock.now >= nextCheck {
                nextCheck = .now.advanced(by:.milliseconds(250))
                if monitorTunnel(), await tunnelVerificationFailed(since:checkFailureSince) {
                    throw GlideReconnectError.tunnel
                }
            }
            if requested && !connecting && !hasSession {
                if let checkFailureSince, monitorTunnel(), await tunnelVerificationFailed(since:checkFailureSince) {
                    throw GlideReconnectError.tunnel
                }
                break
            }
            if requested && readyForSkydive(fromShortcut:fromShortcut) { continue }
            try await Task.sleep(for:.milliseconds(40))
        }
        guard requested else { throw GlideReconnectError.discovery }
        if hasSession, let frame = latestFrame, frame.metadata.orientation != .portrait {
            throw GlideReconnectError.portrait
        }
        throw GlideReconnectError.unavailable
    }

    func startFailure(_ error:Error) -> String {
        switch error as? GlideReconnectError {
        case .pairing, .choose: return "Open PocketGlide and select your paired iPhone in Phone control."
        case .tunnel: return "Open PocketGlide to check the local VPN. Another VPN may be active."
        case .network: return "Check Local Network access for PocketGlide in Settings."
        case .portrait: return "Hold your iPhone upright and try again."
        case .busy: return "Phone control is busy. Try again in a moment."
        case .discovery: return "Couldn’t find the paired iPhone. Check Local Network access for PocketGlide."
        case .localService: return "iPhone control didn’t respond over the local VPN. On cellular, keep data on when starting and follow any prompts."
        default:
            switch lastFailure {
            case .needsPairing, .corruptPairingRecord, .peerAuthenticationFailed:
                return "PocketGlide couldn’t verify your pairing. Open Settings, then Phone control to pair again."
            case .developerModeDisabled: return "Turn on Developer Mode in Settings under Privacy & Security."
            case .localNetworkDenied: return "Allow PocketGlide in Settings → Privacy & Security → Local Network."
            case .deviceLocked: return "Unlock this iPhone and try again."
            case .deviceBusy: return "iPhone control is in use. End the other session and retry."
            case .developerImageUnavailable, .developerImageIncompatible: return "Connect this iPhone to Xcode to prepare it for development."
            default: return "PocketGlide found your iPhone but couldn’t start screen control. Retry from Phone control."
            }
        }
    }
}
