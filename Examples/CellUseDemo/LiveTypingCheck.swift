#if DEBUG && LIVE_TYPING_TEST
import Foundation
import UIKit

// Opt-in developer build only. Existing on-device permissions and explicit
// launch arguments are required. No recording, transcript or remote trigger.
@MainActor enum LiveTypingCheck {
    static func run() async {
        let host = SkydiveSession.shared
        let file = URL.cachesDirectory.appending(path:"live-typing.json")
        func status(_ stage:String) {
            let live = host.live
            let value:[String:Any] = ["stage":stage, "inputs":live.inputs,
                "streaming":live.streaming, "outside":host.model.backgrounded,
                "failed":live.failedInputs, "replies":live.replies.entries.count]
            try? JSONSerialization.data(withJSONObject:value).write(to:file,
                options:[.atomic,.completeFileProtection])
        }
        status("preparing")
        try? await Task.sleep(for:.seconds(1))
        guard UIApplication.shared.applicationState == .active, !host.live.active else { return }
        do { try await host.startShortcut() }
        catch { status("failed"); return }
        defer { host.live.stop(); status("ended") }
        let deadline = ContinuousClock.now.advanced(by:.seconds(150))
        var outside = false
        while host.live.streaming && ContinuousClock.now < deadline && !Task.isCancelled {
            if host.model.backgrounded { outside = true }
            if outside && !host.model.backgrounded { return }
            status("running")
            try? await Task.sleep(for:.milliseconds(500))
        }
    }
}
#endif
