#if DEBUG
import ActivityKit
import Foundation
import UIKit

// Explicit device test. Uses only fixed labels and counts ActivityKit state
// changes. No pairing, media capture, network session or user text.
@MainActor enum IslandReplyCheck {
    static func run() async {
        let app = UIApplication.shared
        let file = URL.cachesDirectory.appending(path:"island-check.json")
        var published = 0, alerts = 0, matched = 0, background = 0
        func report(_ status:String) {
            let stats:[String:Any] = ["status":status,"updates":published,"alerts":alerts,
                                      "matched":matched,"background":background]
            try? JSONSerialization.data(withJSONObject:stats).write(to:file,options:[.atomic,.completeFileProtection])
        }
        report("preparing")
        for _ in 0..<50 where app.applicationState != .active {
            try? await Task.sleep(for:.milliseconds(100))
        }
        // Override only the synthetic activity's reply gate. Neither the
        // user's default nor the live session's speech mode is modified.
        let activity = SessionActivity(voiceOnly:{ false })
        guard app.applicationState == .active, activity.start(.ready) else { report("unavailable"); return }
        let lease = app.beginBackgroundTask(withName:"PocketGlide Island test")
        defer {
            activity.end()
            if lease != .invalid { app.endBackgroundTask(lease) }
        }
        report("running")
        var history = ReplyHistory()
        func send(_ index:Int) {
            let label = index == 5 ? "Island test 4" : "Island test " + String(index)
            guard history.accept(.say(label),arrival:Double(index),textOnly:true) else { return }
            activity.update(.ready,reply:history.current,alert:true) { requested in
                published += 1
                if requested { alerts += 1 }
                if app.applicationState == .background { background += 1 }
            }
            _ = history.accept(.clear,arrival:Double(index),textOnly:true)
        }
        func check(_ index:Int) async -> Bool {
            for _ in 0..<40 {
                if let state = Activity<SkydiveAttributes>.activities.first(where:{ $0.content.state.replyNumber == index })?.content.state,
                   state.reply != nil, state.reply == history.current {
                    matched += 1
                    return true
                }
                try? await Task.sleep(for:.milliseconds(75))
            }
            return false
        }
        for i in 1...9 {
            send(i)
            guard await check(i) else { report("missed-\(i)"); return }
            report("running")
            try? await Task.sleep(for:.milliseconds(1400))
        }
        for i in 10...50 { send(i) }
        guard await check(50) else { report("missedBurst"); return }
        send(51)
        activity.update(.paused)
        try? await Task.sleep(for:.milliseconds(1500))
        let cleared = Activity<SkydiveAttributes>.activities.contains {
            $0.content.state.phase == .paused && $0.content.state.reply == nil
        }
        report(cleared && alerts == published ? "passed" : "checkPauseOrAlert")
    }
}
#endif
