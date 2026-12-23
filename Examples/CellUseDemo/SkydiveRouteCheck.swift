#if DEBUG
import Foundation
import Network
import UIKit
import NetworkExtension

// Developer-only, explicitly launched local check. No live account, agent,
// input commands, recording or image export. Only non-identifying status flags.
@MainActor enum SkydiveRouteCheck {
    static func run() async {
        let app = UIApplication.shared
        let lease = app.beginBackgroundTask(withName:"PocketGlide connection test")
        defer { if lease != .invalid { app.endBackgroundTask(lease) } }
        let model = ProbeModel()
        let background = app.applicationState == .background
        model.sceneChanged(isBackground:background, streamingAudio:true)
        let path = NWConnection(host:"chatgpt.com",port:443,using:.tls)
        path.start(queue:.main)
        defer { path.cancel() }
        let start = ContinuousClock.now
        let file = URL.cachesDirectory.appending(path:"skydive-route-check.json")
        let interfaces = PhonePath()
        var steps = [String]()
        var dropped = false
        func report(_ outcome:String) {
            let info:[String:Any] = [
                "stage":outcome, "background":background, "steps":steps,
                "mobilePath":interfaces.hasCellular == true, "wifiPath":interfaces.hasWiFi == true,
                "cellular":path.currentPath?.usesInterfaceType(.cellular) == true,
                "wifi":path.currentPath?.usesInterfaceType(.wifi) == true,
                "tls":path.state == .ready,
                "vpn":model.localConnection.status == .connected,
                "vpnRestarts":model.localConnection.restartCount, "testDrop":dropped,
                "vpnStatus":model.localConnection.status.rawValue,
                "discoveries":model.discoveryStarts, "updates":model.discoverySnapshots,
                "paired":!model.devices.isEmpty,"verified":model.routeSnapshot.verificationSuccesses,
                "attempts":model.routeSnapshot.verificationAttempts,
                "events":model.routeSnapshot.events.map { [$0.operation,$0.outcome,$0.stage ?? "-", $0.code ?? "-"] },
                "vpnRoute":model.routeSnapshot.path.rawValue,
                "frames":model.receivedFrameCount,"input":model.inputReady,
                "time":String(describing:start.duration(to:.now))
            ]
            try? JSONSerialization.data(withJSONObject:info).write(to:file,options:[.atomic,.completeFileProtection])
        }
        report("begin")
        let check = Task {
            try await PhoneStartup.connect(model,fromShortcut:true,path:interfaces) { phase in
                steps.append(phase.rawValue)
                report("begin")
            }
        }
        // Opt-in hardware regression test. Drop only this test's own
        // tunnel once, during discovery on either network, before a session exists.
        let drop = Task {
            guard CommandLine.arguments.contains("--test-skydive-vpn-drop") else { return }
            while !Task.isCancelled && !model.connecting && !model.hasSession {
                if interfaces.hasWiFi == true || interfaces.hasCellular == true,
                   model.discoveryActive, model.localConnection.status == .connected {
                    dropped = true
                    model.localConnection.disconnect()
                    return
                }
                do { try await Task.sleep(for:.milliseconds(10)) } catch { return }
            }
        }
        let timeout = Task {
            do { try await Task.sleep(for:.seconds(26)) } catch { return }
            check.cancel()
        }
        var result = "ready"
        do { try await check.value }
        catch let error as GlideReconnectError { result = String(describing:error) }
        catch is GlideError { result = steps.last ?? "failed" }
        catch { result = "interrupted" }
        drop.cancel()
        timeout.cancel()
        await model.refreshRouteDiagnostics()
        report(result)
        if !model.closing { await model.stop() }
    }
}
#endif
