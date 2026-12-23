import AVFoundation
import Foundation
import Observation
import UIKit

// One handoff lives only for this launch. It must never resume a session
// after termination, dismissal, or a long interruption between actions.
@MainActor final class ShortcutHandoff {
    enum Step { case starting, needsOff, offline, needsOn, restored, ended }
    var step: Step = .starting
    var failure: Error?
    var awaitingWorkflow = false
    var stillCellularOnly: (@MainActor () -> Bool)?
    var deadline = ContinuousClock.now

    func pause(at boundary:Step) async throws {
        try Task.checkCancellation()
        deadline = .now.advanced(by:.seconds(8))
        step = boundary
        while step == boundary {
            guard ContinuousClock.now < deadline else {
                if awaitingWorkflow { throw GlideError("Open Shortcuts and run Start Voice Control once, then try again.") }
                throw GlideError(PhoneStartup.restoreMessage)
            }
            try await Task.sleep(for:.milliseconds(30))
        }
        try Task.checkCancellation()
    }

    func wait(while expected:Step) async throws {
        while step == expected { try await Task.sleep(for:.milliseconds(30)) }
        try Task.checkCancellation()
    }
}

// The app and the background shortcut must share the same phone, microphone,
// cancellation handle and Live Activity, even before a window exists.
@MainActor @Observable final class SkydiveSession {
    static let shared = SkydiveSession()
    let model = ProbeModel()
    let account = GlideAccount()
    let live = GlideLive()
    var reconnect: Task<Void,Never>?
    var checkingPhone = false
    var inSettings = false
    var inSetup = false
    var reviewingPermissions = false
    var usingSettingsTool = false

    // Read the persisted value at the point of use, including a cold intent launch.
    var canShare: Bool {
        SessionPermissions.current().canShare(consent:UserDefaults.standard.bool(forKey:SessionPermissions.consentKey))
    }
    var problem = ""
    private(set) var shortcutStarting = false

    private(set) var recovery: SkydiveAttributes.Phase?
    private var usedRecovery = false

    private var handoff: ShortcutHandoff?

    enum StartResult { case complete, needsCellularRetry }

    // The saved workflow already has the two Set Cellular Data actions. If
    // Siri chose our app directly, ask that workflow to resume at the retry
    // boundary only. A normal start never opens another app.
    func startFromSiri(openWorkflow: @MainActor (ShortcutHandoff) async throws -> Void) async throws {
        guard handoff == nil else { return }
        guard try await startAutomatic() == .needsCellularRetry,
              let flow = handoff, flow.step == .needsOff else { return }
        flow.awaitingWorkflow = true
        // Allow time for iOS to transition to Shortcuts before the first data action.
        flow.deadline = .now.advanced(by:.seconds(15))
        do {
            try Task.checkCancellation()
            try await openWorkflow(flow)
        } catch {
            if handoff === flow && flow.awaitingWorkflow {
                flow.awaitingWorkflow = false
                reconnect?.cancel()
            }
            throw error
        }
    }

    func canOpenRecoveryWorkflow(_ flow: ShortcutHandoff) -> Bool {
        guard handoff === flow, flow.awaitingWorkflow, flow.step == .needsOff else { return false }
        return ContinuousClock.now < flow.deadline && live.activity.isActive &&
            UIApplication.shared.isProtectedDataAvailable && account.signedIn && canShare &&
            flow.stillCellularOnly?() == true && reconnect?.isCancelled == false
    }

    func startAutomatic() async throws -> StartResult {
        try Task.checkCancellation()
        if let flow = handoff, flow.awaitingWorkflow, flow.step == .needsOff {
            guard canOpenRecoveryWorkflow(flow) else {
                reconnect?.cancel()
                throw GlideError("The connection changed. Try starting again.")
            }
            flow.awaitingWorkflow = false
            flow.deadline = .now.advanced(by:.seconds(8))
            return .needsCellularRetry
        }
        guard handoff == nil, !live.active, reconnect == nil, !shortcutStarting else { return .complete }
        let flow = ShortcutHandoff()
        handoff = flow
        let task = Task { @MainActor in
            defer { flow.step = .ended; handoff = nil }
            do { try await startShortcut(automation:flow) }
            catch { flow.failure = error }
        }
        do { try await flow.wait(while:.starting) }
        catch { task.cancel(); throw error }
        if let failure = flow.failure { throw failure }
        return flow.step == .needsOff ? .needsCellularRetry : .complete
    }

    // Always return to Shortcuts so its next action can restore cellular data.
    // Keep all permission prompts and error presentation outside this step.
    func retryAutomatic() async {
        guard let flow = handoff, !flow.awaitingWorkflow, flow.step == .needsOff else { return }
        guard ContinuousClock.now < flow.deadline, UIApplication.shared.isProtectedDataAvailable,
              live.activity.isActive, !Task.isCancelled else { reconnect?.cancel(); return }
        flow.step = .offline
        do { try await flow.wait(while:.offline) }
        catch { reconnect?.cancel() }
    }

    func finishAutomatic() async throws {
        try Task.checkCancellation()
        guard let flow = handoff, flow.step == .needsOn, ContinuousClock.now < flow.deadline,
              UIApplication.shared.isProtectedDataAvailable, live.activity.isActive else {
            throw GlideError("PocketGlide couldn’t reconnect. Check Cellular Data and retry.")
        }
        flow.step = .restored
        do { try await flow.wait(while:.restored) }
        catch { reconnect?.cancel(); throw error }
        if let failure = flow.failure { throw failure }
        guard live.streaming else { throw GlideError("PocketGlide startup was cancelled.") }
    }

    func preparePhone(fromShortcut:Bool, automation:ShortcutHandoff? = nil) async throws {
        usedRecovery = false
        defer { recovery = nil }
        do {
            try await PhoneStartup.connect(model,fromShortcut:fromShortcut,automation:automation) { phase in
                usedRecovery = true
                recovery = phase
                if fromShortcut { live.activity.update(phase) }
            }
        } catch {
            if Task.isCancelled && (recovery == .localRetry || recovery == .dataOn) {
                problem = PhoneStartup.restoreMessage
            }
            throw error
        }
    }

    func setBackground(_ background: Bool) {
        live.background(background)
        model.sceneChanged(isBackground:background,streamingAudio:live.streaming || shortcutStarting)
    }

    func startShortcut(automation:ShortcutHandoff? = nil) async throws {
        try Task.checkCancellation()
        guard handoff === automation, !live.active, reconnect == nil, !shortcutStarting else { return }
        guard !checkingPhone, !usingSettingsTool else {
            throw GlideError("Close the active phone or audio tool in PocketGlide, then try again.")
        }
        guard !inSetup, !model.pairing else {
            throw GlideError("Finish phone control setup and tap Done in PocketGlide.")
        }
        guard !account.busy else { throw GlideError("Finish signing in to PocketGlide.") }
        guard UIApplication.shared.isProtectedDataAvailable else { throw GlideError("Unlock your iPhone first.") }
        account.restoreIfNeeded()
        guard account.signedIn, UserDefaults.standard.bool(forKey:"glide.connectedOnce") else {
            throw GlideError("Open PocketGlide to sign in and set up phone control.")
        }
        guard canShare else {
            throw GlideError("Open PocketGlide and tap Set up permissions below Start session.")
        }
        // Exporting a shortcut leaves Settings or the completed checklist behind.
        // Close those idle sheets so Pause and Stop are available on return.
        inSettings = false
        reviewingPermissions = false
        problem = ""
        let tap = ProcessInfo.processInfo.systemUptime
        shortcutStarting = true
        defer { shortcutStarting = false; reconnect = nil }
        guard live.activity.start(.finding,onDismiss:{ [weak self] in
            self?.reconnect?.cancel()
            self?.live.stop()
        }) else {
            throw GlideError("Couldn’t show recording status. Check Live Activities in iPhone Settings for PocketGlide.")
        }
        // A cold background launch has no SwiftUI scene to report its phase.
        let visible = UIApplication.shared.connectedScenes.contains {
            $0.activationState == .foregroundActive || $0.activationState == .foregroundInactive
        }
        setBackground(!visible)
        let task = Task { @MainActor in
            let meter = Task { await account.usage() }
            do {
                try Task.checkCancellation()
                try await preparePhone(fromShortcut:true,automation:automation)
                try Task.checkCancellation()
                guard account.signedIn, UIApplication.shared.isProtectedDataAvailable,
                      canShare,
                      live.activity.isActive else { throw CancellationError() }
                live.activity.update(.connecting)
                live.start(model,account,meter:meter,tappedAt:tap,fromShortcut:true)
                // Keep the system intent alive until the audio session is running.
                while live.active && !live.streaming && !live.paused {
                    try await Task.sleep(for:.milliseconds(30))
                }
                try Task.checkCancellation()
                guard live.streaming else {
                    throw GlideError(live.message.isEmpty ? "Session stopped." : live.message)
                }
            } catch {
                meter.cancel()
                if !Task.isCancelled {
                    problem = (error as? GlideError)?.message ?? model.startFailure(error)
                }
                if live.active { live.stop() }
                else if !model.closing && (model.hasSession || model.connecting) { await model.stop() }
                live.activity.end()
            }
        }
        reconnect = task
        let timeout = Task {
            do { try await Task.sleep(for:.seconds(24)) } catch { return }
            if usedRecovery {
                do { try await Task.sleep(for:.seconds(30)) } catch { return }
            }
            guard !live.streaming, !task.isCancelled else { return }
            problem = "PocketGlide timed out. Check your connection and try again."
            task.cancel()
        }
        defer { timeout.cancel() }
        await withTaskCancellationHandler { await task.value } onCancel: { task.cancel() }
        if !problem.isEmpty { throw GlideError(problem) }
        try Task.checkCancellation()
    }
}
