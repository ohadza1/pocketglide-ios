// Modified by ohadza1 for PocketGlide from JuanQuenga/skydive-ios (1f6c41b). See MODIFICATIONS.md.
import AppIntents
import PhoneProbeCore
import SwiftUI
import UIKit

@main
struct PhoneProbeApp: App {
    init() {
        SkydiveShortcuts.updateAppShortcutParameters()
        SessionActivity.clearPreviousSessions()
        ContinuedWork.shared.prepareConfiguration()
        #if DEBUG && LIVE_TYPING_TEST
        if CommandLine.arguments.contains("--live-typing") {
            Task { await LiveTypingCheck.run() }
        }
        #endif
        #if DEBUG
        if CommandLine.arguments.contains("--check-island-replies") {
            Task { await IslandReplyCheck.run() }
        } else if CommandLine.arguments.contains("--check-skydive-route") {
            Task { await SkydiveRouteCheck.run() }
        }
        #endif
    }
    var body: some Scene {
        WindowGroup {
            #if DEBUG
            if CommandLine.arguments.contains("--check-keyboard82") {
                KeyboardCheck()
            } else { GlideHome() }
            #else
            GlideHome()
            #endif
        }
    }
}
