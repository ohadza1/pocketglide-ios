// Modified by ohadza1 for PocketGlide from JuanQuenga/skydive-ios (1f6c41b). See MODIFICATIONS.md.
import ActivityKit

struct SkydiveAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        let phase: Phase
        var reply: String?
        var replyNumber: Int?
    }
    enum Phase: String, Codable, Hashable {
        case finding, connecting, ready, sharing, paused
        case dataOff, localRetry, dataOn, checking, automaticRetry

        var detail: String? {
            switch self {
            case .automaticRetry: "Shortcuts is reconnecting. If interrupted, turn Cellular Data back on."
            case .dataOff: "This interrupts Personal Hotspot. In Control Center, turn data off, then close it. Restore data within 15 seconds."
            case .localRetry: "Hold your iPhone upright. Turn data back on when prompted or after 15 seconds."
            case .dataOn: "Controls connected. Turn Cellular Data back on in Control Center, then close it."
            case .checking: "Keep Cellular Data on while PocketGlide checks the connection."
            default: nil
            }
        }

        var title: String {
            switch self {
            case .automaticRetry: "Reconnecting on cellular…"
            case .dataOff: "Turn Cellular Data off"
            case .localRetry: "Retrying iPhone controls…"
            case .dataOn: "Turn Cellular Data on"
            case .checking: "Checking connection…"
            case .finding: "Finding your iPhone…"
            case .connecting: "Connecting to PocketGlide…"
            case .ready: "Ready to share"
            case .sharing: "Sharing screen and microphone"
            case .paused: "Sharing paused"
            }
        }
    }
}
