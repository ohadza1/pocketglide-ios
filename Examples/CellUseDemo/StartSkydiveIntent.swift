import AppIntents
import Foundation


struct StartSkydiveIntent: AudioRecordingIntent, AudioPlaybackIntent, LiveActivityIntent {
    static let title: LocalizedStringResource = "Start PocketGlide"
    static let description = IntentDescription("Start sharing your current screen and microphone with OpenAI without opening PocketGlide.")
    static let supportedModes: IntentModes = .background
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresLocalDeviceAuthentication

    @MainActor
    func perform() async throws -> some IntentResult {
        try Task.checkCancellation()
        try await SkydiveSession.shared.startShortcut()
        return .result()
    }
}

// These three actions form one user-installed shortcut. Keep the original
// standalone action for Siri and users who prefer manual cellular recovery.
struct StartAutomaticSkydiveIntent: AudioRecordingIntent, AudioPlaybackIntent, LiveActivityIntent {
    static let title: LocalizedStringResource = "Start PocketGlide Automatically"
    static let description = IntentDescription("Start screen and microphone sharing with OpenAI. Returns Retry only when the cellular shortcut needs to reconnect.")
    static let supportedModes: IntentModes = .background
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresLocalDeviceAuthentication

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String?> {
        let result = try await SkydiveSession.shared.startAutomatic()
        // Keep the existing shortcut's If condition compatible. A successful
        // start must return zero items, even on a repeated Action Button press.
        let retry: String? = result == .needsCellularRetry ? "Retry" : nil
        return .result(value:retry)
    }
}

struct RetrySkydiveControlsIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Retry PocketGlide Controls"
    static let description = IntentDescription("Reconnect local controls for a pending PocketGlide shortcut. Always follow with Set Cellular Data On.")
    static let supportedModes: IntentModes = .background

    @MainActor
    func perform() async -> some IntentResult {
        await SkydiveSession.shared.retryAutomatic()
        return .result()
    }
}

struct FinishAutomaticSkydiveIntent: AudioRecordingIntent, AudioPlaybackIntent, LiveActivityIntent {
    static let title: LocalizedStringResource = "Finish PocketGlide Startup"
    static let description = IntentDescription("Finish a pending PocketGlide start after Shortcuts restores cellular data.")
    static let supportedModes: IntentModes = .background
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresLocalDeviceAuthentication

    @MainActor
    func perform() async throws -> some IntentResult {
        try await SkydiveSession.shared.finishAutomatic()
        return .result()
    }
}

struct SkydiveShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: StartSkydiveIntent(),
            phrases: [
                "Start \(.applicationName)",
                "Start a \(.applicationName) session",
                "Start a session in \(.applicationName)",
                "Start listening with \(.applicationName)"
            ],
            shortTitle: "Start PocketGlide",
            systemImageName: "waveform"
        )
    }
}
