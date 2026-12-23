// Modified by ohadza1 for PocketGlide from JuanQuenga/skydive-ios (1f6c41b). See MODIFICATIONS.md.
import PhoneProbeCore
import SwiftUI
import UIKit

@main
struct PhoneProbeApp: App {
    init() {
        SessionActivity.clearPreviousSessions()
        ContinuedWork.shared.prepareConfiguration()
        #if DEBUG
        if CommandLine.arguments.contains("--check-island-replies") {
            Task { await IslandReplyCheck.run() }
        } else if CommandLine.arguments.contains("--check-skydive-route") {
            Task { await SkydiveRouteCheck.run() }
        }
        #endif
    }
    var body: some Scene {
        WindowGroup { GlideHome() }
    }
}
