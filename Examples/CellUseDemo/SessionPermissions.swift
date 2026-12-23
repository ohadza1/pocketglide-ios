import ActivityKit
import AVFoundation
import SwiftUI

// Read iOS permissions again on return from Settings. Only sharing consent is
// owned by PocketGlide. Granting microphone access alone cannot grant consent.
struct SessionPermissions {
    static let consentKey = "skydive.shareConsent.v2"

    enum Step { case microphone, settings, sharing, ready }
    let microphone: AVAudioApplication.recordPermission
    let liveActivities: Bool

    @MainActor static func current() -> Self {
        Self(microphone:AVAudioApplication.shared.recordPermission,
             liveActivities:ActivityAuthorizationInfo().areActivitiesEnabled)
    }

    func canShare(consent:Bool) -> Bool {
        consent && microphone == .granted
    }

    func next(consent:Bool) -> Step {
        if microphone == .undetermined { return .microphone }
        if microphone != .granted { return .settings }
        if !consent { return .sharing }
        return liveActivities ? .ready : .settings
    }
}

struct ShortcutExport: View {
    let file: URL

    var body: some View {
        Section {
            ShareLink(item:file) {
                Label("Save “Start PocketGlide”",systemImage:"square.and.arrow.up")
            }
        } header: {
            Text("Install the shortcut")
        } footer: {
            Text("Save to Files, open the saved file and tap Add Shortcut. Choose Start PocketGlide in Settings → Action Button → Shortcut. You can also say “Hey Siri, start PocketGlide”. If you switched to a new installation, replace the old shortcut. Cellular recovery briefly interrupts Personal Hotspot. If interrupted, turn data back on manually.")
        }
    }
}

struct SessionPermissionSheet: View {
    @Binding var permissions: SessionPermissions
    @Binding var consent: Bool
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var requesting = false

    private var step: SessionPermissions.Step { permissions.next(consent:consent) }
    private var settingsHelp: String {
        if permissions.microphone == .granted { return "Turn on Live Activities in Settings, then return here." }
        if permissions.liveActivities { return "Turn on Microphone in Settings, then return here." }
        return "Turn on Microphone and Live Activities in Settings, then return here."
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    row("Microphone",allowed:permissions.microphone == .granted)
                    row("Live Activities",allowed:permissions.liveActivities)
                    row("Session sharing",allowed:consent)
                } header: {
                    Text("Siri and Action Button")
                } footer: {
                    Text("Setup doesn’t start a session. Live Activities show when PocketGlide is running.")
                }
                if step == .ready, let file = Bundle.main.url(forResource:"Start PocketGlide",withExtension:"shortcut") {
                    ShortcutExport(file:file)
                }
                Section {
                    switch step {
                    case .microphone:
                        Text("Allow microphone access so the agent can hear your instructions during a session.")
                        Button("Allow microphone access") {
                            requesting = true
                            Task { @MainActor in
                                _ = await AVAudioApplication.requestRecordPermission()
                                permissions = .current()
                                requesting = false
                            }
                        }.disabled(requesting)
                    case .settings:
                        Text(settingsHelp)
                        Button("Open Settings") {
                            if let url = URL(string:UIApplication.openSettingsURLString) { openURL(url) }
                        }
                    case .sharing:
                        Text("When you start a session in the app, with Siri or with a shortcut, PocketGlide shares your screen, visible notifications and microphone with OpenAI. The agent can control your iPhone. Sharing continues in the background until you pause or stop.")
                        Button("Allow sharing for future sessions") { consent = true }
                    case .ready:
                        Label("Permissions ready",systemImage:"checkmark.circle.fill")
                            .foregroundStyle(.green).font(.headline)
                        Text("You can start a session now. If you already installed this shortcut, you’re done.")
                        Button("Done") { dismiss() }
                    }
                }
            }
            .navigationTitle("Session permissions")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if step != .ready {
                    ToolbarItem(placement:.cancellationAction) { Button("Close") { dismiss() } }
                }
            }
        }
    }

    private func row(_ title:String,allowed:Bool) -> some View {
        LabeledContent(title) {
            Image(systemName:allowed ? "checkmark.circle.fill" : "circle")
                .foregroundStyle(allowed ? Color.green : Color.secondary)
                .accessibilityLabel(allowed ? "Allowed" : "Needs approval")
        }
    }
}
