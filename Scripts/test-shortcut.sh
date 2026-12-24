#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
# Run the actual shortcut and shared host without opening the mic or a network session.
sed -e '/^import UIKit/d' -e '/^import AVFoundation/d' -e 's/UserDefaults.standard/Defaults.shared/g' Examples/CellUseDemo/SkydiveSession.swift > "$tmp/Session.swift"
sed -n -e '/^import Foundation/p' -e '/^@MainActor enum PhoneStartup/,$p' Examples/CellUseDemo/PhoneStartup.swift > "$tmp/startup.swift"
# Exercise the same permission decisions as the home screen without triggering iOS prompts.
sed '/^struct ShortcutExport:/,$d; /^import /d' Examples/CellUseDemo/SessionPermissions.swift > "$tmp/Permissions.swift"
cat > "$tmp/test.swift" <<'SWIFT'
import Foundation
import AppIntents
struct ActivityAuthorizationInfo { var areActivitiesEnabled:Bool { true } }
func audioIntent<T: AudioRecordingIntent & AudioPlaybackIntent>(_ intent: T.Type) {}
struct GlideError: Error { let message:String; init(_ s:String) { message=s } }
@MainActor final class UIApplication {
    static let shared = UIApplication()
    enum State { case foregroundActive, foregroundInactive }
    struct Scene { var activationState:State }
    var connectedScenes = [Scene]()
    var isProtectedDataAvailable = true
}
@MainActor final class AVAudioApplication {
    static let shared = AVAudioApplication()
    enum recordPermission { case undetermined, denied, granted }
    var recordPermission: recordPermission = .granted
}
@MainActor final class Defaults {
    static let shared = Defaults()
    var consent = true
    func bool(forKey key:String) -> Bool {
        // Simulate upgrading with the old sharing approval still saved.
        key == "glide.connectedOnce" || key == "skydive.shareConsent.v2" ||
            (key == SessionPermissions.consentKey && consent)
    }
}
enum GlideReconnectError: Error { case localService }
enum SkydiveAttributes {
    enum Phase { case finding,connecting,dataOff,localRetry,dataOn,checking,automaticRetry }
}
@MainActor final class PhonePath {
    static weak var latest:PhonePath?
    static var wifi=false
    init() { Self.latest=self; hasWiFi=Self.wifi }
    var hasCellular:Bool? = true, hasWiFi:Bool? = false
    var cancelled=false
    var online=true
    func cancel() { cancelled=true }
    func waitForInternet() async throws {
        precondition(hasCellular == true || hasWiFi == true)
        if !online { throw GlideError("Offline") }
    }
}
@MainActor final class ProbeModel {
    enum State { case connected, disconnected }
    struct Tunnel { var status:State = .connected }
    var localConnection=Tunnel()
    var discoveryActive=false, refused=0, dropped=false
    var stale=false
    var receivedFrameCount:Int { if !stale { frames += 1 }; return frames }
    var frames=0
    func readyForSkydive(fromShortcut:Bool) -> Bool { hasSession }
    var pairing=false, closing=false, hasSession=false, connecting=false, backgrounded=false
    var delay=false, fails=false
    var connections=0
    func sceneChanged(isBackground:Bool,streamingAudio:Bool) { backgrounded=isBackground }
    func restorePhone(fromShortcut:Bool, cellularOnly:()->Bool = { false }, wifiAvailable:()->Bool = { false }) async throws {
        connections += 1
        if refused > 0 { refused -= 1; throw GlideReconnectError.localService }
        if dropped { localConnection.status = .disconnected }
        if delay { try await Task.sleep(for:.seconds(14)) }
        if fails { throw CancellationError() }
        hasSession=true
    }
    func startFailure(_ error:Error) -> String { "Phone unavailable" }
    func stop() async { hasSession=false }
}
@MainActor final class GlideAccount {
    var busy=false, signedIn=true
    func restoreIfNeeded() {}
    func usage() async -> Int { 1 }
}
@MainActor final class Activity {
    var isActive=false, allowed=true
    var dismiss:(@MainActor () -> Void)?
    typealias Phase = SkydiveAttributes.Phase
    var phases = [Phase]()
    func start(_ phase:Phase,onDismiss:@escaping @MainActor () -> Void) -> Bool {
        dismiss=onDismiss
        phases=[phase]
        isActive=allowed
        return allowed
    }
    func update(_ phase:Phase) { phases.append(phase) }
    func end() { isActive=false }
}
@MainActor final class GlideLive {
    var active=false, streaming=false, paused=false
    var message=""
    let activity = Activity()
    func background(_ value:Bool) {}
    func start(_ model:ProbeModel,_ account:GlideAccount,meter:Task<Int,Never>,tappedAt:Double,fromShortcut:Bool) {
        precondition(activity.isActive && fromShortcut && model.hasSession)
        active=true
        streaming=true
    }
    func stop() { active=false; streaming=false; activity.end() }
}
@main struct Check {
    @MainActor static func main() async throws {
        audioIntent(StartSkydiveByVoiceIntent.self)
        audioIntent(StartSkydiveIntent.self)
        audioIntent(StartAutomaticSkydiveIntent.self)
        audioIntent(FinishAutomaticSkydiveIntent.self)
        let s = SkydiveSession.shared
        func denied() async {
            do { try await s.startShortcut(); fatalError("Unexpected start") } catch {}
            precondition(s.reconnect == nil && !s.live.active && !s.live.activity.isActive)
        }
        let pending = SessionPermissions(microphone:.undetermined,liveActivities:true)
        let micBlocked = SessionPermissions(microphone:.denied,liveActivities:true)
        let islandBlocked = SessionPermissions(microphone:.granted,liveActivities:false)
        for consent in [false,true] {
            precondition(pending.next(consent:consent) == .microphone)
            precondition(micBlocked.next(consent:consent) == .settings)
            precondition(islandBlocked.next(consent:consent) == (consent ? .settings : .sharing))
            precondition(islandBlocked.canShare(consent:consent) == consent)
            precondition(!micBlocked.canShare(consent:consent) && !pending.canShare(consent:consent))
        }
        Defaults.shared.consent=false
        precondition(SessionPermissions.current().next(consent:false) == .sharing)
        s.reviewingPermissions=true
        precondition(!s.canShare)
        await denied()
        precondition(s.reviewingPermissions)
        s.reviewingPermissions=false
        Defaults.shared.consent=true
        precondition(SessionPermissions.current().next(consent:true) == .ready)
        precondition(s.canShare)
        s.inSettings=true
        s.usingSettingsTool=true
        await denied()
        s.usingSettingsTool=false
        s.checkingPhone=true
        await denied()
        s.checkingPhone=false
        s.inSettings=false
        s.model.pairing=true
        await denied()
        s.model.pairing=false
        s.account.busy=true
        await denied()
        s.account.busy=false
        s.inSetup=true
        await denied()
        s.inSetup=false
        AVAudioApplication.shared.recordPermission = .undetermined
        await denied()
        AVAudioApplication.shared.recordPermission = .granted
        print("Permission setup, denied access, consent, dismissal and settings recovery passed")
        UIApplication.shared.isProtectedDataAvailable=false
        await denied()
        UIApplication.shared.isProtectedDataAvailable=true
        s.account.signedIn=false
        await denied()
        s.account.signedIn=true
        AVAudioApplication.shared.recordPermission = .denied
        await denied()
        AVAudioApplication.shared.recordPermission = .granted
        s.live.activity.allowed=false
        await denied()
        s.live.activity.allowed=true
        precondition(s.model.connections == 0)
        _ = try await StartSkydiveIntent().perform()
        precondition(s.model.backgrounded && s.live.streaming && s.live.activity.phases == [.finding,.connecting])
        try await s.startShortcut()
        precondition(s.model.connections == 1)
        s.live.activity.dismiss?()
        precondition(!s.live.active)
        s.model.fails=true
        await denied()
        precondition(s.problem == "Phone unavailable")
        s.model.fails=false
        s.model.delay=true
        let task = Task { try await s.startShortcut() }
        while !s.shortcutStarting { await Task.yield() }
        task.cancel()
        do { try await task.value; fatalError() } catch is CancellationError {}
        precondition(!s.live.active && !s.live.activity.isActive && s.reconnect == nil)
        s.model.delay=false
        PhonePath.wifi=true
        func automaticOutput() async throws -> String? {
            let result = try await StartAutomaticSkydiveIntent().perform()
            return result.value ?? nil
        }
        // Exporting a shortcut leaves one of these sheets open in the background.
        s.inSettings=true
        let started = try await automaticOutput()
        precondition(started == nil && s.live.streaming && !s.inSettings)
        s.live.stop()
        s.reviewingPermissions=true
        let fromChecklist = try await automaticOutput()
        precondition(fromChecklist == nil && s.live.streaming && !s.reviewingPermissions)
        print("Automatic start after shortcut export from Settings and completed checklist passed")
        let repeated = try await automaticOutput()
        precondition(repeated == nil)
        s.live.stop()
        s.model.refused=1
        do { _ = try await s.startAutomatic(); fatalError() } catch {}
        PhonePath.wifi=false
        _ = try await StartSkydiveByVoiceIntent().perform()
        precondition(s.live.streaming)
        s.live.stop()
        for scenario in ["retry","wifi","denied","locked","cancel"] {
            s.model.hasSession=false
            s.model.refused=1
            let before = s.model.connections
            var opens=0
            do {
                try await s.startFromSiri { flow in
                    precondition(s.canOpenRecoveryWorkflow(flow))
                    precondition(!s.canOpenRecoveryWorkflow(ShortcutHandoff()))
                    opens += 1
                    try await s.startFromSiri { _ in fatalError("Opened a second copy") }
                    if scenario == "cancel" { throw CancellationError() }
                }
                if scenario == "wifi" { PhonePath.latest?.hasWiFi=true }
                if scenario == "denied" { Defaults.shared.consent=false }
                if scenario == "locked" { UIApplication.shared.isProtectedDataAvailable=false }
                let response = try await automaticOutput()
                precondition(scenario == "retry" && response == "Retry")
                precondition(s.model.connections == before + 1)
                let duplicate = try await automaticOutput()
                precondition(duplicate == nil)
                PhonePath.latest?.hasCellular=false
                _ = await RetrySkydiveControlsIntent().perform()
                PhonePath.latest?.hasCellular=true
                _ = try await FinishAutomaticSkydiveIntent().perform()
                precondition(s.live.streaming)
                s.live.stop()
            } catch {
                precondition(scenario != "retry" && !s.live.active)
            }
            Defaults.shared.consent=true
            UIApplication.shared.isProtectedDataAvailable=true
            while s.shortcutStarting { await Task.yield() }
            precondition(opens == 1 && !s.live.activity.isActive)
        }
        print("Siri background start, one cellular handoff, Wi-Fi change, permission loss, lock and cancellation passed")
        for test in ["success","failed","cancelled","revoked","locked","early","expired"] {
            s.model.hasSession=false
            s.model.refused = test == "failed" ? 2 : 1
            let result = try await automaticOutput()
            precondition(result == "Retry" && !s.live.active && s.shortcutStarting)
            let duplicate = try await automaticOutput()
            precondition(duplicate == nil)
            if test == "early" {
                do { try await s.finishAutomatic(); fatalError() } catch {}
                precondition(!s.live.active)
                s.live.activity.dismiss?()
            }
            if test == "expired" { try await Task.sleep(for:.seconds(8.2)) }
            PhonePath.latest?.hasCellular=false
            if test == "locked" { UIApplication.shared.isProtectedDataAvailable=false }
            _ = await RetrySkydiveControlsIntent().perform()
            UIApplication.shared.isProtectedDataAvailable=true
            precondition(!s.live.active)
            PhonePath.latest?.hasCellular=true
            if test == "cancelled" { s.live.activity.dismiss?() }
            if test == "revoked" { Defaults.shared.consent=false }
            do {
                _ = try await FinishAutomaticSkydiveIntent().perform()
                precondition(test == "success" && s.live.streaming)
                s.live.stop()
            } catch {
                precondition(test != "success" && !s.live.active)
            }
            Defaults.shared.consent=true
            while s.shortcutStarting { await Task.yield() }
            precondition(!s.live.activity.isActive && s.reconnect == nil)
            await s.retryAutomatic()
            do { try await s.finishAutomatic(); fatalError() } catch {}
        }
        print("No output on startup or duplicate presses, Wi-Fi bypass, offline errors, expiry, lock, dismissal and consent checks passed")
        for shortcut in [false,true] {
            let model = ProbeModel()
            model.refused=1
            let path = PhonePath()
            var steps = [SkydiveAttributes.Phase]()
            try await PhoneStartup.connect(model,fromShortcut:shortcut,path:path) { phase in
                steps.append(phase)
                if phase == .dataOff { path.hasCellular=false }
                if phase == .dataOn { precondition(model.hasSession); path.hasCellular=true }
            }
            precondition(steps == [.dataOff,.localRetry,.dataOn,.checking])
            precondition(path.cancelled && model.connections == 2 && model.hasSession)
        }
        for test in ["wifi","unknown","wifiJoined","lost","failed","offline","cancel","stale","slow"] {
            let model = ProbeModel()
            let path = PhonePath()
            model.refused = test == "failed" ? 2 : 1
            model.dropped = test == "lost"
            model.stale = test == "stale"
            model.delay = test == "slow"
            path.online = test != "offline"
            if test == "wifi" { path.hasWiFi=true }
            if test == "unknown" { path.hasWiFi=nil }
            var steps = [SkydiveAttributes.Phase]()
            let attempt = Task {
                try await PhoneStartup.connect(model,fromShortcut:true,path:path) { phase in
                    steps.append(phase)
                    if phase == .dataOff {
                        if test == "wifiJoined" { path.hasWiFi=true }
                        else { path.hasCellular=false }
                    }
                    if phase == .dataOn && test != "cancel" { path.hasCellular=true }
                }
            }
            if test == "cancel" {
                while steps.last != .dataOn { await Task.yield() }
                attempt.cancel()
            }
            do {
                try await attempt.value
                precondition(test == "wifiJoined" && model.hasSession && !steps.contains(.dataOn))
            } catch GlideReconnectError.localService {
                precondition(["wifi","unknown"].contains(test) && steps.isEmpty)
            } catch is CancellationError {
                precondition(test == "cancel" && !model.hasSession)
            } catch let error as GlideError {
                precondition(["lost","failed","offline","stale","slow"].contains(test) && !model.hasSession)
                if test == "failed" || test == "slow" { precondition(error.message == PhoneStartup.restoreMessage) }
            }
            precondition(path.cancelled)
        }
        print("Cellular handoff, Wi-Fi, unknown route, service failure, lost link, TLS failure and cancellation passed")
        print("Background intent, permission gates, cold start, progress, repeat, dismissal, failure and cancellation passed")
    }
}
SWIFT
swiftc -swift-version 6 -parse-as-library Examples/CellUseDemo/StartSkydiveIntent.swift "$tmp/Permissions.swift" "$tmp/Session.swift" "$tmp/startup.swift" "$tmp/test.swift" -o "$tmp/check"
"$tmp/check"

# Generate the actual workflow with a dummy identity. Never sign it or change network settings.
mkdir -p "$tmp/Scripts" "$tmp/Config/Shortcuts"
cp Scripts/make-skydive-shortcut.py "$tmp/Scripts/"
printf 'PROBE_BUNDLE_ID = test.glide\nPROBE_TEAM = EXAMPLE\n' > "$tmp/Config/Local.xcconfig"
python3 - "$tmp" <<'PY'
import plistlib
import runpy
import sys
from pathlib import Path
from unittest.mock import patch

root = Path(sys.argv[1])
with patch("subprocess.run") as sign:
    runpy.run_path(str(root / "Scripts/make-skydive-shortcut.py"))
args = sign.call_args.args[0]
workflow = plistlib.loads(Path(args[args.index("--input") + 1]).read_bytes())
name = workflow["WFWorkflowName"]
assert name == "Start Voice Control"
assert Path(args[args.index("--output") + 1]).name == name + ".shortcut"
demo = Path("Examples/CellUseDemo")
assert f'forResource:"{name}"' in (demo / "GlideHome.swift").read_text()
export = (demo / "SessionPermissions.swift").read_text()
assert f'forResource:"{name}"' in export and f'Add “{name}”' in export
assert f'Hey Siri, {name[0].lower()}{name[1:]}' in export
assert "shortcuts://open-shortcut?name=Start%20Voice%20Control" in export
assert "run-shortcut" not in export
assert "scene.open(copy" in export and "ShareLink(item:file)" in export
assert name + ".shortcut" in Path("project.yml").read_text()
assert plistlib.loads(Path("Config/Info.plist").read_bytes())["CFBundleDisplayName"] == "PocketGlide"
intent = (demo / "StartSkydiveIntent.swift").read_text()
assert f'"{name}"' not in intent
strings = (demo / "en.lproj/AppShortcuts.strings").read_text()
for source, token in [(intent, r"\(.applicationName)"), (strings, "${applicationName}")]:
    assert f'"Start {token}"' in source
    assert f'"Start {token} manually"' in source
    assert f'"Start Skydive in {token}"' in source

aliases = plistlib.loads(Path("Config/Info.plist").read_bytes())["INAlternativeAppNames"]
assert {"Skydive","Sky Dive"} <= {alias["INAlternativeAppName"] for alias in aliases}
assert "StartSkydiveByVoiceIntent()" in intent and "shortcuts://run-shortcut?name=Start%20Voice%20Control" in intent
actions = workflow["WFWorkflowActions"]
for idx in [0, 3, 5]:
    desc = actions[idx]["WFWorkflowActionParameters"]["AppIntentDescriptor"]
    assert desc["Name"] == "PocketGlide" and desc["BundleIdentifier"] == "test.glide"
condition = "is.workflow.actions.conditional"
data = "is.workflow.actions.cellulardata.set"
assert [a["WFWorkflowActionIdentifier"] for a in actions] == [
    "test.glide.StartAutomaticSkydiveIntent", condition, data,
    "test.glide.RetrySkydiveControlsIntent", data,
    "test.glide.FinishAutomaticSkydiveIntent", condition, "is.workflow.actions.nothing"
]
start, check, off, _, on, _, end, _ = [a["WFWorkflowActionParameters"] for a in actions]
assert check["WFInput"]["Variable"]["Value"]["OutputUUID"] == start["UUID"]
assert check["WFCondition"] == 4 and check["WFConditionalActionString"] == "Retry"
assert check["GroupingIdentifier"] == end["GroupingIdentifier"]
assert check["WFControlFlowMode"] == 0 and end["WFControlFlowMode"] == 2
assert off["OnValue"] is False and on["OnValue"] is True
print("Shared Siri name, conditional cellular recovery and silent output passed")
PY
