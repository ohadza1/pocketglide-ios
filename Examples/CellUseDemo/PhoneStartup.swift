import Foundation
import Network
import NetworkExtension

// The local tunnel can mask the default route. Observe both physical interfaces
// separately and never treat a monitor's initial, unknown state as offline.
@MainActor final class PhonePath {
    private let cellular = NWPathMonitor(requiredInterfaceType:.cellular)
    private let wifi = NWPathMonitor(requiredInterfaceType:.wifi)
    private(set) var hasCellular: Bool?
    private(set) var hasWiFi: Bool?

    init() {
        cellular.pathUpdateHandler = { [weak self] path in
            Task { @MainActor in self?.hasCellular = path.status == .satisfied }
        }
        wifi.pathUpdateHandler = { [weak self] path in
            Task { @MainActor in self?.hasWiFi = path.status == .satisfied }
        }
        cellular.start(queue:.main)
        wifi.start(queue:.main)
    }

    func cancel() {
        cellular.cancel()
        wifi.cancel()
    }

    // Data can be enabled seconds before the modem has a usable route.
    // Verify TLS only. Never send account, microphone or screen data here.
    func waitForInternet() async throws {
        let probe = NWConnection(host:"chatgpt.com",port:443,using:.tls)
        probe.start(queue:.main)
        defer { probe.cancel() }
        let deadline = ContinuousClock.now.advanced(by:.seconds(10))
        while ContinuousClock.now < deadline {
            switch probe.state {
            case .ready: return
            case .failed, .cancelled: throw GlideError(PhoneStartup.restoreMessage)
            default: try await Task.sleep(for:.milliseconds(100))
            }
        }
        throw GlideError(PhoneStartup.restoreMessage)
    }
}

@MainActor enum PhoneStartup {
    static let restoreMessage = "Turn Cellular Data back on. Wait for service, then try again."

    // Never leave the user waiting through the normal discovery timeouts
    // with their phone and Personal Hotspot offline.
    private static func retryLocal(_ model:ProbeModel, fromShortcut:Bool) async throws {
        let attempt = Task { try await model.restorePhone(fromShortcut:fromShortcut) }
        let limit = Task {
            do { try await Task.sleep(for:.seconds(10)) } catch { return }
            attempt.cancel()
        }
        defer { limit.cancel() }
        try await withTaskCancellationHandler {
            try await attempt.value
        } onCancel: { attempt.cancel() }
    }

    static func connect(_ model:ProbeModel, fromShortcut:Bool, path:PhonePath = PhonePath(),
                        automation:ShortcutHandoff? = nil, progress:(SkydiveAttributes.Phase) -> Void) async throws {
        defer { path.cancel() }
        func cellularOnly() -> Bool { path.hasCellular == true && path.hasWiFi == false }
        do {
            try await model.restorePhone(fromShortcut:fromShortcut,cellularOnly:cellularOnly,
                                         wifiAvailable:{ path.hasWiFi == true })
            return
        } catch GlideReconnectError.localService {
            guard cellularOnly() else { throw GlideReconnectError.localService }
        }
        try Task.checkCancellation()
        // Shortcuts owns the two system settings actions. Explicitly wait
        // for its next intent before each step, even if the route changes.
        progress(automation == nil ? .dataOff : .automaticRetry)
        automation?.stillCellularOnly = { path.hasCellular == true && path.hasWiFi == false }
        try await automation?.pause(at:.needsOff)
        automation?.stillCellularOnly = nil
        let deadline = ContinuousClock.now.advanced(by:.seconds(automation == nil ? 15 : 3))
        while cellularOnly() {
            guard ContinuousClock.now < deadline else {
                throw GlideError("Controls didn’t connect. Make sure Cellular Data is on before retrying.")
            }
            try await Task.sleep(for:.milliseconds(100))
        }
        try Task.checkCancellation()
        if automation == nil { progress(.localRetry) }
        do {
            // Restart stale discovery once the route changes. Never start pairing.
            if path.hasWiFi == true {
                try await model.restorePhone(fromShortcut:fromShortcut)
            } else {
                try await retryLocal(model,fromShortcut:fromShortcut)
            }
            try Task.checkCancellation()
            if let automation {
                progress(.checking)
                try await automation.pause(at:.needsOn)
            } else if path.hasCellular == false { progress(.dataOn) }
            let onlineDeadline = ContinuousClock.now.advanced(by:.seconds(18))
            while path.hasCellular != true && path.hasWiFi != true {
                guard ContinuousClock.now < onlineDeadline else { throw GlideError(restoreMessage) }
                try await Task.sleep(for:.milliseconds(100))
            }
            if automation == nil { progress(.checking) }
            try await path.waitForInternet()
            try Task.checkCancellation()
            // Keep the established link through the network handoff. A frame
            // from before the switch cannot confirm that controls survived it.
            let previous = model.receivedFrameCount
            let frameDeadline = ContinuousClock.now.advanced(by:.seconds(3))
            while model.hasSession && model.localConnection.status == .connected && ContinuousClock.now < frameDeadline {
                if model.receivedFrameCount > previous && model.readyForSkydive(fromShortcut:fromShortcut) { return }
                try await Task.sleep(for:.milliseconds(50))
            }
            throw GlideError("Phone control disconnected when the network changed. Retry with your iPhone upright.")
        } catch {
            if !model.closing && (model.hasSession || model.connecting || model.discoveryActive) { await model.stop() }
            try Task.checkCancellation()
            if path.hasCellular == false { throw GlideError(restoreMessage) }
            throw error
        }
    }
}
