// Modified by ohadza1 for PocketGlide from JuanQuenga/skydive-ios (1f6c41b). See MODIFICATIONS.md.
@preconcurrency import ActivityKit
import Foundation

@MainActor final class SessionActivity {
    // Only expand text replies if the silent alert sound is bundled.
    private static func replyAlert(_ number: Int) -> AlertConfiguration? {
        guard let file = Bundle.main.url(forResource:"SilentReply",withExtension:"wav") else { return nil }
        return AlertConfiguration(title:"PocketGlide",body:"Reply \(number)",sound:.named(file.lastPathComponent))
    }

    private struct Update {
        let state: SkydiveAttributes.ContentState
        let alert: Bool
        let published: ((Bool) -> Void)?
    }
    private var queued: Update?
    private var latest: SkydiveAttributes.ContentState?
    private var verification: Task<Void,Never>?
    private var lastRepair: Int?
    var onVerification: ((Bool,Bool) -> Void)?
    #if DEBUG
    var simulateLostUpdate = false
    #endif
    private var replyNumber = 0
    private var nextAlert = ContinuousClock.now
    private var delay: Task<Void,Never>?

    private let voiceOnly: @MainActor () -> Bool
    init(voiceOnly: @escaping @MainActor () -> Bool = { ReplySpeech.enabled }) {
        self.voiceOnly = voiceOnly
    }

    private var current: Activity<SkydiveAttributes>?
    private var watcher: Task<Void,Never>?
    var isActive: Bool { current?.activityState == .active }
    private var pending: Task<Void,Never>?

    static func clearPreviousSessions() {
        for activity in Activity<SkydiveAttributes>.activities {
            Task { await activity.end(nil,dismissalPolicy:.immediate) }
        }
    }

    @discardableResult
    func start(_ phase:SkydiveAttributes.Phase = .ready,
               onDismiss:(@MainActor () -> Void)? = nil) -> Bool {
        guard current == nil else { return isActive }
        guard ActivityAuthorizationInfo().areActivitiesEnabled,
              let activity = try? Activity.request(attributes:SkydiveAttributes(),
                  content:ActivityContent(state:.init(phase:phase),staleDate:nil),pushType:nil) else { return false }
        current = activity
        if let onDismiss {
            watcher = Task { [weak self] in
                for await state in activity.activityStateUpdates {
                    guard !Task.isCancelled, self?.current?.id == activity.id else { return }
                    if state == .ended || state == .dismissed {
                        onDismiss()
                        return
                    }
                }
            }
        }
        return true
    }

    func update(_ phase:SkydiveAttributes.Phase,reply:String? = nil,alert:Bool = false,
                published:((Bool) -> Void)? = nil) {
        guard let current else { return }
        var state = SkydiveAttributes.ContentState(phase:phase,reply:reply)
        if reply != nil {
            replyNumber += 1
            state.replyNumber = replyNumber
        }
        verification?.cancel()
        latest = reply == nil ? nil : state
        // One update in flight, one newest value waiting. A burst of drawing
        // commands must not leave a backlog of old alerts after the next turn.
        queued = Update(state:state,alert:alert && reply != nil,published:published)
        if !alert || reply == nil { delay?.cancel() }
        guard pending == nil else { return }
        pending = Task { [weak self] in
            guard let self else { return }
            defer {
                if self.current === current { pending = nil; delay = nil }
            }
            while !Task.isCancelled, self.current === current, queued != nil {
                if queued?.alert == true && ContinuousClock.now < nextAlert {
                    let deadline = nextAlert
                    let wait = Task<Void,Never> { try? await Task.sleep(until:deadline,clock:.continuous) }
                    delay = wait
                    await wait.value
                    guard !Task.isCancelled, self.current === current else { return }
                    delay = nil
                }
                guard let item = queued else { return }
                queued = nil
                let hasReply = item.state.reply != nil
                guard !hasReply || !voiceOnly() else { continue }
                let notification = item.alert ? Self.replyAlert(item.state.replyNumber ?? 0) : nil
                let content = ActivityContent(state:item.state,staleDate:nil,relevanceScore:hasReply ? 100 : 0)
                // The local history can be correct even if the system keeps
                // an older Live Activity. Verify independently of the sender.
                if hasReply { verifyLatest() }
                #if DEBUG
                if hasReply && simulateLostUpdate { simulateLostUpdate = false }
                else { await current.update(content,alertConfiguration:notification) }
                #else
                await current.update(content,alertConfiguration:notification)
                #endif
                guard !Task.isCancelled, self.current === current else { return }
                if notification != nil { nextAlert = .now.advanced(by:.milliseconds(1250)) }
                item.published?(notification != nil)
            }
        }
    }

    // Recheck once after a control stall or a transition out of the app.
    // A readback confirms ActivityKit state, not whether iOS expanded it.
    func verifyLatest(afterStall:Bool = false) {
        guard let current, let expected = latest, let number = expected.replyNumber,
              !voiceOnly(), isActive else { return }
        if afterStall && (queued != nil || verification != nil) { return }
        verification?.cancel()
        verification = Task { [weak self] in
            do { try await Task.sleep(for:.milliseconds(700)) } catch { return }
            guard let self, !Task.isCancelled, self.current === current,
                  latest == expected, !voiceOnly(), isActive else { return }
            defer { if !Task.isCancelled { verification = nil } }
            func matches() -> Bool {
                Activity<SkydiveAttributes>.activities.first { $0.id == current.id }?.content.state == expected
            }
            if matches() {
                if !afterStall { onVerification?(true,false) }
                return
            }
            guard lastRepair != number else { return }
            lastRepair = number
            // One quiet resend for a genuine mismatch. Never replay an
            // expansion or revive a dismissed, paused or voice-only session.
            await current.update(ActivityContent(state:expected,staleDate:nil,relevanceScore:100))
            do { try await Task.sleep(for:.milliseconds(450)) } catch { return }
            guard !Task.isCancelled, self.current === current, latest == expected,
                  !voiceOnly(), isActive else { return }
            onVerification?(matches(),true)
        }
    }

    func end() {
        guard let current else { return }
        watcher?.cancel(); watcher = nil
        self.current = nil
        queued = nil
        latest = nil
        verification?.cancel(); verification = nil
        lastRepair = nil
        onVerification = nil
        delay?.cancel(); delay = nil
        pending?.cancel(); pending = nil
        nextAlert = .now
        replyNumber = 0
        Task { await current.end(nil,dismissalPolicy:.immediate) }
    }
}
