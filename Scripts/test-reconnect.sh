#!/bin/bash
# Modified by ohadza1 for PocketGlide from JuanQuenga/skydive-ios (1f6c41b). See MODIFICATIONS.md.
set -eu
# Starting a display stream has coincided with system-wide mic silence.
# Require explicit screenshots at every app-side client construction site.
calls=$(grep -h 'NativeSessionClient.deviceHubLive(' Examples/CellUseDemo/*.swift)
test -n "$calls"
if echo "$calls" | grep -vF 'NativeSessionClient.deviceHubLive(probeScreenshots: true)'; then
    echo "Unexpected screen transport" >&2
    exit 1
fi
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
# Compile the production coordinator against a deterministic phone and tunnel.
sed -e '/^import DeviceHub/d' -e '/^import NetworkExtension/d' -e 's/UserDefaults.standard/MockDefaults.shared/g' Examples/CellUseDemo/GlideReconnect.swift > "$tmp/reconnect.swift"
sed -n -e '/^import Foundation/p' -e '/^@MainActor enum PhoneStartup/,$p' Examples/CellUseDemo/PhoneStartup.swift > "$tmp/startup.swift"
sed -n -e '/^@MainActor final class ShortcutHandoff {/,/^}/p' Examples/CellUseDemo/SkydiveSession.swift >> "$tmp/startup.swift"
cat > "$tmp/test.swift" <<'SWIFT'
import Foundation
struct GlideError: Error { init(_ message:String) {} }
enum SkydiveAttributes {
    enum Phase { case dataOff,localRetry,dataOn,checking,automaticRetry }
}
@MainActor final class PhonePath {
    var hasCellular:Bool? = true, hasWiFi:Bool? = false
    func waitForInternet() async throws { precondition(hasCellular == true) }
    func cancel() {}
}
@MainActor final class MockDefaults {
    static let shared = MockDefaults()
    var values = [String:Any]()
    func string(forKey key:String) -> String? { values[key] as? String }
    func set(_ value:Any,forKey key:String) { values[key] = value }
}
struct DeviceSummary {
    struct ID: Equatable { let rawValue:String }
    enum State { case reachable, unavailable }
    let id:ID
    var reachability:State = .reachable
}
struct Frame {
    struct Metadata {
        enum Orientation { case portrait, landscape }
        var receivedAt = Date()
        var orientation = Orientation.portrait
    }
    var metadata = Metadata()
}
@MainActor final class Tunnel {
    var calls = 0
    var restartCount = 0
    var shouldFail = false
    func restartExisting() async throws {
        try Task.checkCancellation()
        restartCount += 1
        if shouldFail { throw GlideReconnectError.tunnel }
        status = .connected
    }
    enum State { case connected, disconnected }
    var status = State.disconnected
    var existingOnly = false
    func connect(displayName:String,existingOnly:Bool) async throws {
        self.existingOnly = existingOnly
        calls += 1
    }
}
@MainActor final class ProbeModel {
    enum Failure { case needsPairing, corruptPairingRecord, peerAuthenticationFailed, developerModeDisabled,
        localNetworkDenied, deviceLocked, deviceBusy, developerImageUnavailable, developerImageIncompatible }
    var lastFailure:Failure?
    var stale = false
    var dropOnStart = false
    func routeEventSequence() async -> Int { starts }
    var refusedAttempts = 0
    func tunnelVerificationFailed(since sequence:Int) async -> Bool {
        starts > sequence && (stale || starts <= refusedAttempts)
    }
    func localServiceUnavailable(since sequence:Int) async -> Bool {
        min(starts,refusedAttempts) > sequence
    }
    func canStartSkydive(fromShortcut:Bool) -> Bool { hasSession && (fromShortcut || !backgrounded) }
    struct Agent { var active = false }
    var agentRun:Agent?
    var latestFrame:Frame?
    var hasSession = false, pairing = false, connecting = false, closing = false
    var initialized = false, backgrounded = false, canStart = true, discoveryActive = false
    var phoneReady:Bool { hasSession && latestFrame?.metadata.orientation == .portrait }
    let localConnection = Tunnel()
    var devices = [DeviceSummary(id:.init(rawValue:"one"))]
    var opened:String?
    var fail = false
    var stops = 0
    func stop() async { stops += 1; discoveryActive = false; hasSession = false; latestFrame = nil }
    func prepare() async { initialized = true }
    var starts = 0
    var receivedFrameCount = 0
    var recover = false
    func startDiscovery() {
        discoveryActive = true
        starts += 1
        if dropOnStart { localConnection.status = .disconnected }
        if recover && starts == 2 { devices[0].reachability = .reachable }
    }
    func connect(to device:DeviceSummary) {
        opened = device.id.rawValue
        if !fail { hasSession = true; latestFrame = Frame() }
    }
}
@main struct Test {
    @MainActor static func main() async throws {
        let model = ProbeModel()
        try await model.restorePhone()
        precondition(model.opened == "one" && model.readyToStream)
        try await model.restorePhone()
        precondition(model.localConnection.calls == 1)
        model.latestFrame = nil
        Task { @MainActor in model.latestFrame = Frame() }
        try await model.restorePhone()
        precondition(model.localConnection.calls == 1)
        model.latestFrame?.metadata.receivedAt = .distantPast
        model.devices.insert(.init(id:.init(rawValue:"two")),at:0)
        try await model.restorePhone()
        precondition(model.localConnection.calls == 2 && model.opened == "one")
        await model.stop()
        model.opened = nil
        model.devices.removeLast()
        do { try await model.restorePhone(); fatalError() } catch GlideReconnectError.choose {}
        precondition(model.opened == nil)
        MockDefaults.shared.values = [:]
        model.devices.append(.init(id:.init(rawValue:"three")))
        do { try await model.restorePhone(); fatalError() } catch GlideReconnectError.choose {}
        model.devices.removeLast()
        model.devices[0].reachability = .unavailable
        let task = Task { try await model.restorePhone() }
        try await Task.sleep(for:.milliseconds(70))
        task.cancel()
        do { try await task.value; fatalError() } catch is CancellationError {}
        precondition(model.opened == nil)
        model.devices[0].reachability = .reachable
        model.fail = true
        do { try await model.restorePhone(); fatalError() } catch GlideReconnectError.unavailable {}
        model.devices = []
        do { try await model.restorePhone(); fatalError() } catch GlideReconnectError.pairing {}
        let idle = ProbeModel()
        idle.initialized = true
        idle.discoveryActive = false
        try await idle.restorePhone()
        precondition(idle.stops == 0 && idle.readyToStream)
        await idle.stop()
        try await idle.restorePhone()
        precondition(idle.readyToStream && idle.opened == "one")
        let background = ProbeModel()
        background.backgrounded = true
        try await background.restorePhone(fromShortcut:true)
        precondition(background.localConnection.existingOnly && background.opened == "one")
        precondition(!background.readyToStream && background.readyForSkydive(fromShortcut:true))
        await background.stop()
        background.localConnection.status = .connected
        background.devices[0].reachability = .unavailable
        background.starts = 0
        background.recover = true
        try await background.restorePhone(fromShortcut:true)
        precondition(background.starts == 2 && background.localConnection.calls == 1)
        let dropped = ProbeModel()
        dropped.localConnection.status = .connected
        dropped.devices[0].reachability = .unavailable
        dropped.recover = true
        let retry = Task { try await dropped.restorePhone(fromShortcut:true) }
        while dropped.starts < 1 { await Task.yield() }
        dropped.localConnection.status = .disconnected
        try await retry.value
        precondition(dropped.localConnection.calls == 1 && dropped.localConnection.existingOnly && dropped.hasSession)
        precondition(background.startFailure(GlideReconnectError.localService).contains("cellular"))
        precondition(!background.startFailure(GlideReconnectError.discovery).contains("Wi-Fi"))
        background.lastFailure = .deviceLocked
        precondition(background.startFailure(GlideReconnectError.unavailable).contains("Unlock"))
        for shortcut in [true,false] {
            let wifi = ProbeModel()
            wifi.localConnection.status = .connected
            wifi.devices[0].reachability = .unavailable
            wifi.stale = true
            wifi.recover = true
            try await wifi.restorePhone(fromShortcut:shortcut,wifiAvailable:{ true })
            precondition(wifi.hasSession && wifi.opened == "one" && wifi.localConnection.restartCount == 1)
            try await wifi.restorePhone(fromShortcut:shortcut,wifiAvailable:{ true })
            precondition(wifi.localConnection.restartCount == 1 && wifi.starts == 2)
        }
        let healthy = ProbeModel()
        healthy.localConnection.status = .connected
        try await healthy.restorePhone(fromShortcut:true,cellularOnly:{ true })
        precondition(healthy.hasSession && healthy.localConnection.restartCount == 0)

        for shortcut in [true,false] {
            let mobile = ProbeModel()
            mobile.localConnection.status = .connected
            mobile.devices[0].reachability = .unavailable
            mobile.refusedAttempts = 1
            mobile.recover = true
            try await mobile.restorePhone(fromShortcut:shortcut,cellularOnly:{ true })
            precondition(mobile.hasSession && mobile.starts == 2 && mobile.localConnection.restartCount == 1)
        }
        for scenario in ["refusedAgain","oldRefusal","switchToWifi","failedRestart","wifi","invalidState"] {
            let mobile = ProbeModel()
            mobile.localConnection.status = .connected
            mobile.devices[0].reachability = .unavailable
            mobile.refusedAttempts = scenario == "oldRefusal" ? 1 : (scenario == "invalidState" ? 0 : 2)
            mobile.stale = true
            mobile.localConnection.shouldFail = scenario == "failedRestart"
            func onWifi() -> Bool {
                scenario == "wifi" || (scenario == "switchToWifi" && mobile.starts == 2)
            }
            do {
                try await mobile.restorePhone(fromShortcut:true,cellularOnly:{ !onWifi() },wifiAvailable:onWifi)
                fatalError("Expected recovery failure")
            } catch GlideReconnectError.localService {
                precondition(scenario == "refusedAgain")
            } catch GlideReconnectError.tunnel {
                precondition(scenario != "refusedAgain")
            }
            precondition(mobile.localConnection.restartCount == 1)
            precondition(mobile.starts == (scenario == "failedRestart" ? 1 : 2))
        }
        print("Cellular VPN-first, fresh refusal, failed restart, Wi-Fi handover and healthy path passed")
        // Run both real startup coordinators and the shortcut handoff together.
        let phone = ProbeModel()
        phone.localConnection.status = .connected
        phone.devices[0].reachability = .unavailable
        phone.refusedAttempts = 2
        let path = PhonePath()
        let flow = ShortcutHandoff()
        var steps = [SkydiveAttributes.Phase]()
        try await PhoneStartup.connect(phone,fromShortcut:true,path:path,automation:flow) { phase in
            steps.append(phase)
            precondition(phone.localConnection.restartCount == 1)
            Task { @MainActor in
                switch phase {
                case .automaticRetry:
                    precondition(phone.starts == 2 && flow.step == .needsOff)
                    path.hasCellular = false
                    phone.devices[0].reachability = .reachable
                    flow.step = .offline
                case .checking:
                    precondition(phone.hasSession && phone.starts == 3 && flow.step == .needsOn)
                    path.hasCellular = true
                    flow.step = .restored
                    while !Task.isCancelled && phone.receivedFrameCount < 10 {
                        try? await Task.sleep(for:.milliseconds(20))
                        phone.receivedFrameCount += 1
                    }
                default: fatalError("Unexpected manual prompt")
                }
            }
        }
        precondition(steps == [.automaticRetry,.checking] && phone.hasSession && path.hasCellular == true)
        print("VPN restart, fresh failure, data off, connected controls and data on passed")
        let repeated = ProbeModel()
        repeated.dropOnStart = true
        repeated.localConnection.status = .connected
        do { try await repeated.restorePhone(fromShortcut:true,wifiAvailable:{ true }); fatalError() }
        catch GlideReconnectError.tunnel {}
        precondition(repeated.localConnection.restartCount == 1 && repeated.starts == 2 && !repeated.hasSession)
        let failed = ProbeModel()
        failed.dropOnStart = true
        failed.localConnection.shouldFail = true
        failed.localConnection.status = .connected
        do { try await failed.restorePhone(fromShortcut:true,wifiAvailable:{ true }); fatalError() }
        catch GlideReconnectError.tunnel {}
        precondition(failed.localConnection.restartCount == 1 && failed.starts == 1 && !failed.hasSession)
        let cancelled = ProbeModel()
        cancelled.localConnection.status = .connected
        cancelled.devices[0].reachability = .unavailable
        cancelled.stale = true
        let start = Task { try await cancelled.restorePhone(fromShortcut:true,wifiAvailable:{ true }) }
        while cancelled.starts == 0 { await Task.yield() }
        start.cancel()
        do { try await start.value; fatalError() } catch is CancellationError {}
        precondition(cancelled.localConnection.restartCount == 0)
        precondition(dropped.localConnection.restartCount == 0 && background.localConnection.restartCount == 0)
        print("Wi-Fi VPN recovery, retry bound, restart failure, cancellation and healthy reuse passed")
        print("Background reconnect, warm VPN, discovery retry and failure reasons passed")
        print("Reconnect, cancellation and repeated screenshot sessions passed")
    }
}
SWIFT
swiftc -swift-version 6 "$tmp/reconnect.swift" "$tmp/startup.swift" "$tmp/test.swift" -o "$tmp/test"
"$tmp/test"
